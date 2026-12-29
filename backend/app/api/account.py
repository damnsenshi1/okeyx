from __future__ import annotations
import os
import secrets
from fastapi import APIRouter, HTTPException, Header, Depends, Request
from pydantic import BaseModel, Field, field_validator
from app.services.account_store import STORE,GIFT_CATALOG,_day_key,seen_recently,_now
from app.core.config import settings
import httpx
import asyncio
import time

router=APIRouter(tags=['account'])

class BootstrapIn(BaseModel):
    player_id:str
    name:str='Oyuncu'
    session_token:str|None=None

class GoogleBootstrapIn(BaseModel):
    name:str='Oyuncu'
    avatar_url:str|None=None
    device_id:str|None=None
    is_guest:bool=False
    emulator:bool=False

class LocalBootstrapIn(BaseModel):
    player_id:str
    name:str='Oyuncu'
    avatar_url:str|None=None
    device_id:str|None=None
    is_guest:bool=False
    coins:int|None=None
    diamonds:int|None=None

class ProfileUpdateIn(BaseModel):
    name:str|None=None
    avatar_url:str|None=None

class FriendIn(BaseModel):
    from_id:str
    to_id:str

class AcceptFriendIn(BaseModel):
    player_id:str
    from_id:str

class GiftIn(BaseModel):
    from_id:str
    to_id:str
    gift_type:str
    request_id:str|None=Field(default=None,max_length=80)

def parse_compact_amount(value) -> int:
    """1k, 500k, 2m, 1.5m ve düz sayıyı tam altına çevirir. 2m = 2_000_000."""
    if isinstance(value, bool):
        raise ValueError('bad_amount')
    if isinstance(value, int):
        return value
    if isinstance(value, float):
        return int(round(value))
    text = str(value or '').strip().lower().replace(' ', '')
    if not text:
        return 0
    mult = 1
    if text.endswith('k'):
        mult = 1_000
        text = text[:-1]
    elif text.endswith('m'):
        mult = 1_000_000
        text = text[:-1]
    elif text.endswith('b'):
        mult = 1_000_000_000
        text = text[:-1]
    if mult == 1:
        text = text.replace('.', '').replace(',', '')
    else:
        text = text.replace(',', '.')
    try:
        num = float(text)
    except ValueError:
        raise ValueError('bad_amount')
    if num <= 0:
        return 0
    return int(round(num * mult))


class CoinTransferIn(BaseModel):
    from_id:str
    to_id:str
    amount:int

    @field_validator('amount', mode='before')
    @classmethod
    def _amount(cls, value):
        parsed = parse_compact_amount(value)
        if parsed < 1:
            raise ValueError('bad_amount')
        return parsed

class InviteIn(BaseModel):
    from_id:str
    to_id:str
    room_id:str

class TargetIn(BaseModel):
    player_id:str
    target_id:str
    enabled:bool=True

class ReportIn(BaseModel):
    player_id:str
    target_id:str
    reason:str='other'
    room_id:str|None=None
    text:str=''

class PushIn(BaseModel):
    player_id:str
    token:str
    device_id:str|None=None

class ReferralIn(BaseModel):
    player_id:str
    code:str
    device_id:str|None=None

class CityIn(BaseModel):
    player_id:str
    city:str

class ClubCreateIn(BaseModel):
    player_id:str
    name:str

class ClubJoinIn(BaseModel):
    player_id:str
    club_id:str=''
    task_id:str|None=None

class ClubChatIn(BaseModel):
    player_id:str
    text:str

async def _google_user(authorization:str|None=Header(None)):
    # Lazy import keeps local guest-only development usable before optional auth deps are installed.
    from app.core.auth import current_user
    return await current_user(authorization)

async def _sync_staff_role(player_id:str, authorization:str|None):
    """Mirror the signed-in user's own Supabase staff role into the local runtime.

    The RPC can only return auth.uid()'s row, so a shared test server never
    auto-promotes whichever friend connects first.
    """
    if not authorization or not settings.supabase_url or not settings.supabase_anon_key:
        return
    try:
        async with httpx.AsyncClient(timeout=5.0) as client:
            r=await client.post(
                f"{settings.supabase_url.rstrip('/')}/rest/v1/rpc/okeyx_my_staff_role",
                headers={
                    'apikey':settings.supabase_anon_key,
                    'Authorization':authorization,
                    'Content-Type':'application/json',
                },
                json={},
            )
        if r.status_code<200 or r.status_code>=300:return
        body=r.json()
        row=body[0] if isinstance(body,list) and body else (body if isinstance(body,dict) and body.get('role') else None)
        if not row:return
        role=str(row.get('role') or '').strip()
        if role not in {'owner','admin','moderator','event_manager','support'}:return
        with STORE._lock:
            phase4=STORE._data.setdefault('phase4',{})
            phase4.setdefault('staff_roles',{})[player_id]=role
            STORE._save()
    except Exception:
        return

async def _sync_public_id(player_id:str, public_id:str|None, authorization:str|None):
    """Persist the short OX id in Supabase so friends can search it globally."""
    value=str(public_id or '').strip().upper()
    if not authorization or not value or not settings.supabase_url or not settings.supabase_anon_key:
        return
    try:
        async with httpx.AsyncClient(timeout=5.0) as client:
            await client.post(
                f"{settings.supabase_url.rstrip('/')}/rest/v1/rpc/okeyx_set_my_public_id",
                headers={
                    'apikey':settings.supabase_anon_key,
                    'Authorization':authorization,
                    'Content-Type':'application/json',
                },
                json={'p_public_id':value},
            )
    except Exception:
        return


async def _supabase_social_rpc(function_name:str, payload:dict, authorization:str|None):
    if not authorization or not settings.supabase_url or not settings.supabase_anon_key:
        return None
    try:
        async with httpx.AsyncClient(timeout=6.0) as client:
            r=await client.post(
                f"{settings.supabase_url.rstrip('/')}/rest/v1/rpc/{function_name}",
                headers={
                    'apikey':settings.supabase_anon_key,
                    'Authorization':authorization,
                    'Content-Type':'application/json',
                },
                json=payload,
            )
        if r.status_code<200 or r.status_code>=300:
            return {'ok':False,'code':f'social_rpc_{r.status_code}'}
        body=r.json() if r.content else {}
        if isinstance(body,list) and len(body)==1 and isinstance(body[0],dict) and 'ok' in body[0]:
            return body[0]
        return body
    except Exception:
        return {'ok':False,'code':'social_service_unavailable'}


def _force_local_relationship(me:str,target:str,relationship:str):
    """Mirror Supabase friendship state into the restartable game cache."""
    with STORE._lock:
        a=STORE._data.get('accounts',{}).get(me); b=STORE._data.get('accounts',{}).get(target)
        if not a or not b:return
        for x in (a,b):
            x.setdefault('friends',[]); x.setdefault('friend_requests',[]); x.setdefault('sent_friend_requests',[])
        a['friends']=[x for x in a['friends'] if x!=target]; b['friends']=[x for x in b['friends'] if x!=me]
        a['friend_requests']=[x for x in a['friend_requests'] if x!=target]; b['friend_requests']=[x for x in b['friend_requests'] if x!=me]
        a['sent_friend_requests']=[x for x in a['sent_friend_requests'] if x!=target]; b['sent_friend_requests']=[x for x in b['sent_friend_requests'] if x!=me]
        blocked=target in a.get('blocked',[]) or me in b.get('blocked',[])
        if relationship=='friend' and not blocked:
            a['friends'].append(target); b['friends'].append(me)
        elif relationship=='sent' and not blocked:
            a['sent_friend_requests'].append(target); b['friend_requests'].append(me)
        elif relationship=='incoming' and not blocked:
            a['friend_requests'].append(target); b['sent_friend_requests'].append(me)
        STORE._save()

async def _sync_social_from_supabase(player_id:str, authorization:str|None):
    body=await _supabase_social_rpc('okeyx_social_connections',{},authorization)
    if not isinstance(body,list):return
    # Clear local relationship edges for this player, then restore canonical rows.
    with STORE._lock:
        a=STORE._data.get('accounts',{}).get(player_id)
        if a:
            a['friends']=[];a['friend_requests']=[];a['sent_friend_requests']=[]
    for row in body:
        if not isinstance(row,dict):continue
        target=str(row.get('user_id') or '')
        if not target or target==player_id:continue
        STORE.ensure(target,str(row.get('display_name') or 'Oyuncu'),None,row.get('avatar_url'),is_guest=False)
        rel=str(row.get('relationship') or 'none')
        _force_local_relationship(player_id,target,rel)

def _require(player_id:str,token:str|None):
    if not STORE.ready:raise HTTPException(503,'storage_unavailable')
    if not STORE.get(player_id):raise HTTPException(404,'account_not_found')
    if not STORE.verify(player_id,token):raise HTTPException(401,'invalid_account_token')

def _sanctions(player_id:str)->dict:
    try:
        from app.services.phase4_service import Phase4Service
        return Phase4Service(STORE).active_sanctions(player_id)
    except Exception:
        return {}

def _require_social(player_id:str,token:str|None,lock:str|None=None):
    # Supabase anonymous sessions are real auth identities too. Guests can use
    # friends/invites immediately; linking Google/e-mail only protects recovery.
    _require(player_id,token)
    # Yönetici cezaları: ban her sosyal işlemi, kilitler ilgili işlemi kapatır.
    san=_sanctions(player_id)
    if san.get('banned'):raise HTTPException(403,'account_banned')
    if lock and san.get(lock):raise HTTPException(403,lock)

def _with_restriction(player_id:str,account:dict)->dict:
    """Banlı hesap girişte bunu öğrenir: istemci oyunu kapatıp gerekçe ve
    bitiş tarihini gösterir. Sunucu tarafında da oyun/sohbet/mağaza uçları
    ayrıca reddeder (istemciye güvenilmez)."""
    san=_sanctions(player_id)
    if isinstance(account,dict):
        # Uygulamaya giden hesap yükü hafif kalsın: bu alanların her biri kendi ucundan
        # gelir ya da yalnız sunucuda gerekir. Eskiden tek hesap yanıtı ~130 KB'tı
        # (Render'daki giden trafiğin büyük kısmı lobi yenilemelerinden geliyordu).
        account=dict(account)
        for heavy in ('ledger','notifications','gift_requests','match_history','purchase_history','coin_transfers','notif_meta','login_id','retired_logins'):
            account.pop(heavy,None)
        if isinstance(account.get('gifts_received'),list):account['gifts_received']=account['gifts_received'][:12]
    if san.get('banned') or san.get('muted') or san.get('table_banned') or san.get('chat_locked'):
        account=dict(account)
        account['restriction']={'banned':bool(san.get('banned')),'ban':san.get('ban'),'muted':bool(san.get('muted')),'mute':san.get('mute'),
                                'table_banned':bool(san.get('table_banned')),'table_ban':san.get('table_ban'),
                                'chat_locked':bool(san.get('chat_locked')),
                                # İtiraz için aktif ceza kimlikleri (uyarılar hariç).
                                'sanctions':[{'id':r.get('id'),'type':r.get('type'),'reason':r.get('reason'),'ends_at':r.get('ends_at')} for r in san.get('rows',[])]}
    return account

def _guest_bootstrap_allowed()->bool:
    """Kimliksiz misafir hesabı (1.000.000 hoş geldin altını) yalnız yerel
    geliştirmede, yalıtılmış 4 kişi testinde (OKEYX_SIM) ve sunucu testlerinde
    açılır. Canlıda kapalı: aksi halde herkes sınırsız altınlı hesap açabiliyordu
    (denetim 14.12, kritik). Uygulama bu ucu kullanmaz (bootstrap-supabase)."""
    return bool(settings.local_dev_mode or os.environ.get('OKEYX_SIM')=='1' or os.environ.get('OKEYX_GUEST_BOOTSTRAP')=='1')

@router.post('/account/bootstrap')
def bootstrap(body:BootstrapIn):
    if not _guest_bootstrap_allowed():raise HTTPException(404,'guest_bootstrap_disabled')
    if not STORE.ready:raise HTTPException(503,'storage_unavailable')
    a=STORE.bootstrap_guest(body.player_id,body.name,body.session_token)
    if not a:raise HTTPException(401,'invalid_account_token')
    return _with_restriction(body.player_id,a)

def _claim_login(user:dict)->None:
    """Hesap yeni bir cihazda açıldıysa eski cihazı düşürür; eski cihazın
    kendi kendine geri girip yenisini atmasına izin vermez."""
    pid=user['id']
    state=STORE.claim_login(pid,(user.get('claims') or {}).get('session_id'))
    if state=='retired':raise HTTPException(401,'account_session_replaced')
    if state!='new':return
    from app.services import live_hub
    live_hub.publish(pid,{'type':'session_replaced'})
    from app.api.game import revoke_seat_tokens
    revoke_seat_tokens(pid)

@router.post('/account/bootstrap-google')
async def bootstrap_google(body:GoogleBootstrapIn,user=Depends(_google_user)):
    if not STORE.ready:raise HTTPException(503,'storage_unavailable')
    # Supabase JWT is the identity authority; game/account session token remains our app session secret.
    account=STORE.ensure(user['id'],body.name,user.get('email'),body.avatar_url,is_guest=False)
    _claim_login(user)
    if body.device_id:
        STORE.track_device(user['id'],body.device_id)
        account=STORE.apply_welcome_policy(user['id'],body.device_id) or account
    account=STORE.rotate_session(user['id']) or account
    return _with_restriction(user['id'],account)

@router.post('/account/bootstrap-local')
def bootstrap_local(body:LocalBootstrapIn,x_local_test_secret:str|None=Header(None)):
    """USB/ADB local gameplay bootstrap. Never enabled in production.

    This deliberately avoids a network JWKS round trip so a developer can
    actually enter a 101 table even if Supabase/JWKS is slow. The endpoint is
    gated by LOCAL_DEV_MODE and a launcher-only shared secret.
    """
    if not settings.local_dev_mode:
        raise HTTPException(404,'local_bootstrap_disabled')
    if not settings.local_test_secret or not secrets.compare_digest(str(x_local_test_secret or ''),settings.local_test_secret):
        raise HTTPException(403,'invalid_local_test_secret')
    account=STORE.ensure(body.player_id,body.name,None,body.avatar_url,is_guest=body.is_guest)
    # Local/LAN developer gameplay must mirror the authenticated Supabase wallet
    # instead of inventing a separate 1M-chip account on the PC.
    if body.coins is not None:
        account=STORE.sync_local_wallet(body.player_id,max(0,int(body.coins)),max(0,int(body.diamonds or 0)))
    if body.device_id:STORE.track_device(body.player_id,body.device_id)
    return account

@router.post('/account/bootstrap-supabase')
async def bootstrap_supabase(body:GoogleBootstrapIn,authorization:str|None=Header(None),user=Depends(_google_user)):
    if not STORE.ready:raise HTTPException(503,'storage_unavailable')
    """Bootstrap both anonymous and permanent Supabase-authenticated players."""
    account=STORE.ensure(user['id'],body.name,user.get('email'),body.avatar_url,is_guest=body.is_guest)
    _claim_login(user)
    if body.emulator:STORE.mark_emulator(user['id'])
    if body.device_id:
        STORE.track_device(user['id'],body.device_id)
        account=STORE.apply_welcome_policy(user['id'],body.device_id) or account
    # Do not hold lobby bootstrap hostage to secondary Supabase sync calls.
    # Identity is already verified; staff/public-id mirrors can finish in background.
    account=STORE.rotate_session(user['id']) or account
    asyncio.create_task(_sync_staff_role(user['id'],authorization))
    asyncio.create_task(_sync_public_id(user['id'],account.get('public_id'),authorization))
    account=dict(account);account.pop('login_id',None);account.pop('retired_logins',None)
    return account

def _viewer_relationship(viewer_id:str|None, target_id:str)->str:
    if not viewer_id:
        return 'none'
    if viewer_id == target_id:
        return 'self'
    me = STORE.get(viewer_id) or {}
    if target_id in (me.get('blocked') or []):
        return 'blocked'
    if target_id in (me.get('friends') or []):
        return 'friend'
    if target_id in (me.get('sent_friend_requests') or []):
        return 'sent'
    if target_id in (me.get('friend_requests') or []):
        return 'incoming'
    return 'none'


@router.get('/account/public/{player_id}')
def public_account(player_id:str, viewer_id:str|None=None, x_account_token:str|None=Header(None)):
    a=STORE.public(player_id)
    if not a:raise HTTPException(404,'account_not_found')
    # İlişki (engelli/arkadaş/istek) yalnız oturumu doğrulanmış izleyiciye
    # söylenir (denetim 14.12): eskiden herkes başkasının engel/arkadaş
    # bilgisini viewer_id yazarak öğrenebiliyordu.
    authed=bool(viewer_id and x_account_token and STORE.verify(viewer_id,x_account_token))
    a['relationship']=_viewer_relationship(viewer_id, player_id) if authed else 'none'
    return a

ACTIVITY_MAX_AGE=20*60

def _active_event_ids()->set:
    try:
        from app.services.phase4_service import Phase4Service
        return {str(e.get('id')) for e in Phase4Service(STORE)._active_events()}
    except Exception:
        return set()

def _room_live(room_id:str|None,need_waiting:bool=False)->bool:
    if not room_id:return False
    try:
        from app.api.game import ROOMS
        r=ROOMS.get(room_id)
        if r is None or r.state.match_finished or r.state.phase=='finished':return False
        if need_waiting and r.state.started:return False
        return True
    except Exception:
        return False

def _valid_activity(rows:list,now:float|None=None)->list:
    """Canlı akışta yalnız şu an geçerli olanlar: kapanan/başlamış masa
    duyuruları, biten ya da silinen etkinlikler ve eski kayıtlar düşer."""
    import time as _t
    now=now or _t.time();events=None;out=[]
    for row in rows:
        if now-float(row.get('created_at',0) or 0)>ACTIVITY_MAX_AGE:continue
        kind=str(row.get('kind') or '');meta=row.get('meta') or {}
        if kind=='room_created' and not _room_live(meta.get('room_id'),need_waiting=True):continue
        if kind in ('room_join','quick_play') and not _room_live(meta.get('room_id')):continue
        if kind=='event':
            if events is None:events=_active_event_ids()
            if str(meta.get('event_id')) not in events:continue
        out.append(row)
    return out

class VoiceIceIn(BaseModel):
    player_id:str
    account_token:str|None=None


@router.post('/voice/ice')
def voice_ice(body:VoiceIceIn):
    """Sesli sohbet TURN bilgisi (kısa ömürlü). Yalnız giriş yapmış oyuncuya."""
    _require(body.player_id,body.account_token)
    from app.services import turn_service
    return {'ok':True,'ice_servers':turn_service.ice_servers()}


class IntegrityIn(BaseModel):
    player_id:str
    account_token:str|None=None
    nonce:str=''
    token:str=''
    error:str=''


_INTEGRITY_CLIENT=None


def _integrity_client():
    global _INTEGRITY_CLIENT
    if not settings.google_play_service_account_json:return None
    if _INTEGRITY_CLIENT is None:
        from app.services.play_integrity import IntegrityClient
        try:_INTEGRITY_CLIENT=IntegrityClient(settings.google_play_service_account_json,settings.android_package)
        except Exception:return None
    return _INTEGRITY_CLIENT


@router.post('/integrity/nonce')
def integrity_nonce(body:IntegrityIn):
    """Play Integrity için tek kullanımlık nonce (yumuşak mod: kimse engellenmez)."""
    _require(body.player_id,body.account_token)
    from app.services import play_integrity
    return {'ok':True,'enabled':_integrity_client() is not None,'nonce':play_integrity.issue_nonce(body.player_id)}


@router.post('/integrity/verify')
def integrity_verify(body:IntegrityIn):
    _require(body.player_id,body.account_token)
    from app.services import play_integrity
    if not play_integrity.take_nonce(body.nonce,body.player_id):
        return {'ok':False,'code':'integrity_nonce_invalid'}
    client=_integrity_client()
    if body.error or not body.token:
        verdict={'device':[],'app':'UNEVALUATED','licensing':'UNEVALUATED','flags':[],'ok':None,'error':str(body.error or 'no_token')[:80],'at':_now()}
    elif client is None:
        return {'ok':True,'enabled':False}
    else:
        try:
            verdict=play_integrity.summarize(client.decode(body.token),settings.android_package,body.nonce)
        except Exception as exc:
            verdict={'device':[],'app':'UNEVALUATED','licensing':'UNEVALUATED','flags':[],'ok':None,'error':str(exc)[:80],'at':_now()}
    STORE.record_integrity(body.player_id,verdict)
    return {'ok':True,'enabled':client is not None,'verdict_ok':verdict.get('ok')}


@router.get('/live/activity')
def live_activity(limit:int=18):
    return {'activity':_valid_activity(STORE.activity_feed(40))[:max(1,min(int(limit),40))]}

@router.get('/live/now')
def live_now(player_id:str=''):
    """Canlı vitrin: şu an oynanan ve katılınabilir masalar, aktif
    etkinlikler ve son dakikaların geçerli hareketleri. Kapanan masa ve
    biten etkinlik hiçbir zaman dönmez."""
    import time as _t
    from app.api.game import ROOMS,ROOM_META,_spectators_allowed,_spectate_policy
    from app.services import live_hub
    friends=set()
    if player_id:
        a=STORE.get(player_id) or {}
        friends=set(a.get('friends',[]) or [])
    tables=[];playing_players=0
    for rid,r in list(ROOMS.items()):
        st=r.state;m=ROOM_META.get(rid) or {}
        if st.match_finished or st.phase=='finished' or m.get('practice'):continue
        pids=m.get('player_ids',{}) or {}
        connected=[seat for seat,pid in pids.items() if pid and (m.get('connected') or {}).get(seat)]
        if not connected:continue
        humans=sum(1 for pid in pids.values() if pid)
        locked=bool(m.get('password_hash'))
        players=[]
        for seat in range(4):
            p=st.players[seat];pid=pids.get(seat)
            acc=STORE.get(pid) if pid else None
            players.append({'seat':seat,'name':p.name,'bot':bool(p.bot and not pid),'player_id':pid,'avatar_url':(acc or {}).get('avatar_url'),'level':int((acc or {}).get('level',1) or 1),'friend':bool(pid and pid in friends)})
        started=bool(st.started)
        if started:playing_players+=humans
        open_seats=4-humans if not started else 0
        joinable=bool(not started and not locked and open_seats>0)
        pol=_spectate_policy(m)
        spectate=bool(started and (pol=='open' or (pol=='friends' and any(x['friend'] for x in players))))
        if not started and not joinable:continue
        tables.append({'room_id':rid,'name':st.room_name,'status':'playing' if started else 'waiting','variant':st.variant,'turbo':bool(st.turbo),
                       'entry_fee':int(st.entry_fee),'round':int(st.round_index)+1,'max_rounds':int(st.max_rounds),'players':players,'humans':humans,
                       'open_seats':open_seats,'joinable':joinable,'can_spectate':spectate,'spectators':len(m.get('spectators') or {}),
                       'friends':sum(1 for x in players if x['friend']),'quick':bool(m.get('quick_match')),'multiplier':int(st.multiplier or 1)})
    tables.sort(key=lambda t:(-t['friends'],not t['joinable'],-t['spectators'],-t['entry_fee']))
    events=[]
    try:
        from app.services.phase4_service import Phase4Service
        for ev in Phase4Service(STORE)._active_events():
            events.append({k:ev.get(k) for k in ('id','title','subtitle','ends_at','starts_at','image_url','badge','mode')})
    except Exception:pass
    feed=_valid_activity(STORE.activity_feed(40))[:12]
    return {'server_time':int(_t.time()),'tables':tables[:24],'events':events,'activity':feed,
            'stats':{'online':max(live_hub.online_count(),len(PRESENCE_RECENT())),'playing':playing_players,'open_tables':sum(1 for t in tables if t['joinable']),'live_tables':sum(1 for t in tables if t['status']=='playing')}}

def PRESENCE_RECENT()->list:
    try:
        from app.services.account_store import PRESENCE
        import time as _t
        now=_t.time();return [pid for pid,at in list(PRESENCE.items()) if now-float(at)<120]
    except Exception:
        return []

@router.get('/account/{player_id}')
def account(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    STORE.touch_presence(player_id)
    out=STORE.get(player_id)
    if out is None:return out
    out=dict(out);out['reward_day_key']=_day_key()
    out.pop('ledger',None)  # hareket kaydı ayrı uçtan (/wallet-history) gelir
    return _with_restriction(player_id,out)

@router.post('/account/{player_id}/presence')
def presence_ping(player_id:str,x_account_token:str|None=Header(None)):
    """Hafif çevrimiçi nabzı (ana ekran ~30 sn'de bir çağırır)."""
    _require(player_id,x_account_token)
    STORE.touch_presence(player_id)
    return {'ok':True}

@router.patch('/account/{player_id}')
def update_account(player_id:str,body:ProfileUpdateIn,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    try:return STORE.update_profile(player_id,name=body.name,avatar_url=body.avatar_url)
    except ValueError as exc:raise HTTPException(409,str(exc))

class NameIn(BaseModel):
    name:str=Field(default='',max_length=80)
    player_id:str=''

_NAME_CHECKS:dict[str,list[float]]={}

@router.post('/player-name/check')
def check_player_name(body:NameIn,request:Request):
    """Ad boşta mı? Kayıt ekranı da sorar, bu yüzden oturum istemez."""
    if not STORE.ready:raise HTTPException(503,'storage_unavailable')
    ip=str((request.headers.get('x-forwarded-for') or '').split(',')[0].strip() or (request.client.host if request.client else ''))
    now=time.time();seen=[t for t in _NAME_CHECKS.get(ip,[]) if now-t<60]
    if len(seen)>=60:raise HTTPException(429,'too_many_requests')
    if len(_NAME_CHECKS)>5000:_NAME_CHECKS.clear()
    _NAME_CHECKS[ip]=[*seen,now]
    return STORE.check_name(body.player_id,body.name)

@router.post('/account/{player_id}/name')
def claim_player_name(player_id:str,body:NameIn,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    return STORE.claim_name(player_id,body.name)

@router.post('/account/{player_id}/daily')
def daily(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    out=STORE.claim_daily(player_id)
    out=dict(out);out['server_day_key']=_day_key()
    if isinstance(out.get('account'),dict):
        out['account']=dict(out['account']);out['account']['reward_day_key']=out['server_day_key']
    return out

@router.get('/account/{player_id}/missions')
def missions(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    return STORE.missions(player_id)

@router.post('/account/{player_id}/missions/{mission_id}/claim')
def claim_mission(player_id:str,mission_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    return STORE.claim_mission(player_id,mission_id)

@router.get('/account/{player_id}/notifications')
def notifications(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    a=STORE.get(player_id)
    # The bell is for social/actionable information. Economy movements and
    # rewards already have their own result/reward UI and would otherwise fill
    # the inbox after a few games. Keep legacy rows hidden too.
    hidden_kinds={'economy','win','reward','mission','wheel','chest'}
    import time as _t
    now=_t.time();events=None;visible=[]
    for n in a['notifications']:
        kind=n.get('kind')
        if kind in hidden_kinds:continue
        data=n.get('data') or {}
        # Süresi geçmiş davet (15 dk) ya da kapanmış masaya davet gösterilmez.
        if kind=='invite' and (now-float(n.get('created_at',0) or 0)>900 or not _room_live(data.get('room_id'))):continue
        if kind=='event':
            if events is None:events=_active_event_ids()
            if str(data.get('event_id')) not in events:continue
        visible.append(n)
    # 'push': telefona düşmeye uygun mu (tercih + sessiz saat). Android yedek yoklaması
    # yalnız buna bakar; böylece kapatılan tür arka planda da çalmaz.
    from app.services.account_store import push_allowed
    rows=[{**n,'push':push_allowed(a,str(n.get('kind') or ''),float(n.get('created_at') or now))} for n in visible[:50]]
    return {'notifications':rows,'unread':sum(1 for n in visible if not n.get('read'))}

@router.post('/account/{player_id}/notifications/read')
def read_notifications(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    return {'ok':True,'read':STORE.mark_notifications_read(player_id)}

@router.post('/account/{player_id}/notifications/clear')
def clear_notifications(player_id:str,only_read:bool=False,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    return {'ok':True,'removed':STORE.clear_notifications(player_id,only_read=only_read)}

@router.post('/account/{player_id}/notifications/{nid}/read')
def read_notification(player_id:str,nid:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    return {'ok':STORE.mark_notification_read(player_id,nid[:24])}

@router.delete('/account/{player_id}/notifications/{nid}')
def delete_notification(player_id:str,nid:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    return {'ok':STORE.delete_notification(player_id,nid[:24])}

def _presence_map():
    out={}
    try:
        from app.api.game import ROOM_META,ROOMS,_spectators_allowed,_spectate_policy
        for room_id,m in list(ROOM_META.items()):
            room=ROOMS.get(room_id);humans=sum(1 for pid in m.get('player_ids',{}).values() if pid);locked=bool(m.get('password_hash'))
            for seat,pid in m.get('player_ids',{}).items():
                if not pid:continue
                connected=bool(m.get('connected',{}).get(seat,False))
                if not connected:continue  # bağlantısı kopan oyuncu "oyunda" görünmez
                if room is not None and getattr(room.state,'match_finished',False):continue
                started=bool(room and getattr(room.state,'started',False))
                # Başlamış masaya oturulamaz; arkadaşlar izleyebilir (sahip kapatmadıysa).
                joinable=bool(room and not started and humans<4 and not locked)
                spectate=bool(room and started and _spectate_policy(m)!='closed')
                if pid:out[pid]={'online':True,'status':'in_game','in_game':True,'room_id':room_id,'room_name':getattr(getattr(room,'state',None),'room_name','OkeyX Masası'),'locked':locked,'joinable':joinable,'can_spectate':spectate,'spectators':len(m.get('spectators') or {}),'variant':getattr(getattr(room,'state',None),'variant','non_fold'),'occupied':humans}
    except Exception:pass
    return out


async def _supabase_search_players(query:str, authorization:str|None, viewer_id:str)->list[dict]:
    """Public-profile fallback for shared multiplayer.

    Local AccountStore remains the real-time game/social cache, but a player
    may search a friend before that friend's phone has bootstrapped into this
    FastAPI process. Supabase Auth profile identity is global, so mirror only
    the minimal public row into the shared runtime when search finds it.
    """
    if not authorization or not settings.supabase_url or not settings.supabase_anon_key:
        return []
    q=(query or '').strip()
    if not q:return []
    try:
        async with httpx.AsyncClient(timeout=5.0) as client:
            r=await client.post(
                f"{settings.supabase_url.rstrip('/')}/rest/v1/rpc/okeyx_search_players",
                headers={
                    'apikey':settings.supabase_anon_key,
                    'Authorization':authorization,
                    'Content-Type':'application/json',
                },
                json={'p_query':q,'p_limit':20},
            )
        if r.status_code<200 or r.status_code>=300:return []
        body=r.json()
        rows=body if isinstance(body,list) else []
        out=[]
        for row in rows:
            if not isinstance(row,dict):continue
            pid=str(row.get('user_id') or '')
            if not pid or pid==viewer_id:continue
            name=str(row.get('display_name') or 'Oyuncu')[:24]
            avatar=row.get('avatar_url')
            # Creating a shadow account is safe: when that user later connects,
            # STORE.ensure reuses the same auth UUID and upgrades last_seen/token.
            STORE.ensure(pid,name,None,avatar,is_guest=False)
            pub=STORE.public(pid)
            if pub:out.append(pub)
        return out
    except Exception:
        return []

def _presence(row,pres):
    out=dict(row)
    state=pres.get(out.get('id'))
    if state is None:
        recent=seen_recently(str(out.get('id') or ''))
        state={'online':recent,'status':'lobby' if recent else 'offline','in_game':False,'joinable':False}
    out.update(state);return out

def _for_viewer(row:dict,viewer_id:str)->dict:
    """Varlık bilgisini izleyene göre süzer: masadakilerden biri bu oyuncuyu
    engellemişse (ya da tersi) ya da masa ona kapalıysa "İzle"/"Katıl" düğmesi
    hiç gösterilmez (eskiden düğme görünür, basınca sunucu reddediyordu)."""
    rid=str(row.get('room_id') or '')
    if not rid or not (row.get('can_spectate') or row.get('joinable')):return row
    try:
        from app.api.game import ROOM_META,_can_spectate,_blocked_with_room
        m=ROOM_META.get(rid)
        if m is None:return row
        out=dict(row)
        if out.get('can_spectate') and not _can_spectate(m,viewer_id):out['can_spectate']=False
        if out.get('joinable') and _blocked_with_room(m,viewer_id):out['joinable']=False
        return out
    except Exception:
        return row

@router.get('/social/{player_id}')
async def social(player_id:str,x_account_token:str|None=Header(None),authorization:str|None=Header(None)):
    _require(player_id,x_account_token)
    STORE.touch_presence(player_id)
    await _sync_social_from_supabase(player_id,authorization)
    view=STORE.friends_view(player_id);pres=_presence_map();view['friends']=[_for_viewer(_presence(x,pres),player_id) for x in view.get('friends',[])];view['requests']=[_for_viewer(_presence(x,pres),player_id) for x in view.get('requests',[])];recent=[]
    for item in view.get('recent_players',[]):
        pub=STORE.public(str(item.get('id') or '')) or dict(item);pub['played_at']=item.get('played_at');recent.append(_for_viewer(_presence(pub,pres),player_id))
    view['recent_players']=recent;return view

@router.get('/social/{player_id}/blocked')
def social_blocked(player_id:str,x_account_token:str|None=Header(None)):
    """Oyuncunun engellediği hesaplar (Engellenenler ekranı)."""
    _require(player_id,x_account_token)
    a=STORE.get(player_id) or {}
    rows=[]
    for pid in list(a.get('blocked',[]))[:200]:
        pub=STORE.public(str(pid))
        if pub:rows.append({'id':pub.get('id') or pid,'name':pub.get('name') or pub.get('display_name') or 'Oyuncu','public_id':pub.get('public_id'),'avatar_url':pub.get('avatar_url'),'level':pub.get('level')})
        else:rows.append({'id':pid,'name':'Oyuncu','public_id':None,'avatar_url':None,'level':None})
    return {'blocked':rows}

@router.post('/social/friend-request')
async def friend_request(body:FriendIn,x_account_token:str|None=Header(None),authorization:str|None=Header(None)):
    _require_social(body.from_id,x_account_token)
    remote=await _supabase_social_rpc('okeyx_friend_request',{'p_target_user_id':body.to_id},authorization)
    if isinstance(remote,dict) and remote.get('ok') is True:
        code=str(remote.get('code') or '')
        _force_local_relationship(body.from_id,body.to_id,'friend' if code in {'accepted','already_friends'} else 'sent')
        if code not in {'accepted','already_friends','already_requested','already_pending'}:
            me=STORE.get(body.from_id) or {}
            name=str(me.get('name') or 'Bir oyuncu')[:18]
            STORE.add_notification(body.to_id,'Arkadaşlık isteği',f'{name} seni arkadaş olarak eklemek istiyor.','friend_request',{'from_id':body.from_id,'dedupe':f'friend_request:{body.from_id}'})
        return remote

    # Supabase is the global/canonical social graph, but a temporary RPC/network
    # failure must not make the live table feel broken.  The signed game-session
    # token already authenticates this request, so mirror the action into the
    # shared FastAPI cache and let the next healthy Supabase call reconcile it.
    local=STORE.request_friend(body.from_id,body.to_id)
    if local.get('ok') is True:
        local['sync_pending']=bool(authorization and remote is not None)
        local['remote_code']=remote.get('code') if isinstance(remote,dict) else None
        return local
    return remote if isinstance(remote,dict) else local

async def _friend_action(player_id:str,target_id:str,action:str,authorization:str|None):
    remote=await _supabase_social_rpc('okeyx_friend_action',{'p_target_user_id':target_id,'p_action':action},authorization)
    if isinstance(remote,dict) and remote.get('ok') is True:
        rel='friend' if action=='accept' else 'none'
        _force_local_relationship(player_id,target_id,rel)
        return remote

    local = {
        'accept': lambda: STORE.accept_friend(player_id,target_id),
        'decline': lambda: STORE.decline_friend(player_id,target_id),
        'cancel': lambda: STORE.cancel_friend_request(player_id,target_id),
        'remove': lambda: STORE.remove_friend(player_id,target_id),
    }.get(action)
    if local is None:return remote if isinstance(remote,dict) else None
    out=local()
    if isinstance(out,dict) and out.get('ok') is True:
        out['sync_pending']=bool(authorization and remote is not None)
        out['remote_code']=remote.get('code') if isinstance(remote,dict) else None
        return out
    return remote if isinstance(remote,dict) else out

@router.post('/social/friend-accept')
async def friend_accept(body:AcceptFriendIn,x_account_token:str|None=Header(None),authorization:str|None=Header(None)):
    _require_social(body.player_id,x_account_token)
    out=await _friend_action(body.player_id,body.from_id,'accept',authorization)
    return out if out is not None else STORE.accept_friend(body.player_id,body.from_id)

@router.post('/social/friend-decline')
async def friend_decline(body:AcceptFriendIn,x_account_token:str|None=Header(None),authorization:str|None=Header(None)):
    _require_social(body.player_id,x_account_token)
    out=await _friend_action(body.player_id,body.from_id,'decline',authorization)
    return out if out is not None else STORE.decline_friend(body.player_id,body.from_id)

@router.post('/social/friend-cancel')
async def friend_cancel(body:FriendIn,x_account_token:str|None=Header(None),authorization:str|None=Header(None)):
    _require_social(body.from_id,x_account_token)
    out=await _friend_action(body.from_id,body.to_id,'cancel',authorization)
    return out if out is not None else STORE.cancel_friend_request(body.from_id,body.to_id)

@router.post('/social/friend-remove')
async def friend_remove(body:FriendIn,x_account_token:str|None=Header(None),authorization:str|None=Header(None)):
    _require_social(body.from_id,x_account_token)
    out=await _friend_action(body.from_id,body.to_id,'remove',authorization)
    return out if out is not None else STORE.remove_friend(body.from_id,body.to_id)

@router.get('/social/gifts/catalog')
def gifts_catalog():
    return {'gifts':GIFT_CATALOG}

@router.post('/social/gift')
async def gift(body:GiftIn,x_account_token:str|None=Header(None)):
    _require_social(body.from_id,x_account_token,'gift_locked')
    out=STORE.send_gift(body.from_id,body.to_id,body.gift_type,body.request_id)
    if out.get('ok'):await _refresh_tables(body.from_id,body.to_id)
    return out

async def _refresh_tables(*ids:str)->None:
    try:
        from app.api.game import refresh_player_rooms
        await refresh_player_rooms(ids)
    except Exception:
        pass

@router.get('/account/{player_id}/wallet-history')
def wallet_history(player_id:str,x_account_token:str|None=Header(None)):
    """Oyuncunun kendi bakiye hareketleri, satın alma geçmişi ve transferleri."""
    _require(player_id,x_account_token)
    a=STORE.get(player_id) or {}
    return {'ledger':STORE.ledger_view(player_id,150),
            'purchases':list(reversed(a.get('purchase_history') or []))[:100],
            'transfers':((a.get('coin_transfers') or {}).get('history') or [])[:40],
            'balance':{'coins':int(a.get('chips',0) or 0),'diamonds':int(a.get('diamonds',0) or 0)}}

@router.post('/social/transfer-coins')
async def transfer_coins(body:CoinTransferIn,x_account_token:str|None=Header(None)):
    _require_social(body.from_id,x_account_token)
    from app.services.account_store import ledger_reason
    with ledger_reason(f'transfer:{body.from_id}->{body.to_id}'):
        out=STORE.transfer_coins(body.from_id,body.to_id,body.amount)
    if out.get('ok') and out.get('review'):
        # Büyük tutar: işlem yapılır ama yetkililere bildirilir ve kayda geçer.
        try:
            from app.services.community import Community
            c=Community(STORE)
            c.audit('system','transfer_review',player_id=body.from_id,to_id=body.to_id,amount=int(body.amount),transfer_id=out.get('transfer_id'))
            c._notify_staff('players.view',{'type':'transfer_review','from_id':body.from_id,'to_id':body.to_id,'amount':int(body.amount)})
        except Exception:pass
    if out.get('ok'):await _refresh_tables(body.from_id,body.to_id)
    return out

@router.post('/social/invite')
def invite(body:InviteIn,x_account_token:str|None=Header(None)):
    _require_social(body.from_id,x_account_token,'invite_locked')
    a=STORE.get(body.from_id);b=STORE.get(body.to_id)
    if not a or not b:return {'ok':False,'code':'user_not_found'}
    if body.to_id in a.get('blocked',[]) or body.from_id in b.get('blocked',[]):return {'ok':False,'code':'relationship_blocked'}
    room_info={}
    try:
        from app.api.game import ROOM_META,ROOMS
        if body.room_id not in ROOMS:return {'ok':False,'code':'room_not_found'}
        meta=ROOM_META.get(body.room_id)
        if meta is not None:meta.setdefault('invited_player_ids',set()).add(body.to_id)
        st=ROOMS[body.room_id].state
        room_info={'room_name':st.room_name,'variant':st.variant,'entry_fee':st.entry_fee,'turbo':st.turbo,'assisted':st.assisted}
    except Exception:
        pass
    STORE.add_notification(body.to_id,'Masa daveti',f'{a["name"]} seni masaya çağırıyor.','invite',{'room_id':body.room_id,'from_id':body.from_id,'from_name':a['name'],'from_avatar':a.get('avatar_url'),**room_info})
    return {'ok':True}


@router.post('/account/{player_id}/achievements/{achievement_id}/claim')
def claim_achievement(player_id:str,achievement_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    return STORE.claim_achievement(player_id,achievement_id)

@router.get('/account/{player_id}/reward-config')
def reward_config(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    return STORE.reward_config()

@router.post('/account/{player_id}/wheel')
def wheel(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    return STORE.spin_wheel(player_id)

@router.post('/account/{player_id}/chest')
def chest(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    return STORE.open_chest(player_id)

@router.get('/account/{player_id}/history')
def history(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    a=STORE.get(player_id)
    return {'history':a.get('match_history',[])[:50]}

@router.get('/social/search')
async def social_search(q:str,player_id:str,x_account_token:str|None=Header(None),authorization:str|None=Header(None)):
    _require_social(player_id,x_account_token)
    await _sync_social_from_supabase(player_id,authorization)
    viewer=STORE.get(player_id) or {};pres=_presence_map()
    local=STORE.search_players(q,viewer_id=player_id)
    if len(local)<20:
        remote=await _supabase_search_players(q,authorization,player_id)
        seen={str(x.get('id') or '') for x in local}
        local.extend(x for x in remote if str(x.get('id') or '') not in seen)
    rows=[]
    for row in local[:20]:
        x=_for_viewer(_presence(row,pres),player_id);pid=str(x.get('id') or '');x['relationship']='friend' if pid in viewer.get('friends',[]) else ('sent' if pid in viewer.get('sent_friend_requests',[]) else ('incoming' if pid in viewer.get('friend_requests',[]) else 'none'));rows.append(x)
    return {'players':rows}

@router.post('/social/block')
def social_block(body:TargetIn,x_account_token:str|None=Header(None)):
    _require_social(body.player_id,x_account_token)
    return STORE.set_social_safety(body.player_id,body.target_id,'block',body.enabled)

@router.post('/social/mute')
def social_mute(body:TargetIn,x_account_token:str|None=Header(None)):
    _require_social(body.player_id,x_account_token)
    return STORE.set_social_safety(body.player_id,body.target_id,'mute',body.enabled)

@router.post('/social/report')
def social_report(body:ReportIn,x_account_token:str|None=Header(None)):
    _require_social(body.player_id,x_account_token)
    # Şikâyetler tek merkezde toplanır (kanıt: ilgili masa sohbeti ve maç).
    # Şikâyet otomatik ceza vermez; yetkili inceler.
    from app.services.community import Community, CommunityError, COMPLAINT_CATEGORIES
    category=body.reason if body.reason in COMPLAINT_CATEGORIES else 'other'
    text=body.text or ('' if body.reason in COMPLAINT_CATEGORIES else body.reason)
    try:
        out=Community(STORE).file_complaint(body.player_id,body.target_id,category,text,body.room_id,'player')
        return {'ok':True,'report_id':out['complaint_id'],'complaint_id':out['complaint_id']}
    except CommunityError as e:
        return {'ok':False,'code':e.code}

@router.post('/account/push/register')
def register_push(body:PushIn,x_account_token:str|None=Header(None)):
    _require(body.player_id,x_account_token)
    return STORE.register_push(body.player_id,body.token,body.device_id)

@router.get('/account/{player_id}/referral')
def referral_info(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    return STORE.referral_info(player_id)

@router.post('/account/referral/redeem')
def referral_redeem(body:ReferralIn,x_account_token:str|None=Header(None)):
    _require(body.player_id,x_account_token)
    return STORE.redeem_referral(body.player_id,body.code,body.device_id)

@router.post('/account/league/city')
def league_city(body:CityIn,x_account_token:str|None=Header(None)):
    _require(body.player_id,x_account_token)
    return {'ok':True,'league':STORE.set_city(body.player_id,body.city)}

@router.get('/account/{player_id}/leaderboard')
def leaderboard(player_id:str,scope:str='global',x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    if scope not in ('global','friends','city','monthly'):scope='global'
    return STORE.leaderboard(player_id,scope)

@router.get('/canak')
def canak():
    return STORE.canak_state()

@router.get('/account/{player_id}/season')
def season(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    return STORE.season_state(player_id)

@router.post('/account/{player_id}/season/{milestone_id}/claim')
def season_claim(player_id:str,milestone_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    return STORE.claim_season(player_id,milestone_id)

@router.get('/clubs/{player_id}')
def clubs(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    return STORE.club_view(player_id)

@router.post('/clubs/create')
def club_create(body:ClubCreateIn,x_account_token:str|None=Header(None)):
    _require(body.player_id,x_account_token)
    return STORE.club_create(body.player_id,body.name)

@router.post('/clubs/join')
def club_join(body:ClubJoinIn,x_account_token:str|None=Header(None)):
    _require(body.player_id,x_account_token)
    return STORE.club_join(body.player_id,body.club_id)

@router.post('/clubs/leave')
def club_leave(body:ClubJoinIn,x_account_token:str|None=Header(None)):
    _require(body.player_id,x_account_token)
    return STORE.club_leave(body.player_id)

@router.post('/clubs/close')
def club_close(body:ClubJoinIn,x_account_token:str|None=Header(None)):
    _require(body.player_id,x_account_token)
    return STORE.club_close(body.player_id)

@router.post('/clubs/weekly/claim')
def club_weekly_claim(body:ClubJoinIn,x_account_token:str|None=Header(None)):
    # (Eskiden tanımsız bir fonksiyon çağrılıyordu: her SANDIK AL isteği 500 veriyordu.)
    _require(body.player_id,x_account_token)
    return STORE.club_claim_weekly(body.player_id,getattr(body,'task_id',None))

@router.post('/clubs/chat')
def club_chat(body:ClubChatIn,x_account_token:str|None=Header(None)):
    # Eski uç: yeni topluluk kanalına yönlendirilir (susturma, anti-spam,
    # gerçek zamanlı yayın ve kalıcı geçmiş orada).
    _require_social(body.player_id,x_account_token)
    from app.services.community import Community, CommunityError
    try:return Community(STORE).club_post(body.player_id,body.text)
    except CommunityError as e:
        if e.status==403:raise HTTPException(403,e.code)
        return {'ok':False,'code':e.code}


def _prev_week_key()->str:
    import time as _t
    from app.services.account_store import _week_key as _wk
    return _wk(int(_t.time())-7*86400)


@router.get('/tournament/{player_id}')
def tournament_view(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    from app.services import tournament as T
    from app.services.account_store import _week_key as _wk
    return T.view(STORE,_wk(),_prev_week_key(),player_id)


@router.post('/tournament/{player_id}/claim')
def tournament_claim(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    from app.services import tournament as T
    return T.claim_previous(STORE,_prev_week_key(),player_id)


class PlayGamesLinkIn(BaseModel):
    code:str


@router.post('/account/{player_id}/play-games/link')
def play_games_link(player_id:str,body:PlayGamesLinkIn,x_account_token:str|None=Header(None)):
    """Google Play Games hesabını OkeyX hesabına bağlar (bir Play Games
    oyuncusu yalnız bir OkeyX hesabına). Kimlik Google'dan sunucuda okunur."""
    _require(player_id,x_account_token)
    from app.services import play_games as PG
    try:info=PG.verify_code(body.code)
    except PG.PlayGamesError as e:return {'ok':False,'code':e.code}
    return STORE.link_play_games(player_id,info['player_id'],info['name'])


@router.post('/account/{player_id}/delete')
def delete_my_account(player_id:str,x_account_token:str|None=Header(None)):
    """Oyun sunucusundaki hesabı kalıcı siler (Supabase girişi ayrıca silinir)."""
    _require(player_id,x_account_token)
    return {'ok':STORE.purge_account(player_id)}
