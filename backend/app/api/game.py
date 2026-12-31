from __future__ import annotations
import asyncio, os, secrets, time, uuid, hashlib, re, json
from fastapi import APIRouter, HTTPException, Header, Query, WebSocket, WebSocketDisconnect
from pydantic import BaseModel, Field
from app.services.bot_social import BotSocial
from app.services.game_runtime import ROOMS,new_room,MATCH_INTRO_SECONDS
from app.services.account_store import STORE,GIFT_CATALOG,GIFT_COOLDOWN_S,spendable_chips
from app.services.runtime_persistence import save_runtime, load_runtime, RemoteMirror, restore_from_remote, build_runtime_blob, write_runtime_blob
from app.core.config import settings

router=APIRouter(tags=['game'])
MAX_SOCKET_MESSAGE_BYTES=16*1024

def _socket_message_too_large(message:str)->bool:
    return len(message.encode('utf-8'))>MAX_SOCKET_MESSAGE_BYTES

def _now()->float:return time.time()

class ActionIn(BaseModel):
    seat:int=0
    kind:str
    payload:dict=Field(default_factory=dict)
    reconnect_token:str|None=None
    request_id:str|None=Field(default=None,max_length=80)

class CreateRoomIn(BaseModel):
    name:str='OkeyX Masası'
    variant:str='non_fold'
    entry_fee:int=5000
    assisted:bool=True
    turbo:bool=False
    team_mode:str='solo'
    rounds:int=1
    owner_name:str='Sen'
    player_id:str='local-owner'
    account_token:str=''
    turn_seconds:int=35
    password:str|None=None

class SitIn(BaseModel):
    seat:int
    reconnect_token:str
    to_seat:int

class JoinRoomIn(BaseModel):
    seat:int|None=None  # oyuncunun seçtiği boş koltuk (yoksa ilk boş koltuk)
    name:str='Oyuncu'
    player_id:str='local-player'
    account_token:str=''
    turbo:bool|None=None
    variant:str|None=None
    team_mode:str|None=None
    entry_fee:int|None=None
    rounds:int|None=None
    assisted:bool|None=None
    password:str|None=None

class ChatIn(BaseModel):
    seat:int
    reconnect_token:str
    kind:str='quick'  # quick | emoji | text | voice | gift
    value:str
    to_seat:int|None=None
    request_id:str|None=Field(default=None,max_length=80)

class LeaveIn(BaseModel):
    seat:int
    reconnect_token:str

class ReconnectIn(BaseModel):
    player_id:str
    account_token:str

class SpectatorIn(BaseModel):
    player_id:str
    account_token:str
    action:str='join'  # join | leave | react | predict
    value:str=''
    to_seat:int|None=None


class ManageRoomIn(BaseModel):
    seat:int=0
    reconnect_token:str
    action:str
    target_seat:int|None=None
    room_name:str|None=None
    turn_seconds:int|None=None
    turbo:bool|None=None
    variant:str|None=None
    team_mode:str|None=None
    entry_fee:int|None=None
    rounds:int|None=None
    assisted:bool|None=None
    chat_enabled:bool|None=None
    gifts_enabled:bool|None=None
    auto_rematch:bool|None=None
    bot_level:str|None=None
    # None: değişmez; "": şifre kaldırılır; metin: yeni şifre (3-24 karakter).
    password:str|None=None
    allow_spectators:bool|None=None
    spectate_policy:str|None=None  # open | friends | closed
    spectator_chat:str|None=None  # off | spectators | all

SOCKETS:dict[str,dict[int,list[WebSocket]]]={}
SPECTATOR_SOCKETS:dict[str,dict[str,list[WebSocket]]]={}
# Sunucu her açılışta yeni kimlik alır; istemci yeniden başlatmayı anlayıp
# sürüm sayacını sıfırlar (yoksa eski sayaçtan küçük yeni durumları yok sayar).
SERVER_BOOT_ID=uuid.uuid4().hex[:8]
SERVER_BOOT_AT=time.time()
RUNTIME_RESTORE_INFO:dict={'mirror':None,'fetched_remote':None,'restored_rooms':0,'error':None}
ROOM_META:dict[str,dict]={}
WATCHDOG_TASK:asyncio.Task|None=None
QUICK_FILL_TASKS:dict[str,asyncio.Task]={}
_RUNTIME_LOADED=False
_LAST_PERSIST_AT=0.0
_RUNTIME_DIRTY=False
_MIRROR:RemoteMirror|None=None

def _mirror()->RemoteMirror|None:
    """Supabase tanımlıysa oda anlık görüntüsünü oraya da yansıtır (Render diski geçicidir)."""
    global _MIRROR
    if _MIRROR is None and settings.remote_store_enabled:
        try:
            from app.services.remote_store import SupabaseKV
            _MIRROR=RemoteMirror(SupabaseKV(settings.supabase_url,settings.supabase_service_role_key))
        except Exception:
            return None
    return _MIRROR

def _token()->str:return secrets.token_urlsafe(24)

# Yük testi: 100+ masada her 0.35 sn'de tüm odaları paketlemek ana döngüyü
# kilitliyordu. 2 sn aralık kurtarma için yeterli, isteklere nefes aldırır.
PERSIST_MIN_INTERVAL=2.0
# Testler kaydın hemen diske düşmesini bekleyebilir.
PERSIST_SYNC=os.environ.get('OKEYX_PERSIST_SYNC','')=='1'

def _persist_runtime(force:bool=False)->None:
    global _LAST_PERSIST_AT,_RUNTIME_DIRTY
    now=time.monotonic()
    if not force and now-_LAST_PERSIST_AT<PERSIST_MIN_INTERVAL:
        _RUNTIME_DIRTY=True
        return
    try:
        raw=build_runtime_blob(ROOMS,ROOM_META)
        _LAST_PERSIST_AT=now;_RUNTIME_DIRTY=False
        path=settings.runtime_snapshot_path;secret=settings.effective_runtime_secret
        def _write():
            try:
                write_runtime_blob(path,secret,raw)
                m=_mirror()
                if m:m.maybe_push(path,force=force)
            except Exception:
                global _RUNTIME_DIRTY
                _RUNTIME_DIRTY=True
        try:
            loop=asyncio.get_running_loop()
        except RuntimeError:
            loop=None
        if loop is not None and not PERSIST_SYNC:
            # Sıkıştırma + fsync olay döngüsünü bekletmez.
            loop.run_in_executor(None,_write)
        else:
            _write()
    except Exception:
        # Persistence must never take a live table down. The watchdog will try
        # again; active in-memory multiplayer remains authoritative meanwhile.
        _RUNTIME_DIRTY=True


def flush_runtime_on_shutdown()->None:
    """Yeni sürüm yüklenirken (Render yeniden başlatır) açık masaları kaybetmemek için
    oda görüntüsünü eşzamanlı yazıp Supabase'e iter; yeni sunucu açılınca geri yükler."""
    try:
        raw=build_runtime_blob(ROOMS,ROOM_META)
        path=settings.runtime_snapshot_path
        write_runtime_blob(path,settings.effective_runtime_secret,raw)
        m=_mirror()
        if m:m.push_now(path)
    except Exception as exc:
        print(f'OKEYX_RUNTIME_SHUTDOWN_FLUSH_FAIL {exc}',flush=True)


def _restore_runtime_once()->None:
    global _RUNTIME_LOADED
    if _RUNTIME_LOADED:return
    _RUNTIME_LOADED=True
    try:
        m=_mirror()
        fetched=restore_from_remote(m.kv,settings.runtime_snapshot_path) if m else False
        rooms,meta=load_runtime(settings.runtime_snapshot_path,settings.effective_runtime_secret)
        ROOMS.update(rooms);ROOM_META.update(meta)
        _restored_at=time.time()
        for _rm in meta.values():
            if isinstance(_rm,dict):_rm['touched']=_restored_at  # temizleyici oyunculara geri dönme süresi tanısın
        RUNTIME_RESTORE_INFO.update({'mirror':bool(m),'fetched_remote':bool(fetched),'restored_rooms':len(rooms),'error':None})
    except Exception as exc:
        RUNTIME_RESTORE_INFO.update({'error':str(exc)[:200]})
        print(f'OKEYX_RUNTIME_RESTORE_FAIL {exc}',flush=True)


# Sıfır kesintili dağıtım: yeni sunucu açılınca eski sunucu birkaç dakika daha
# masaları yürütür ve kapanırken son görüntüyü Supabase'e yazar. Yeni sunucu
# açılıştaki görüntüde kalırsa o arada açılan masalar "bulunamadı" olur ve
# oyuncular masadan atılır. Açılıştan sonraki 4 dk Supabase'i izleyip yerelde
# olmayan ya da geride kalan (bu sunucuda henüz insan hamlesi görmemiş)
# masaları alırız.
_BOOT_MONO=time.monotonic()
_HUMAN_ACTED:set[str]=set()
_LAST_CATCHUP_AT=0.0
CATCHUP_WINDOW_SECONDS=240.0
CATCHUP_EVERY_SECONDS=5.0

def _fetch_remote_rooms()->tuple[dict,dict]|None:
    m=_mirror()
    if not m:return None
    from app.services.runtime_persistence import REMOTE_KEY
    import base64,tempfile
    row=m.kv.get(REMOTE_KEY)
    if not row or not row.get('b64'):return None
    with tempfile.TemporaryDirectory() as d:
        path=os.path.join(d,'catchup.bin')
        with open(path,'wb') as f:f.write(base64.b64decode(row['b64']))
        return load_runtime(path,settings.effective_runtime_secret)

def _adopt_remote_rooms(rooms:dict,meta:dict)->list[str]:
    adopted=[]
    for rid,room in rooms.items():
        rm=meta.get(rid) or {}
        if rid in ROOMS:
            if rid in _HUMAN_ACTED:continue
            local=int((ROOM_META.get(rid) or {}).get('state_version',0) or 0)
            if int(rm.get('state_version',0) or 0)<=local:continue
        rm['touched']=time.time()  # yeniden başlatma sonrası oyunculara geri dönme süresi tanı
        ROOMS[rid]=room;ROOM_META[rid]=rm;adopted.append(rid)
    return adopted

async def _catch_up_after_deploy()->None:
    global _LAST_CATCHUP_AT
    now=time.monotonic()
    if now-_BOOT_MONO>CATCHUP_WINDOW_SECONDS or now-_LAST_CATCHUP_AT<CATCHUP_EVERY_SECONDS:return
    _LAST_CATCHUP_AT=now
    try:
        got=await asyncio.to_thread(_fetch_remote_rooms)
    except Exception:
        return
    if not got:return
    for rid in _adopt_remote_rooms(*got):
        try:await _broadcast(rid)
        except Exception:pass

def _touch(room_id:str)->int:
    m=_ensure_meta(room_id,legacy=True)
    m['state_version']=int(m.get('state_version',0) or 0)+1
    _persist_runtime()
    return m['state_version']

def _human_count(room_id:str)->int:
    room=ROOMS.get(room_id)
    meta=ROOM_META.get(room_id) or {}
    if not room:return 0
    return sum(1 for seat,pid in (meta.get('player_ids') or {}).items() if pid and not room.state.players[int(seat)].bot)


def _bot_count(room_id:str)->int:
    room=ROOMS.get(room_id)
    meta=ROOM_META.get(room_id) or {}
    if not room:return 0
    explicit=set(meta.get('bot_seats') or set())
    return sum(1 for seat in range(4) if seat in explicit and room.state.players[seat].bot and seat not in (meta.get('player_ids') or {}))


def _occupied_count(room_id:str)->int:
    # A seat remains occupied when its human temporarily hands control to an AFK bot.
    # Explicit bots are counted separately; union the seat indexes to avoid double counts.
    room=ROOMS.get(room_id)
    meta=ROOM_META.get(room_id) or {}
    if not room:return 0
    human_seats={int(seat) for seat,pid in (meta.get('player_ids') or {}).items() if pid}
    explicit=set(meta.get('bot_seats') or set())
    bot_seats={seat for seat in range(4) if seat in explicit and room.state.players[seat].bot and seat not in human_seats}
    return min(4,len(human_seats|bot_seats))

def _seat_is_open(room_id:str,seat:int)->bool:
    room=ROOMS.get(room_id)
    if not room or seat not in range(4):return False
    meta=_ensure_meta(room_id,legacy=True)
    p=room.state.players.get(seat)
    return bool(p and p.bot and seat not in set(meta.get('bot_seats') or set()) and seat not in meta.get('player_ids',{}))

def _free_human_seat(room_id:str)->int|None:
    room=ROOMS.get(room_id)
    if not room:return None
    meta=_ensure_meta(room_id,legacy=True)
    explicit=set(meta.get('bot_seats') or set())
    # Hostun bilinçli eklediği bot dolu koltuktur. Gerçek oyuncu yalnızca
    # gerçekten boş placeholder koltuğa oturabilir; botu ezmek için host önce kaldırır.
    return next((seat for seat,p in room.state.players.items() if p.bot and seat not in explicit and seat not in meta.get('player_ids',{})),None)

def _account(player_id:str,account_token:str,table:bool=False):
    a=STORE.get(player_id)
    if not a:raise HTTPException(404,'account_not_found')
    if not STORE.verify(player_id,account_token):raise HTTPException(401,'invalid_account_token')
    try:
        from app.services.phase4_service import Phase4Service
        san=Phase4Service(STORE).active_sanctions(player_id)
        if san.get('banned'):raise HTTPException(403,'account_banned')
        # Masa yasağı: yeni masaya oturma/kurma/hızlı eşleşme kapanır (antrenman açık).
        if table and san.get('table_banned'):raise HTTPException(403,'table_banned')
    except HTTPException:raise
    except Exception:pass
    return a

# ───────── Masa temizleyici (madde 39: uzun süre testi) ─────────
# Biten/boş masalar hiç silinmiyordu: 60 oyunculu 15 dk testte bellek 183 MB → 1 GB.
# Render sınırı 512 MB; canlıda bu, birkaç saatte bir bellek taşmasıyla yeniden başlama demek.
ROOM_IDLE_FINISHED=int(os.environ.get('OKEYX_ROOM_IDLE_FINISHED','900'))   # bitmiş ve ödenmiş maç: bağlantı yoksa 15 dk sonra
ROOM_IDLE_EMPTY=int(os.environ.get('OKEYX_ROOM_IDLE_EMPTY','900'))         # içinde insan olmayan masa
ROOM_IDLE_MAX=6*3600       # her durumda: 6 saat hiç hareket/bağlantı yoksa


def _room_has_sockets(room_id:str)->bool:
    if any(socks for socks in (SOCKETS.get(room_id) or {}).values()):return True
    return any(socks for socks in (SPECTATOR_SOCKETS.get(room_id) or {}).values())


def _room_idle_seconds(room_id:str,now:float)->float:
    m=ROOM_META.get(room_id) or {}
    last=float(m.get('touched') or 0)
    last=max(last,float(m.get('created_at') or 0))
    for v in (m.get('disconnect_at') or {}).values():
        try:last=max(last,float(v or 0))
        except (TypeError,ValueError):pass
    return now-last


def prune_rooms(now:float|None=None)->int:
    """Bağlantısı kalmamış eski masaları bellekten atar. Kaç masa silindiğini döndürür."""
    now=time.time() if now is None else now
    removed=0
    for rid in list(ROOMS.keys()):
        if _room_has_sockets(rid):continue
        room=ROOMS.get(rid);m=ROOM_META.get(rid) or {}
        idle=_room_idle_seconds(rid,now)
        humans=[pid for pid in (m.get('player_ids') or {}).values() if pid]
        finished=bool(room is not None and getattr(room.state,'match_finished',False) and (m.get('settled') or m.get('practice')))
        if (finished and idle>=ROOM_IDLE_FINISHED) or (not humans and idle>=ROOM_IDLE_EMPTY) or idle>=ROOM_IDLE_MAX:
            for seat in list(m.get('seat_tokens') or {}):_remember_left(m,seat)
            ROOMS.pop(rid,None);ROOM_META.pop(rid,None)
            SOCKETS.pop(rid,None);SPECTATOR_SOCKETS.pop(rid,None)
            _HUMAN_ACTED.discard(rid)
            task=QUICK_FILL_TASKS.pop(rid,None)
            if task is not None and not task.done():task.cancel()
            removed+=1
    if removed:_persist_runtime(force=True)
    return removed


async def room_janitor_loop()->None:
    while True:
        await asyncio.sleep(60)
        try:
            n=prune_rooms()
            if n:print(f'OKEYX_ROOM_PRUNE removed={n} left={len(ROOMS)}',flush=True)
        except Exception as exc:
            print(f'OKEYX_ROOM_PRUNE_FAIL {str(exc)[:160]}',flush=True)


def _ensure_meta(room_id:str,legacy:bool=False)->dict:
    m=ROOM_META.get(room_id)
    if m:return m
    m={
        'owner_seat':0,'seat_tokens':{},'player_ids':{},'connected':{},'disconnect_at':{},
        'afk_strikes':{0:0,1:0,2:0,3:0},'action_times':{},'chat_times':{},'dedupe':{},'gift_dedupe':{},
        'economy_charged':False,'settled':False,'recorded_rounds':set(),'chat':[],'reactions':[],'legacy':legacy,'created_at':_now(),
        'password_hash':None,'invited_player_ids':set(),'chat_enabled':True,'gifts_enabled':True,'auto_rematch':False,
        'state_version':1,'quick_match':False,'bot_seats':set(),'spectators':{},'spectator_events':[]
    }
    ROOM_META[room_id]=m
    return m

def _bind_human(room_id:str,seat:int,player_id:str,name:str)->str:
    room=ROOMS[room_id];m=_ensure_meta(room_id)
    token=m['seat_tokens'].get(seat) or _token()
    m['seat_tokens'][seat]=token;m['player_ids'][seat]=player_id
    m['connected'].setdefault(seat,False);m['afk_strikes'][seat]=0
    m.setdefault('bot_seats',set()).discard(seat)
    room.set_player_identity(seat,player_id,STORE.get(player_id)['name'],bot=False)
    _touch(room_id)
    return token

def _auth(room_id:str,seat:int,token:str|None)->dict:
    room=ROOMS.get(room_id)
    if not room:raise HTTPException(404,'room_not_found')
    m=_ensure_meta(room_id,legacy=True)
    if m.get('legacy') and not m['seat_tokens']:
        return m
    expected=m['seat_tokens'].get(seat)
    if not expected or not token or not secrets.compare_digest(expected,token):
        raise HTTPException(401,'invalid_reconnect_token')
    return m

def revoke_seat_tokens(player_id:str)->int:
    """Hesap başka cihaza geçince eski cihazın masa anahtarı ve soketi düşer.
    Koltuk oyuncuda kalır; yeni cihaz /game/reconnect ile yeni anahtarı alır."""
    n=0
    for rid in list(ROOMS):
        m=ROOM_META.get(rid) or {}
        for seat,pid in list((m.get('player_ids') or {}).items()):
            if pid!=player_id or not (m.get('seat_tokens') or {}).get(seat):continue
            m['seat_tokens'][seat]=_token();n+=1
            socks=list((SOCKETS.get(rid) or {}).pop(seat,[]) or [])
            for ws in socks:
                try:asyncio.get_running_loop().create_task(ws.close(code=4401))
                except RuntimeError:pass
            _touch(rid)
    return n

def _rate_limit(m:dict,token:str|None):
    if not token:return
    now=_now();arr=m['action_times'].setdefault(token,[])
    arr[:]=[x for x in arr if now-x<2.0]
    if len(arr)>=24:raise HTTPException(429,'too_many_actions')
    arr.append(now)


def _chat_rate_limit(m:dict,token:str,kind:str):
    now=_now();last=m.setdefault('chat_times',{}).get(token,0.0)
    wait=1.80 if kind=='voice' else (0.70 if kind=='gift' else (0.80 if kind=='text' else 0.40))
    if now-last<wait:raise HTTPException(429,'chat_cooldown')
    m['chat_times'][token]=now

def _settings_fingerprint(r,m:dict)->tuple:
    st=r.state
    return (st.room_name,int(st.turn_seconds),bool(st.turbo),st.variant,st.team_mode,bool(st.assisted),int(st.max_rounds),int(st.entry_fee),
            bool(m.get('chat_enabled',True)),bool(m.get('gifts_enabled',True)),bool(m.get('auto_rematch',False)),bool(m.get('allow_spectators',True)),
            str(m.get('spectator_chat') or ''),bool(m.get('password_hash')))

def _state(room_id:str,viewer:int)->dict:
    room=ROOMS[room_id];m=_ensure_meta(room_id,legacy=True)
    state=room.public_state(viewer)
    # İstemcinin bitiş animasyonunda kazananı kendi koltuğuyla karşılaştırabilmesi için.
    state['viewer_seat']=int(viewer)
    for p in state['players']:
        seat=p['seat']
        pid=m['player_ids'].get(seat)
        afk_bot=bool(p['bot'] and pid)
        p['afk_bot']=afk_bot
        p['connected']=bool(m['connected'].get(seat,False)) if pid else bool(p['bot'])
        # Hazır: masa sahibi ve botlar hep hazır; diğer oyuncular HAZIRIM'a basar.
        # Hızlı eşleşmede HAZIRIM düğmesi yoktur: oturan herkes hazırdır. Yalnız
        # maç sonunda henüz TEKRAR OYNA demeyen oyuncu hazır sayılmaz.
        p['ready']=bool(p['bot']) or (pid is not None and ((bool(m.get('quick_match')) and seat not in m.setdefault('rematch_pending',set())) if m.get('quick_match') else (seat==int(m.get('owner_seat',0) or 0) or seat in m.setdefault('ready_seats',set()))))
        p['afk_strikes']=int(m['afk_strikes'].get(seat,0))
        p['player_id']=pid
        explicit_bot=seat in m.setdefault('bot_seats',set())
        p['empty']=bool(p.get('bot')) and not pid and not explicit_bot
        p['explicit_bot']=explicit_bot
        p['left']=False
        if p['empty'] and room.state.started and room.state.phase!='waiting':
            # Oyun sürerken ayrılan oyuncunun yerine bot oynar: koltuk boş değildir.
            # Bot olarak başlamış koltuklar (hızlı maç) adlarını korur.
            if seat in m.setdefault('left_seats',set()):
                p['left']=True
                p['name']=f"{p.get('name') or 'Oyuncu'} (ayrıldı)"
            p['empty']=False
        if p['empty']:
            p['name']='Boş Koltuk'
        acc=STORE.table_view(pid) if pid else None
        p['avatar_url']=acc.get('avatar_url') if acc else None
        if acc:
            p['level']=int(acc.get('level',1) or 1)
            p['chips']=int(acc.get('chips',0) or 0)
            vip=acc.get('vip') or {}
            p['vip_level']=int(vip.get('level',0) or 0)
            p['vip_badge']=str(vip.get('badge') or (f"VIP {p['vip_level']}" if p['vip_level'] else ''))
            p['name_color']=str(vip.get('name_color') or '')
            p['profile_frame']=str((acc.get('equipped') or {}).get('frame') or '')
            p['loadout']=dict(acc.get('equipped') or {})
            p['elite']=bool(acc.get('elite'))
            p['cup_champion']=pid==_cup_champion()
            p['pet']=acc.get('pet')
            stats=acc.get('stats') or {}
            league=acc.get('league') or {}
            p['public_stats']={
                'games':int(stats.get('games',0) or 0),
                'wins':int(stats.get('wins',0) or 0),
                'losses':int(stats.get('losses',0) or 0),
                'best_streak':int(stats.get('best_streak',0) or 0),
                'current_streak':int(stats.get('current_streak',0) or 0),
                'city':str(league.get('city','Denizli') or 'Denizli'),
                'tier':str(league.get('tier','Bronz') or 'Bronz'),
                'league_101':str(((acc.get('mode_leagues') or {}).get('okey101') or {}).get('tier','Bronz')),
                'league_duz':str(((acc.get('mode_leagues') or {}).get('duz') or {}).get('tier','Bronz')),
            }
            p['gifts_received']=list(acc.get('gifts_received',[])[:8])
            from app.services.account_store import gift_badges as _gb
            p['gift_badges']=_gb(acc)
        elif p['bot']:
            bot_level=p.get('bot_level') or 'medium'
            p['level']={'easy':8,'medium':18,'hard':32,'afk':18}.get(bot_level,18)
            p['chips']={'easy':25_000,'medium':85_000,'hard':250_000,'afk':85_000}.get(bot_level,85_000)
            p['vip_level']=0;p['vip_badge']='';p['name_color']='';p['profile_frame']=''
            # Botlar da canlı karakterle oturur, bazılarının evcil dostu olur (masa canlı görünsün).
            _h=sum(ord(ch) for ch in str(p.get('name') or p.get('seat') or 'bot'))
            _chars=('avatar_canli_kahveci','avatar_canli_genc','avatar_canli_beyefendi','avatar_canli_zeyna','avatar_canli_dede')
            p['loadout']={'avatar':_chars[_h%len(_chars)]}
            if _h%3!=0:p['pet']={'kind':'cat' if _h%2 else 'dog','mood':'happy'}
            p['gifts_received']=[]
            p['public_stats']={
                'games':{'easy':38,'medium':146,'hard':412,'afk':0}.get(bot_level,146),
                'wins':{'easy':9,'medium':57,'hard':196,'afk':0}.get(bot_level,57),
                'losses':{'easy':29,'medium':89,'hard':216,'afk':0}.get(bot_level,89),
                'best_streak':{'easy':2,'medium':5,'hard':11,'afk':0}.get(bot_level,5),
                'current_streak':0,
                'city':'OkeyX','tier':{'easy':'Bronz','medium':'Gümüş','hard':'Altın','afk':'—'}.get(bot_level,'Gümüş'),
            }
        else:
            p['level']=1
            p['chips']=0
            p['vip_level']=0;p['vip_badge']='';p['name_color']='';p['profile_frame']='';p['loadout']={}
            p['gifts_received']=[]
            p['public_stats']={'games':0,'wins':0,'losses':0,'best_streak':0,'current_streak':0,'city':'—','tier':'—'}
    state['viewer_seat']=viewer
    viewer_pid_early=m.get('player_ids',{}).get(viewer)
    viewer_acc_early=STORE.get(viewer_pid_early) if viewer_pid_early else None
    friends=set((viewer_acc_early or {}).get('friends') or [])
    incoming=set((viewer_acc_early or {}).get('friend_requests') or [])
    sent=set((viewer_acc_early or {}).get('sent_friend_requests') or [])
    for p in state['players']:
        pid=p.get('player_id')
        if not pid or not viewer_pid_early:
            p['relationship']='none'
        elif pid==viewer_pid_early:
            p['relationship']='self'
        elif pid in friends:
            p['relationship']='friend'
        elif pid in sent:
            p['relationship']='sent'
        elif pid in incoming:
            p['relationship']='incoming'
        else:
            p['relationship']='none'
    # The room owner's selected table cloth is authoritative for every client,
    # so cosmetics render consistently instead of each device choosing locally.
    state['owner_seat']=int(m.get('owner_seat',0) or 0)
    # Her rövanşta artar: istemci yeni maçın ilk elini önceki maçtan ayırır.
    state['match_seq']=int(m.get('match_seq',0) or 0)
    state['locked']=bool(m.get('password_hash'))
    state['chat_enabled']=bool(m.get('chat_enabled',True));state['gifts_enabled']=bool(m.get('gifts_enabled',True));state['auto_rematch']=bool(m.get('auto_rematch',False));state['settings_rev']=int(m.get('settings_rev',0) or 0)
    viewer_pid=m.get('player_ids',{}).get(viewer)
    viewer_account=STORE.get(viewer_pid) if viewer_pid else None
    hidden=set((viewer_account or {}).get('muted',[]))|set((viewer_account or {}).get('blocked',[]))
    state['chat']=[item for item in m['chat'][-20:] if item.get('kind')!='gift' and (not item.get('player_id') or item.get('player_id') not in hidden)]
    state['reactions']=[item for item in m.get('reactions',[])[-12:] if not item.get('player_id') or item.get('player_id') not in hidden]
    state['economy_charged']=bool(m['economy_charged'])
    state['settlement']=m.get('settlement')
    viewer_player=next((x for x in state['players'] if int(x.get('seat',-1))==int(viewer)),{})
    state['viewer_afk_bot']=bool(viewer_player.get('afk_bot'))
    # Bakiye hesabın kendisinden okunur (sahip bildirimi 20.12.2026: 29,5 Mr
    # bakiyeyle "50 Mn gerekiyor" denip masadan atılıyordu). Koltuk kaydında
    # altın yoksa (ör. yerine bot oynarken) 0 sayılmaz; bilinmiyor (None) döner.
    if viewer_account:
        state['viewer_chips']=spendable_chips(viewer_account)
    elif viewer_player.get('bot'):
        # Bot koltuğunun gösterim altını (85 bin vb.) asla oyuncunun bakiyesi sayılmaz.
        state['viewer_chips']=None
    elif viewer_player.get('chips') is not None:
        state['viewer_chips']=int(viewer_player.get('chips') or 0)
    else:
        state['viewer_chips']=None
    state['required_balance']=_required_balance(int(state.get('entry_fee',0) or 0),bool(state.get('turbo')))
    state['canak']={'enabled':bool(m.get('canak_enabled',True)) and not m.get('practice'),'pot':int(m.get('canak_pot',0) or 0),'fee':_canak_fee(room),'last':m.get('canak_last')}
    state['state_version']=int(m.get('state_version',1) or 1)
    state['server_boot']=SERVER_BOOT_ID
    state['quick_fill_at_ms']=int(float(m.get('quick_fill_at',0) or 0)*1000) if m.get('quick_match') and not room.state.started else 0
    state['quick_fill_seconds']=max(0,int(float(m.get('quick_fill_at',0) or 0)-_now()+.999)) if m.get('quick_match') and not room.state.started and m.get('quick_fill_at') else 0
    state['quick_fill_error']=m.get('quick_fill_error')
    state['server_time_ms']=int(time.time()*1000)
    state['human_count']=_human_count(room_id)
    state['bot_count']=_bot_count(room_id)
    state['occupied_count']=_occupied_count(room_id)
    state['empty_count']=max(0,4-state['occupied_count'])
    state['quick_match']=bool(m.get('quick_match',False))
    # Başkası TEKRAR OYNA dedi, bu oyuncu henüz seçmedi: istemci seçimi açıkça sorar.
    state['rematch_waiting_choice']=int(viewer) in m.setdefault('rematch_pending',set())
    state['practice']=bool(m.get('practice',False))
    # Kupada masa sahibi yoktur: bot çağırma, oyuncu çıkarma ve koltuk değiştirme görünmez.
    if m.get('cup'):state['owner_seat']=-1
    if m.get('cup'):state['cup']={**m['cup'],'result':(m.get('cup_results') or {}).get(int(viewer))}
    if (m.get('ticket_drops') or {}).get(int(viewer)):state['cup_ticket_drop']=1
    state['spectator_count']=len(m.setdefault('spectators',{}))
    state['allow_spectators']=_spectators_allowed(m)
    state['spectate_policy']=_spectate_policy(m)
    state['spectator_chat']=str(m.get('spectator_chat') or 'all')
    return state

def _settle_spectator_predictions(room_id:str)->None:
    room=ROOMS.get(room_id);m=ROOM_META.get(room_id) or {}
    if not room or room.state.phase!='finished':return
    round_index=int(room.state.round_index)
    winner=int(room.state.winner_seat) if room.state.winner_seat is not None else -1
    flags=dict(room.state.round_finish_flags or {})
    changed=False
    for row in m.setdefault('spectators',{}).values():
        prediction=row.get('prediction') or {}
        if int(prediction.get('round',-1))!=round_index or prediction.get('settled'):continue
        value=str(prediction.get('value') or '')
        correct=(value==f'winner:{winner}' or (value=='joker_finish' and flags.get('joker_finish') is True) or (value=='pair_finish' and flags.get('pair_finish') is True))
        reward=150 if correct and value in ('joker_finish','pair_finish') else (100 if correct else 0)
        row['points']=int(row.get('points',0) or 0)+reward
        prediction.update({'settled':True,'correct':correct,'reward':reward})
        row['prediction']=prediction;changed=True
    if changed:_persist_runtime()

# İzleyiciye yalnız normal bir seyircinin görebileceği alanlar gider.
# Beyaz liste: yeni eklenen her oyuncuya özel alan varsayılan olarak GİTMEZ.
_SPECTATOR_STATE_KEYS={
    'assisted','auto_rematch','bot_count','canak','chat','chat_enabled','current_seat','discard_meta','discard_trails','discards',
    'empty_count','entry_fee','events','game_mode','game_type','gifts_enabled','human_count','indicator','intro_until_ms','joker',
    'last_event','locked','log','match_finished','max_rounds','melds','min_opening_pairs','min_opening_score','multiplier',
    'occupied_count','owner_seat','phase','players','pot','practice','quick_match','reactions','room_id','room_name',
    'round_breakdown','round_end_reason','round_finish_flags','round_history','round_index','round_scores','round_team_scores',
    'server_boot','server_time_ms','settlement','spectator_count','started','starter_seat','state_version','stock_count',
    'team_mode','team_total_scores','total_scores','turbo','turbo_star_number','turbo_stars_on_table','turn_deadline_ms',
    'turn_no','turn_seconds','variant','winner_seat','allow_spectators','spectator_chat','spectate_policy',
}
_SPECTATOR_PLAYER_KEYS={
    'afk_bot','avatar_url','bot','bot_level','chips','connected','empty','explicit_bot','gifts_received','gift_badges','hand_count','left',
    'elite','cup_champion','level','loadout','name','pet','name_color','opened','opening_mode','opening_pairs','opening_score','penalty','player_id',
    'profile_frame','public_stats','ready','seat','vip_badge','vip_level',
}

def _spectators_allowed(m:dict)->bool:
    if 'allow_spectators' in m:return bool(m['allow_spectators'])
    # Özel ve şifreli masalar varsayılan olarak herkese kapalı (arkadaşlara açık).
    return bool(m.get('quick_match')) and not m.get('password_hash') and not m.get('practice')

def _spectate_policy(m:dict)->str:
    """open: herkes izler • friends: yalnız masadakilerin arkadaşları • closed.
    Masa sahibi açıkça kapattıysa kimse izleyemez."""
    if m.get('practice'):return 'closed'
    if m.get('spectate_friends_only'):return 'friends'
    if 'allow_spectators' in m:return 'open' if m['allow_spectators'] else 'closed'
    if _spectators_allowed(m):return 'open'
    return 'friends'

def _same_device_at_table(m:dict,pid:str|None)->bool:
    """Aynı cihazdan açılmış iki hesap aynı masaya oturamaz (ikinci hesapla
    kasıtlı kaybedip altın aktarmayı — "jeton boşaltma" — engeller)."""
    if not pid:return False
    mine=set((STORE.get(pid) or {}).get('device_ids') or [])
    if not mine:return False
    for other in (m.get('player_ids') or {}).values():
        if not other or other==pid:continue
        if mine & set((STORE.get(other) or {}).get('device_ids') or []):return True
    return False

def _blocked_with_room(m:dict,pid:str|None)->bool:
    """Masadaki gerçek oyunculardan biri bu oyuncuyu engellemişse (ya da tersi)
    oyuncu o masaya oturamaz, izleyemez, masa ona listede görünmez."""
    if not pid:return False
    me=STORE.get(pid) or {}
    mine=set(me.get('blocked') or [])
    for other in (m.get('player_ids') or {}).values():
        if not other or other==pid:continue
        if other in mine:return True
        o=STORE.get(other) or {}
        if pid in (o.get('blocked') or []):return True
    return False

KICK_COOLDOWN_SECONDS=15*60

def _kicked_recently(m:dict,pid:str|None)->bool:
    if not pid:return False
    until=float((m.get('kicked') or {}).get(pid,0) or 0)
    return until>_now()

def _can_spectate(m:dict,viewer_id:str|None)->bool:
    if _blocked_with_room(m,viewer_id):return False
    policy=_spectate_policy(m)
    if policy=='open':return True
    if policy=='closed' or not viewer_id:return False
    viewer=STORE.get(viewer_id) or {}
    friends=set(viewer.get('friends') or [])
    return any(pid in friends for pid in (m.get('player_ids') or {}).values() if pid)

def _spectator_public_state(room_id:str)->dict:
    full=_state(room_id,0)
    state={k:v for k,v in full.items() if k in _SPECTATOR_STATE_KEYS}
    state['players']=[{k:v for k,v in p.items() if k in _SPECTATOR_PLAYER_KEYS}|{'hand':[]} for p in full.get('players',[])]
    m=_ensure_meta(room_id,legacy=True)
    # Masa sohbeti izleyiciye yalnız "herkes" ayarında görünür.
    if str(m.get('spectator_chat') or 'all')!='all':state['chat']=[]
    state['spectator_chat_log']=[x for x in m.setdefault('spectator_messages',[])[-30:] if not x.get('deleted')]
    # İzleme ekranındaki "İzleyiciler" listesi: yalnız görünen ad ve avatar
    # (oyuncu kimliği, puan, tahmin gitmez). İlk gelen üstte, en fazla 50.
    rows=sorted((m.get('spectators') or {}).values(),key=lambda r:float(r.get('joined_at') or 0))
    state['spectator_list']=[{'name':str(r.get('name') or 'Yancı')[:24],'avatar_url':r.get('avatar_url')} for r in rows[:50]]
    # Senkron: izleyici saati sunucu saatine göre düzeltir; tahmin penceresi de
    # her yayında güncel gelir (eskiden yalnız HTTP yanıtında vardı, soket eski kalıyordu).
    room=ROOMS.get(room_id)
    state['server_ms']=int(time.time()*1000)
    state['can_predict']=bool(room and room.state.started and room.state.phase not in ('waiting','finished') and int(room.state.turn_no)<=2)
    return state

def _kick_spectator(room_id:str,player_id:str,code:str)->None:
    m=_ensure_meta(room_id,legacy=True)
    m.setdefault('spectators',{}).pop(player_id,None)
    for ws in list((SPECTATOR_SOCKETS.get(room_id) or {}).pop(player_id,[]) or []):
        try:asyncio.get_event_loop().create_task(ws.send_json({'type':'kicked','code':code}))
        except Exception:pass

def _spectator_state(room_id:str,player_id:str)->dict:
    room=ROOMS.get(room_id)
    if not room:raise HTTPException(404,'room_not_found')
    _settle_spectator_predictions(room_id)
    m=_ensure_meta(room_id,legacy=True)
    now=_now()
    spectators=m.setdefault('spectators',{})
    for pid,row in list(spectators.items()):
        if now-float(row.get('last_seen',now))>150:spectators.pop(pid,None)
    spectator=spectators.get(player_id)
    if not spectator:raise HTTPException(403,'spectator_not_joined')
    spectator['last_seen']=now
    state=_spectator_public_state(room_id)
    state['viewer_seat']=-1
    state['spectator_points']=int(spectator.get('points',0) or 0)
    state['spectator_prediction']=dict(spectator.get('prediction') or {})
    state['spectator_events']=list(m.setdefault('spectator_events',[])[-12:])
    state['can_predict']=bool(room.state.started and room.state.phase not in ('waiting','finished') and int(room.state.turn_no)<=2)
    return state

async def refresh_player_rooms(player_ids)->None:
    """Cüzdan değişince (altın gönderme, hediye) oyuncunun oturduğu masaları
    yeni sürümle yayınla; aksi halde istemci eski bakiyeyi göstermeye devam eder."""
    ids={str(x) for x in player_ids if x}
    for rid in list(ROOMS):
        m=ROOM_META.get(rid) or {}
        if ids & {str(v) for v in (m.get('player_ids') or {}).values()}:
            _touch(rid)
            try:await _broadcast(rid)
            except Exception:pass

def _ws_seat(room_id:str,ws,default:int)->int:
    """Bağlantının şu anki koltuğu (bekleme odasında koltuk değişebilir)."""
    for s,lst in (SOCKETS.get(room_id) or {}).items():
        if ws in lst:return int(s)
    return default

async def _broadcast(room_id:str,skip_seat:int|None=None):
    """Fan state out concurrently so one slow phone cannot stall every seat."""
    room=ROOMS.get(room_id)
    if not room:return
    seats=SOCKETS.get(room_id,{})
    jobs=[]
    refs=[]
    for seat,sockets in list(seats.items()):
        if skip_seat is not None and int(seat)==int(skip_seat):continue
        # Compute viewer state once even if a device briefly has two sockets.
        payload={'type':'state','state':_state(room_id,seat)}
        for ws in list(sockets):
            refs.append((seat,ws))
            jobs.append(asyncio.create_task(asyncio.wait_for(ws.send_json(payload),timeout=SEND_TIMEOUT)))
    specs=SPECTATOR_SOCKETS.get(room_id) or {}
    spec_refs=[]
    if specs:
        # İzleyici görünümü bir kez hesaplanır (gizli el içermez).
        public=_spectator_public_state(room_id)
        m=ROOM_META.get(room_id) or {}
        for pid,sockets in list(specs.items()):
            row=(m.get('spectators') or {}).get(pid)
            if not row:continue
            row['last_seen']=_now()
            st=dict(public);st['viewer_seat']=-1;st['spectator_points']=int(row.get('points',0) or 0)
            st['spectator_prediction']=dict(row.get('prediction') or {})
            payload={'type':'spectator_state','state':st}
            for ws in list(sockets):
                spec_refs.append((pid,ws))
                jobs.append(asyncio.create_task(asyncio.wait_for(ws.send_json(payload),timeout=SEND_TIMEOUT)))
    if not jobs:return
    results=await asyncio.gather(*jobs,return_exceptions=True)
    for (seat,ws),result in zip(refs,results[:len(refs)]):
        if _send_failed(ws,result) and seat in seats and ws in seats[seat]:seats[seat].remove(ws)
    for (pid,ws),result in zip(spec_refs,results[len(refs):]):
        if _send_failed(ws,result) and pid in specs and ws in specs[pid]:specs[pid].remove(ws)

_BG_TASKS:set=set()
_BROADCAST_INFLIGHT:set[str]=set()
_BROADCAST_AGAIN:set[str]=set()

def _spawn_broadcast(room_id:str,skip_seat:int|None=None)->None:
    """Yayını arka plan görevi olarak başlat (istemci yanıtı beklemez).
    Aynı oda için ikinci istek, uçuştaki yayının arkasına bir kez daha eklenir;
    yavaş bir telefon bütün masaların taşını bekletmez."""
    if room_id in _BROADCAST_INFLIGHT:
        _BROADCAST_AGAIN.add(room_id)
        return
    _BROADCAST_INFLIGHT.add(room_id)
    async def _run():
        try:
            await _broadcast(room_id,skip_seat=skip_seat)
            while room_id in _BROADCAST_AGAIN:
                _BROADCAST_AGAIN.discard(room_id)
                await _broadcast(room_id)
        finally:
            _BROADCAST_INFLIGHT.discard(room_id)
    try:
        task=asyncio.get_running_loop().create_task(_run())
    except RuntimeError:
        _BROADCAST_INFLIGHT.discard(room_id)
        return
    _BG_TASKS.add(task);task.add_done_callback(_BG_TASKS.discard)

# Yavaş bir mobil hatta tek bir gecikmiş gönderim yüzünden soketi listeden
# düşürmek oyuncuyu "dondurur" (durum gelmez, sonra masadan düşmüş görünür).
# Zaman aşımı arka arkaya 3 kez olursa ya da soket gerçekten kapandıysa düşür.
SEND_TIMEOUT=3.0
_SEND_STRIKES:dict[int,int]={}

def _send_failed(ws,result)->bool:
    key=id(ws)
    if not isinstance(result,BaseException):
        _SEND_STRIKES.pop(key,None);return False
    if isinstance(result,(asyncio.TimeoutError,TimeoutError)):
        n=_SEND_STRIKES.get(key,0)+1;_SEND_STRIKES[key]=n
        if n<3:return False
    _SEND_STRIKES.pop(key,None)
    return True

def _cup_champion()->str|None:
    """Geçen haftanın Boğaz Kupası şampiyonu (masada altın kupayla görünür)."""
    try:
        prev=((STORE._data.get('phase4') or {}).get('cup') or {}).get('previous') or {}
        if int(prev.get('ends_at',0) or 0)+7*86400<=_now():return None
        return next((r['id'] for r in prev.get('rows') or [] if int(r['rank'])==1),None)
    except Exception:
        return None

def _required_balance(entry_fee:int,turbo:bool)->int:
    stake=max(0,int(entry_fee));return stake*(10 if turbo else 1)

def _preflight_balance(account:dict,entry_fee:int,turbo:bool)->None:
    required=_required_balance(entry_fee,turbo);current=spendable_chips(account)
    if current<required:raise HTTPException(402,f'insufficient_balance:{required}:{current}')

def _charge_entries(room_id:str)->tuple[bool,str]:
    room=ROOMS[room_id];m=_ensure_meta(room_id)
    if m['economy_charged']:return True,'already_checked'
    stake=max(0,int(room.state.entry_fee));required=_required_balance(stake,room.state.turbo)
    for seat,pid in m['player_ids'].items():
        if room.state.players[seat].bot:continue
        a=STORE.get(pid)
        if not a:return False,'account_not_found'
        if spendable_chips(a)<required:return False,f'not_enough_chips:{seat}'
    m['economy_charged']=True
    # Maç sürerken masa ücreti kadar altın kilitlenir (transfer/harcama ile
    # hesaplaşmadan kaçılamaz). Hesaplaşmada ya da başlatma başarısızsa kalkar.
    key=_match_lock_key(room_id,m);locked=[]
    for seat,pid in m['player_ids'].items():
        if room.state.players[seat].bot or not STORE.get(pid):continue
        STORE.lock_match_chips(pid,key,required);locked.append(pid)
    m['match_lock']={'key':key,'pids':locked}
    return True,'stake_checked'

def _match_lock_key(room_id:str,m:dict)->str:
    return f"{room_id}:{m.get('created_at',0)}:{int(m.get('match_seq',0) or 0)}"

def _release_match_locks(room_id:str,pid:str|None=None)->None:
    m=ROOM_META.get(room_id)
    lock=(m or {}).get('match_lock') or {}
    key=lock.get('key')
    if not key:return
    pids=[pid] if pid else list(lock.get('pids') or [])
    for p in pids:
        try:STORE.unlock_match_chips(p,key)
        except Exception:pass
    if pid:
        lock['pids']=[p for p in lock.get('pids') or [] if p!=pid]
    else:
        m['match_lock']={}


DISCONNECT_GRACE_SECONDS=45
# El bitince kimse "Sonraki el"e basmazsa yeni elin kendiliğinden başlama süresi.
NEXT_HAND_AUTO_SECONDS=30
ALLOWED_ENTRY_FEES=(500,1000,2000,5000,10000,20000,25000,50000,100000,250000,500000,1000000,5000000)
QUICK_BOT_FILL_SECONDS=15
BOT_NAMES={'easy':'Kolay Bot','medium':'Normal Bot','hard':'Zor Bot'}

LEVEL_BAND=8       # ilk 8 sn: seviye farkı en fazla 8
LEVEL_BAND_RELAX_SECONDS=8

def _level_compatible(room_id:str,my_level:int)->bool:
    """Seviyeye göre eşleştirme: odadaki insanlarla fark LEVEL_BAND içinde olmalı;
    oda 8 sn'den eskiyse sınır kalkar (az oyunculu saatlerde beklememek için)."""
    m=ROOM_META.get(room_id) or {}
    if _now()-float(m.get('created_at',_now()))>=LEVEL_BAND_RELAX_SECONDS:return True
    for pid in (m.get('player_ids') or {}).values():
        acc=STORE.get(pid)
        if acc and abs(int(acc.get('level',1) or 1)-my_level)>LEVEL_BAND:return False
    return True


def _fill_bots_and_start(room_id:str,level:str='medium')->bool:
    """Bekleme odasındaki boş koltukları botla doldurup maçı atomik biçimde başlatır."""
    room=ROOMS.get(room_id);m=_ensure_meta(room_id)
    level=str(m.get('bot_level') or level)
    if not room or room.state.phase!='waiting' or room.state.started:return False
    if _human_count(room_id)<1:return False
    # Önce tüm gerçek oyuncuların bakiyesini doğrula. Başarısız kontrolde
    # koltuklara bot yazıp arayüzü dolu gösterme; bu eski sessiz takılma hatasıydı.
    ok,_code=_charge_entries(room_id)
    if not ok:
        m['quick_fill_error']=_code
        _touch(room_id)
        return False
    level=level if level in BOT_NAMES else 'medium'
    names=['Mert','Ayşe','Kemal','Eylül','Deniz','Zeynep','Emre','Elif']
    # Kullanıcının bekleme ekranında bilinçli olarak seçtiği botları koru.
    # Yalnızca gerçekten boş placeholder koltuklarına otomatik bot ekle.
    explicit=set(m.setdefault('bot_seats',set()))
    auto_added=[]
    for seat in range(4):
        if seat in m.get('player_ids',{}):
            continue
        p=room.state.player(seat)
        if seat in explicit and p.bot:
            continue
        m['bot_seats'].add(seat)
        p.bot=True;p.bot_level=level;p.user_id=f'bot-seat-{seat}';p.name=names[(seat + int(room.state.round_index or 0)) % len(names)]
        auto_added.append(seat)
    # Bot doluluğu ayrı bir ölçüdür; hızlı eşleşmede bir insan + üç bot
    # gerçek dört koltuklu bir masadır ve otomatik başlatılabilir.
    if _occupied_count(room_id) < 4:
        for seat in auto_added:
            m['bot_seats'].discard(seat)
            p=room.state.player(seat);p.bot=True;p.user_id=f'bot-seat-{seat}';p.name='Boş Koltuk'
        m['quick_fill_error']='empty_seats'
        _touch(room_id)
        return False
    started=room.start_match(0)
    if not started.ok:
        # Yalnızca bu çağrıda oluşturduğumuz botları geri al; kullanıcının
        # önceden seçtiği zorluk ve bot koltukları aynen korunur.
        for seat in auto_added:
            m['bot_seats'].discard(seat)
            p=room.state.player(seat);p.bot=True;p.user_id=f'bot-seat-{seat}';p.name='Boş Koltuk'
        _release_match_locks(room_id)
        m['economy_charged']=False
        m['quick_fill_error']=started.code
        _touch(room_id)
        return False
    m['bot_filled']=True;m['quick_fill_error']=None
    _canak_round_start(room_id)
    _announce_in_game(room_id)
    _touch(room_id)
    return True

def _drop_undecided(room_id:str)->None:
    """TEKRAR OYNA demeyen oyuncuların koltuğunu boşaltır ve haber verir."""
    m=ROOM_META.get(room_id) or {}
    for seat in sorted(m.get('rematch_pending') or set()):
        if seat in m.get('player_ids',{}):
            _free_seat_to_placeholder(room_id,seat)
            _evict_seat(room_id,seat,'rematch_not_chosen')
    m['rematch_pending']=set()

async def _quick_fill_after_delay(room_id:str)->None:
    # If entry preflight fails, keep the queue alive and retry after ten seconds.
    # This avoids a permanently expired countdown after a player tops up their balance.
    try:
        while True:
            m=ROOM_META.get(room_id) or {}
            deadline=float(m.get('quick_fill_at',_now()+QUICK_BOT_FILL_SECONDS) or _now())
            await asyncio.sleep(max(0.0, deadline-_now()))
            room=ROOMS.get(room_id);m=ROOM_META.get(room_id) or {}
            if not room or room.state.phase!='waiting' or room.state.started:return
            # TEKRAR OYNA demeyen (MENÜ'ye basmadan uygulamayı kapatan vb.) oyuncu
            # yeni maça alınmaz; koltuğu boşalır, bot/gerçek oyuncu oturur.
            _drop_undecided(room_id)
            if not m.get('quick_match') or _human_count(room_id)<1:return
            if _fill_bots_and_start(room_id,'medium'):
                await _broadcast(room_id)
                return
            if room.state.phase!='waiting' or room.state.started or _human_count(room_id)<1:return
            m['quick_fill_at']=_now()+10
            m['quick_fill_retry_count']=int(m.get('quick_fill_retry_count',0) or 0)+1
            _touch(room_id)
            await _broadcast(room_id)
    finally:
        # A cancelled timer may be replaced immediately (for example after a
        # room is re-queued). Never let the old task remove the new task handle.
        current=asyncio.current_task()
        if QUICK_FILL_TASKS.get(room_id) is current:
            QUICK_FILL_TASKS.pop(room_id,None)

def _schedule_quick_fill(room_id:str)->None:
    task=QUICK_FILL_TASKS.get(room_id)
    if task and not task.done():return
    m=_ensure_meta(room_id)
    m.setdefault('quick_fill_at',_now()+QUICK_BOT_FILL_SECONDS)
    QUICK_FILL_TASKS[room_id]=asyncio.create_task(_quick_fill_after_delay(room_id))


def _record_round_if_finished(room_id:str):
    room=ROOMS.get(room_id);m=ROOM_META.get(room_id)
    if not room or not m or room.state.phase!='finished':return
    idx=int(room.state.round_index);recorded=m.setdefault('recorded_rounds',set())
    if idx in recorded:return
    recorded.add(idx)
    flags=dict(room.state.round_finish_flags or {})
    winner=room.state.winner_seat
    for seat,pid in list(m.get('player_ids',{}).items()):
        if not STORE.get(pid):continue
        player=room.state.players.get(seat)
        STORE.record_round(
            pid,
            opening_mode=getattr(player,'opening_mode',None),
            winner=(winner==seat),
            okey_finish=bool(flags.get('joker_finish')),
            pair_finish=bool(flags.get('pair_finish')),
        )
    _table_canak(room_id,room,m,flags,winner)

def _canak_fee(room)->int:
    """Masa çanağı: her el başında her gerçek oyuncu giriş bedelinin yönetici
    panelindeki oranı kadar (varsayılan %10) koyar."""
    pct=max(0,min(50,int(STORE.economy().get('canak_percent',10))))
    if pct<=0:return 0
    fee=max(50,int(room.state.entry_fee or 0)*pct//100)
    return fee*(2 if room.state.turbo else 1)

def _canak_round_start(room_id:str)->None:
    """El başında her gerçek oyuncu çanağa payını koyar (el başına bir kez)."""
    room=ROOMS.get(room_id);m=ROOM_META.get(room_id)
    if not room or not m or m.get('practice') or not m.get('canak_enabled',True):return
    if not room.state.started or room.state.phase=='waiting':return
    key=f"{m.get('created_at',0)}:{int(m.get('match_seq',0) or 0)}:{int(room.state.round_index)}"
    if m.get('canak_charged_key')==key:return
    m['canak_charged_key']=key
    fee=_canak_fee(room)
    for seat,pid in list(m.get('player_ids',{}).items()):
        if room.state.players[seat].bot or not STORE.get(pid):continue
        if STORE.debit(pid,fee,'table_canak',notify=False,ignore_lock=True):
            m['canak_pot']=int(m.get('canak_pot',0) or 0)+fee

def _table_canak(room_id:str,room,m:dict,flags:dict,winner)->None:
    """Çanak okey: okeyle ya da çiftten biten oyuncu masadaki çanağı kırar ve alır.
    Kırılmazsa çanak aynı masada bir sonraki ele devreder."""
    if m.get('practice') or not m.get('canak_enabled',True):return
    _canak_round_start(room_id)
    if winner is None or not (flags.get('joker_finish') or flags.get('pair_finish')):return
    pot=int(m.get('canak_pot',0) or 0)
    if pot<=0:return
    pid=m.get('player_ids',{}).get(winner)
    if not pid or room.state.players[winner].bot or not STORE.get(pid):return
    # Etkinlik: "Çanak 2 katı" gibi canlı etkinlikler çanağı büyütür (ev sahibinden).
    try:
        from app.api.phase4 import _svc as _p4
        mult=max([float((ev.get('config') or {}).get('canak_multiplier',1) or 1) for ev in _p4()._active_events()] or [1.0])
        pot=int(pot*max(1.0,min(5.0,mult)))
    except Exception:
        pass
    STORE.credit(pid,pot,'table_canak_win',notify=False)
    kind='okey' if flags.get('joker_finish') else 'cift'
    name=room.state.players[winner].name
    m['canak_pot']=0
    m['canak_last']={'seat':int(winner),'name':name,'amount':pot,'kind':kind,'at':int(_now()*1000)}
    try:
        STORE.add_notification(pid,'Çanağı kırdın!',f'{pot:,} altın masa çanağı senin.'.replace(',','.'),'canak',{'room_id':room_id})
        room._emit_table_event('canak_break',int(winner),f'{name} ÇANAĞI KIRDI • +{pot:,}'.replace(',','.'),{'amount':pot,'kind':kind})
    except Exception:
        pass

def _hand_multipliers(room)->list[int]:
    """Biten (iptal edilmemiş) her elin turbo çarpanı. Eski kayıtlarda el
    kaydında çarpan yoksa kırılımdaki değere bakılır."""
    out=[]
    for h in list(room.state.round_history or []):
        if h.get('cancelled'):continue
        mult=h.get('multiplier')
        if mult is None:
            for row in (h.get('breakdown') or {}).values():
                if isinstance(row,dict) and row.get('multiplier') is not None:
                    mult=row.get('multiplier');break
        try:mult=int(mult or 0)
        except Exception:mult=0
        if mult>0:out.append(mult)
    return out

def _single_opener_seat(room):
    """Son el kırılımında tam bir 'opened' kaydı varsa ve tam bir oyuncu açtıysa o koltuk.
    Kayıt eksikse ekonomiye dokunulmaz (eski testler ve eksik görüntüler)."""
    rows=getattr(room.state,'round_breakdown',None) or {}
    if not isinstance(rows,dict) or len(rows)<4:
        return None
    opened=[]
    for seat,row in rows.items():
        if not isinstance(row,dict) or 'opened' not in row:
            return None
        if row.get('opened'):
            try: opened.append(int(seat))
            except Exception: return None
    return opened[0] if len(opened)==1 else None


def _seated_in_active_game(player_id:str)->str|None:
    """Oyuncu şu an başlamış ve bitmemiş bir masada oturuyorsa o masanın kimliği."""
    for rid,m in list(ROOM_META.items()):
        if player_id not in ((m.get('player_ids') or {}).values()):continue
        r=ROOMS.get(rid)
        if r is not None and getattr(r.state,'started',False) and not getattr(r.state,'match_finished',False):
            return rid
    return None


def _room_people(room_id:str)->set[str]:
    m=ROOM_META.get(room_id) or {}
    people={pid for pid in (m.get('player_ids') or {}).values() if pid}
    people|={str(pid) for pid in (m.get('spectators') or {})}
    return people


AFK_STRIKES_FOR_BOT=3
GIFT_GLOBAL_S=5.0        # küçük hediyeden sonra herhangi bir hediye için bekleme
GIFT_GLOBAL_BIG_S=10.0   # tam ekran gösteriden sonra


def gift_global_wait(gift_id:str,everyone:bool=False)->float:
    big=str(GIFT_CATALOG.get(gift_id,{}).get('style'))=='big'
    wait=GIFT_GLOBAL_BIG_S if big else GIFT_GLOBAL_S
    # Sahip: bekleme 5–10 sn arası olsun, fazla uzun olmasın.
    return min(10.0,wait*1.5) if everyone else wait


FRIEND_TABLE_PING_GAP=6*3600


def _ping_friends_table(actor_id:str, room_id:str, event:str, title:str, message:str):
    """Arkadaş masa kurunca / oturunca / başlatınca. Oyundaki kişiye telefon push'u gitmez
    (push_to_player çevrimiçiysen 0 döner); ikisine de uygulama içi kayıt düşer.
    Aynı olay 20 dk içinde tekrarlanmaz."""
    acc=STORE.get(actor_id) or {}
    friends=list(acc.get('friends') or [])[:40]
    if not friends:return
    now=time.time()
    name=str(acc.get('name') or 'Arkadaşın')[:18]
    same_room=_room_people(room_id)
    for fid in friends:
        # Aynı masadaki (oyuncu ya da izleyici) arkadaşa "X oyunda" denmez; o zaten orada.
        # Başka bir masada oyun oynayan arkadaş da rahatsız edilmez (oyun sonrası zilde de birikmez).
        if fid in same_room or _seated_in_active_game(fid):continue
        # STORE.get kopya döndürür: kısıtlama kaydı kalıcı olsun diye asıl kayıt kullanılır
        # (eskiden kayıt kopyaya yazılıyordu, 20 dk sınırı hiç işlemiyordu → her girişte bildirim).
        other=(STORE._data.get('accounts') or {}).get(fid)
        if not other:continue
        prefs=other.get('notification_prefs') or {}
        if prefs.get('friend') is False or prefs.get('friend_table') is False:
            continue
        meta=other.setdefault('notif_meta',{})
        recent=meta.setdefault('friend_table',{})
        key=f'{event}:{room_id}:{actor_id}'
        # Aynı arkadaştan en fazla 6 saatte bir: her masaya girişte/oyuna başlayışta
        # arkadaşlara tekrar tekrar "X oyunda" gitmesin (sahip geri bildirimi 13 Aralık).
        actor_key=f'actor:{actor_id}'
        if now-float(recent.get(actor_key,0) or 0)<FRIEND_TABLE_PING_GAP:
            continue
        recent[key]=now;recent[actor_key]=now
        if len(recent)>40:
            for old in list(recent)[:10]:
                recent.pop(old,None)
        STORE.add_notification(fid,title,message,'friend_table',{
            'from_id':actor_id,'from_name':name,'room_id':room_id,'event':event,'dedupe':key,
        })


def _announce_in_game(room_id:str)->None:
    """Arkadaşlara tek mesaj: masa kurulunca/oturunca değil, oyun başlayınca '{isim} oyunda'."""
    r=ROOMS.get(room_id);m=ROOM_META.get(room_id)
    if not r or not m or m.get('practice') or m.get('friends_announced'):return
    if not r.state.started or r.state.phase=='waiting':return
    m['friends_announced']=True
    for pid in list((m.get('player_ids') or {}).values()):
        if not pid:continue
        acc=STORE.get(pid) or {}
        name=str(acc.get('name') or 'Arkadaşın')[:18]
        _ping_friends_table(pid,room_id,'playing',f'{name} oyunda',f'{name} oyuna girdi')


def _nobody_opened(room)->bool:
    """101'de maçın oynanan hiçbir elinde kimse açmadı mı (Klasik Okey hariç)."""
    if getattr(room.state,'variant','')=='duz':return False
    hands=[h for h in (room.state.round_history or []) if not h.get('cancelled')]
    if not hands:return False
    for h in hands:
        # Yalnız deste bitişiyle kapanan ve 4 oyuncunun da "açmadı" olarak
        # kaydedildiği eller sayılır; biri bitirdiyse ya da kayıt eksikse iade yok.
        if h.get('reason')!='stock_empty' or h.get('winner_seat') is not None:return False
        rows=list((h.get('breakdown') or {}).values())
        if len(rows)<4 or any(('opened' not in b) or b.get('opened') for b in rows):return False
    return True


def _settle_cup(room_id:str,m:dict,rank_by_seat:dict)->None:
    """Kupa masasında tur sonucunu işler; diğer maçlarda ara sıra bilet düşürür."""
    from app.services.cup import Cup,maybe_drop
    cup=Cup(STORE) if m.get('cup') else None
    for seat,pid in list(m['player_ids'].items()):
        try:
            if cup:
                result=cup.finish_stage(pid,room_id,int(rank_by_seat[seat]))
                if result:m.setdefault('cup_results',{})[int(seat)]=result
            elif not ROOMS[room_id].state.players[seat].bot:
                with STORE._lock:
                    acc=(STORE._data.get('accounts') or {}).get(pid)
                    if acc is not None and maybe_drop(acc,'match'):
                        m.setdefault('ticket_drops',{})[int(seat)]=1
        except Exception as exc:
            print(f'OKEYX_CUP_SETTLE_FAIL {type(exc).__name__}:{exc}',flush=True)

def _settle_if_finished(room_id:str):
    try:
        _settle_match(room_id)
    finally:
        m=ROOM_META.get(room_id)
        if m and m.get('settled'):_release_match_locks(room_id)

def _settle_match(room_id:str):
    room=ROOMS.get(room_id);m=ROOM_META.get(room_id)
    if not room or not m or m.get('settled') or not room.state.match_finished:return
    if m.get('practice'):
        # Antrenman: bahis, XP, lig ve turnuva puanı yok (bot çiftliği olmasın).
        m['settled']=True
        return
    scores=room.state.total_scores
    if not scores:return

    # Turbo çok elli maç (kullanıcı kararı): her elin bittiği andaki çarpanlar
    # TOPLANIR (×7 + ×4 + ×5 = ×16). 1. ve 2.'nin sabit 2,5 payı maç başına bir kez.
    hand_multipliers=_hand_multipliers(room) if room.state.turbo else []
    x=max(1,sum(hand_multipliers) if hand_multipliers else int(room.state.multiplier if room.state.turbo else 1))
    stake=max(0,int(room.state.entry_fee))

    def remaining(seat:int)->int:
        return int(room.state.round_breakdown.get(seat,{}).get('remaining_points',room.state.round_breakdown.get(seat,{}).get('rack',0)))

    # Sıralama her zaman gerçek el/maç puanına göre: çift açanın x2'si,
    # açmayanın 202'si ve +101 cezalar dahil. Eşitlikte elde kalan az olan önde.
    def rank_key(seat:int):
        return (int(scores.get(seat,0)),remaining(seat),seat)

    ordered=sorted(range(4),key=rank_key)
    rank_by_seat={seat:i+1 for i,seat in enumerate(ordered)}

    # Ekonomi (kullanıcı kararı):
    # • Turbo: x = oyunun BİTTİĞİ andaki turbo çarpanı (sunucu belirler).
    #   1. masa ücretinin (X + 2.5) katını alır (x5 → 7.5x, x10 → 12.5x),
    #   2. telafi olarak sabit 2.5 katını alır, 3. ve 4. X katını kaybeder.
    # • Standart: kazanan diğer üç oyuncunun masa ücretini alır, onlar
    #   masa ücretini kaybeder.
    if room.state.turbo:
        loss=int(stake*x)
        first_win=int(round(stake*(x+2.5)))
        second_win=int(round(stake*2.5))
        solo_deltas={
            ordered[0]: first_win,
            ordered[1]: second_win,
            ordered[2]: -loss,
            ordered[3]: -loss,
        }
    else:
        same_loss=int(stake)
        solo_deltas={
            ordered[0]: 3*same_loss,
            ordered[1]: -same_loss,
            ordered[2]: -same_loss,
            ordered[3]: -same_loss,
        }

    if room.state.team_mode=='paired':
        team_scores=room.team_score_map(scores)
        winning_team=min(team_scores,key=lambda t:(team_scores[t],t))
        winning_seats=set(room.team_members(winning_team))
        deltas={seat:(stake*x if seat in winning_seats else -stake*x) for seat in range(4)}
        winner_ids=[pid for seat,pid in m['player_ids'].items() if seat in winning_seats]
        result_kind='paired'
    else:
        deltas=solo_deltas
        winning_seats={ordered[0],ordered[1]} if room.state.turbo else {ordered[0]}
        winner_ids=[pid for seat,pid in m['player_ids'].items() if seat in winning_seats]
        result_kind='solo'
        # Yalnız bir oyuncu açtıysa ödül kural kazananına gider. Açmayan (turbo 2.
        # sırası dahil) pozitif altın almaz. 202 puan cezası ayrıdır, buraya eklenmez.
        opener=_single_opener_seat(room)
        if opener is not None:
            winner=ordered[0]
            for seat in list(deltas):
                if seat!=winner and int(deltas.get(seat,0))>0:
                    deltas[seat]=0
            winning_seats={winner}
            winner_ids=[pid for seat,pid in m['player_ids'].items() if seat in winning_seats]

    # Klasik Okey beraberliği (sahip kararı 14.12): koltuk numarası kazananı
    # belirlemez. Herkes eşit puandaysa (ör. deste bitti, herkes 0) giriş
    # ücretleri iade edilir; en iyi puanda eşit olanlar potu eşit paylaşır.
    if room.state.variant=='duz' and room.state.team_mode!='paired' and not room.state.turbo:
        best=min(int(scores.get(seat,0)) for seat in range(4))
        tied=[seat for seat in range(4) if int(scores.get(seat,0))==best]
        if len(tied)==4:
            deltas={seat:0 for seat in range(4)}
            winner_ids=[];winning_seats=set();result_kind='refund_tie'
        elif len(tied)>1:
            losers=[seat for seat in range(4) if seat not in tied]
            pot=int(stake)*len(losers)
            share,rest=divmod(pot,len(tied))
            deltas={seat:-int(stake) for seat in losers}
            for i,seat in enumerate(sorted(tied)):
                deltas[seat]=share+(1 if i<rest else 0)
            winning_seats=set(tied)
            winner_ids=[pid for seat,pid in m['player_ids'].items() if seat in winning_seats]
            result_kind='split_tie'

    # 101 kuralı (kullanıcı kararı): maçta kimse el açmadıysa herkes masa giriş
    # ücretini geri alır — kimse altın kaybetmez, kimse kazanmaz.
    if _nobody_opened(room):
        deltas={seat:0 for seat in range(4)}
        winner_ids=[]
        winning_seats=set()
        result_kind='refund_nobody_opened'

    commission_rate=max(0,min(30,int(STORE.economy().get('commission_percent',15))))/100.0
    gross_deltas={seat:int(v) for seat,v in deltas.items()}
    commissions={seat:(int(round(v*commission_rate)) if v>0 else 0) for seat,v in gross_deltas.items()}
    net_deltas={seat:gross_deltas[seat]-commissions[seat] for seat in gross_deltas}
    house_fee=sum(commissions.values())
    gross_total=sum(gross_deltas.values())
    net_total=sum(net_deltas.values())

    # Turbo ödülü kullanıcı kararıyla sıfır toplamlı değildir; standart ve
    # eşli masalar sıfır toplamlı kalmalı.
    zero_sum_required=not (room.state.turbo and room.state.team_mode!='paired')
    if (zero_sum_required and gross_total!=0) or net_total+house_fee!=gross_total:
        m['settlement']={'status':'blocked','error':'economy_invariant','gross_total':gross_total,'net_total':net_total,'house_fee':house_fee}
        m['settled']=True
        return

    # Kalıcı tek seferlik anahtar: sunucu yeniden başlayıp oda görüntüsü
    # "settled=False" ile geri gelse bile aynı maç ikinci kez ödenmez.
    # Tek parça hesaplaşma: anahtar, düşmeler ve ödemeler hesap deposunun
    # kilidi altında yapılır; kalıcı kayıt (2 sn'lik Supabase fotoğrafı) bu
    # işlemin ortasını asla yakalayamaz — ya hepsi ya hiçbiri kaydedilir.
    with STORE._lock:
        settle_key=f"{room_id}:{m.get('created_at',0)}:{int(m.get('match_seq',0) or 0)}"
        if not STORE.claim_once('match_settlement',settle_key):
            m['settled']=True
            m.setdefault('settlement',{'status':'duplicate_blocked','key':settle_key})
            return
        m['settled']=True

        # Önce kaybedenlerden düş (bakiyede olan kadar — maç ortasında harcayan
        # oyuncu hesaplaşmayı kilitleyemez), sonra kazananlara gerçekten tahsil
        # edilen tutar kadar öde. Böylece hiçbir durumda yoktan para doğmaz.
        participants=[]
        applied=[]
        requested=0;collected=0
        for seat,pid in m['player_ids'].items():
            participants.append({'id':pid,'name':room.state.players[seat].name,'seat':seat})
        for seat,pid in m['player_ids'].items():
            delta=int(net_deltas.get(seat,0))
            if delta>=0:continue
            if not STORE.get(pid):
                collected+=-delta;requested+=-delta  # hesabı olmayan (bot devri) — eski davranış
                continue
            took=STORE.debit_upto(pid,-delta,f'{room.state.room_name} • {rank_by_seat[seat]}. sıra')
            requested+=-delta;collected+=took
            if took!=-delta:
                net_deltas[seat]=-took;gross_deltas[seat]=-took
            applied.append({'seat':seat,'delta':-took,'gross':-took,'commission':0,'ok':True,'shortfall':(-delta)-took})
        shortfall=max(0,requested-collected)
        turbo_solo=bool(room.state.turbo and room.state.team_mode!='paired')
        # Turbo (sahip kararı 14.12): altını yetmeyen kaybeden elindekinin hepsini
        # öder; tahsil edilemeyen kısım kazananlara ÖDENMEZ (eskiden yoktan altın
        # doğuyordu). Kesinti önce 2.'nin, sonra 1.'nin payından yapılır: kaybedenin
        # altını önce 1.'ye gider.
        if shortfall and turbo_solo:
            # Turbo ödül tasarımı sıfır toplamlı değil (düşük çarpanda masa ekler,
            # yüksek çarpanda masaya kalır). Kesinti, tahsil edilemeyen kadar ama
            # kazananlara toplanandan fazlasını vermeyecek ölçüde: min(eksik, ödenecek − toplanan).
            payout=sum(max(0,int(gross_deltas.get(seat,0))) for seat in gross_deltas)
            left=max(0,min(shortfall,payout-collected))
            for seat in (ordered[1],ordered[0]):
                if left<=0:break
                g=int(gross_deltas.get(seat,0))
                if g<=0:continue
                cut=min(g,left);left-=cut
                gross_deltas[seat]=g-cut
                commissions[seat]=int(round(gross_deltas[seat]*commission_rate))
                net_deltas[seat]=gross_deltas[seat]-commissions[seat]
            house_fee=sum(commissions.values())
        if shortfall and not turbo_solo and requested>0:
            total_pos=sum(v for v in gross_deltas.values() if v>0) or 1
            for seat in list(gross_deltas):
                if gross_deltas[seat]>0:
                    cut=-(-shortfall*gross_deltas[seat]//total_pos)  # yukarı yuvarla: asla fazla ödeme yok
                    gross_deltas[seat]=max(0,gross_deltas[seat]-cut)
                    commissions[seat]=int(round(gross_deltas[seat]*commission_rate))
                    net_deltas[seat]=gross_deltas[seat]-commissions[seat]
            house_fee=sum(commissions.values())
        for seat,pid in m['player_ids'].items():
            delta=int(net_deltas.get(seat,0))
            if delta<=0 or not STORE.get(pid):continue
            got=STORE.credit(pid,delta,f'{room.state.room_name} • {rank_by_seat[seat]}. sıra • %{int(round(commission_rate*100))} masa komisyonu sonrası',notify=False)
            got=delta if got is None else int(got)
            # delta: cüzdana GERÇEKTE eklenen; requested: hesaplanan ödül. Bakiye
            # tavanında kırpılırsa capped=true (kayıt ile cüzdan hep tutarlı).
            applied.append({'seat':seat,'delta':got,'requested':delta,'capped':got<delta,'gross':gross_deltas[seat],'commission':commissions[seat],'ok':True})
        try:
            STORE.record_pair_results([{'pid':pid,'delta':int(net_deltas.get(seat,0)),'rank':rank_by_seat[seat]}
                                       for seat,pid in m['player_ids'].items() if not room.state.players[seat].bot])
        except Exception:
            pass
    _settle_cup(room_id,m,rank_by_seat)
    gross_total=sum(gross_deltas.values());net_total=sum(net_deltas.values())
    # Son maç kaydı: masada olmayan (çıkmış / bağlantısı kopmuş, yerine bot oynamış)
    # oyuncu lobiye dönünce sonucu görür.
    for seat,pid in m['player_ids'].items():
        try:
            STORE.set_last_match(pid,{
                'id':settle_key,'room':room.state.room_name,'turbo':bool(room.state.turbo),
                'variant':room.state.variant,'rank':int(rank_by_seat.get(seat,0)),'delta':int(net_deltas.get(seat,0)),
                'away':not bool((m.get('connected') or {}).get(seat)),'kind':'finished','at':_now(),
            })
        except Exception:
            pass

    finish_flags=dict(room.state.round_finish_flags or {})
    # Active LiveOps events now affect real match progression, not only a
    # decorative banner. Keep the strongest concurrent XP multiplier.
    now_ms=int(time.time()*1000)
    xp_multiplier=1.0
    # Etkinlik XP katı: yönetici etkinlikleri + kendiliğinden dönen (hafta sonu vb.).
    # (Eski kod yanlış anahtardan ve milisaniyeyle okuyordu; etkinlik XP'si hiç işlemiyordu.)
    try:
        from app.api.phase4 import _svc as _p4
        for ev in _p4()._active_events():
            xp_multiplier=max(xp_multiplier,float((ev.get('config') or {}).get('xp_multiplier',1.0) or 1.0))
    except Exception:
        xp_multiplier=1.0
    STORE.settle_match(
        participants,winner_ids[0] if winner_ids else None,0,room.state.max_rounds,
        {'scores':scores,'winner_ids':winner_ids,'paired':room.state.team_mode=='paired','finish_flags':finish_flags,'variant':room.state.variant,'turbo':bool(room.state.turbo),'game_type':('duz' if room.state.variant=='duz' else 'okey101'),
         # Lig puanı: en az 2 gerçek oyuncu, şifresiz/özel olmayan masa.
         'ranked':bool(len([1 for pp in participants if pp.get('id')])>=2 and not m.get('password_hash') and not m.get('invited_player_ids'))},
        xp_multiplier=xp_multiplier,
    )
    canak_add=max(0,int(round(house_fee*0.02)))
    canak_balance=STORE.add_canak(canak_add,room_id)
    canak_explosion=None
    if finish_flags.get('joker_finish') or finish_flags.get('pair_finish'):
        canak_explosion=STORE.pop_canak(winner_ids,room_id)
        canak_balance=STORE.canak_state().get('balance',0)

    rankings=[]
    for seat in ordered:
        pid=m['player_ids'].get(seat)
        acc=STORE.get(pid) if pid else None
        rankings.append({
            'rank':rank_by_seat[seat],'seat':seat,'name':room.state.players[seat].name,
            'score':int(scores.get(seat,0)),'remaining':remaining(seat),
            'remaining_points':remaining(seat),
            'remaining_tile_count':int(room.state.round_breakdown.get(seat,{}).get('remaining_tile_count',len(room.state.players[seat].hand))),
            'delta':int(net_deltas.get(seat,0)),'gross_delta':int(gross_deltas.get(seat,0)),
            'commission':int(commissions.get(seat,0)),
            'balance_after':int((acc or {}).get('chips',0) or 0) if acc else None,
            'team':room.team_of(seat) if room.state.team_mode=='paired' else None,
        })

    m['settlement']={
        'stake':stake,'multiplier':x,'hand_multipliers':hand_multipliers,'mode':'turbo' if room.state.turbo else 'standard',
        'team_mode':room.state.team_mode,'result_kind':result_kind,'rankings':rankings,
        'winner_seat':(None if result_kind in ('refund_nobody_opened','refund_tie') else ordered[0]),'winner_seats':sorted(winning_seats),
        'team_scores':room.team_score_map(scores),
        'commission_rate':commission_rate,'house_fee':house_fee,
        'gross_ledger_total':gross_total,'net_ledger_total':net_total,
        'wallet_applied':applied,'shortfall':shortfall,'settle_key':settle_key,
        'wallet_ok':all(x.get('ok',False) for x in applied),
        'canak_contribution':canak_add,'canak_balance':canak_balance,'canak_explosion':canak_explosion,'xp_multiplier':xp_multiplier,
    }
    m['settled']=True


_CHAT_BLOCK_PATTERNS=(
    re.compile(r'https?://',re.I),
    re.compile(r'www\.',re.I),
)
_CHAT_MASK_WORDS=('amk','aq','orospu','sik','piç','pic')

def _moderate_chat_text(value:str)->str:
    from app.core.textfilter import mask,is_spam
    text=' '.join((value or '').split())
    if not text:raise HTTPException(400,'empty_message')
    if any(p.search(text) for p in _CHAT_BLOCK_PATTERNS):raise HTTPException(400,'chat_link_not_allowed')
    if is_spam(text):raise HTTPException(400,'chat_spam_detected')
    text,_flag=mask(text)
    return text[:120]

def _append_chat(room_id:str,seat:int,kind:str,value:str,to_seat:int|None=None)->dict:
    room=ROOMS[room_id];m=_ensure_meta(room_id)
    p=room.state.player(seat)
    target=room.state.player(to_seat) if to_seat is not None and 0<=int(to_seat)<4 else None
    event={'id':uuid.uuid4().hex[:10],'seat':seat,'player_id':m.get('player_ids',{}).get(seat),'name':p.name,'kind':kind,'value':value[:120],'to_seat':to_seat,'to_name':target.name if target else None,'created_at':int(_now())}
    if kind=='gift':
        reactions=m.setdefault('reactions',[])
        reactions.append(event);m['reactions']=reactions[-20:]
    else:
        m['chat'].append(event);m['chat']=m['chat'][-30:]
        # Görünüm son mesajlarla sınırlı; kalıcı geçmiş ayrıca tutulur.
        m.setdefault('chat_archive',[]).append(event);m['chat_archive']=m['chat_archive'][-1000:]
    return event

@router.get('/lobby/rooms')
def list_rooms(player_id:str|None=None):
    out=[]
    for rid,r in list(ROOMS.items()):
        st=r.state;m=_ensure_meta(rid,legacy=True)
        if player_id and (_blocked_with_room(m,player_id) or _kicked_recently(m,player_id)):continue
        human=_human_count(rid)
        bot_count=_bot_count(rid)
        occupied=_occupied_count(rid)
        if st.phase!='waiting' or m.get('cup'):continue
        # Maçı bitmiş (rövanş bekleyen) masa lobide "DOLU" diye kalmasın.
        if getattr(st,'match_finished',False):continue
        # Hayalet oda: içinde gerçek oyuncu kalmamış ya da gerçek oyuncuların
        # hepsinin bağlantısı 30 saniyeden uzun süredir kopuk olan oda görünmez.
        if human<=0:continue
        seats=[sx for sx,pid in (m.get('player_ids') or {}).items() if pid]
        if seats and not any(m.get('connected',{}).get(sx) for sx in seats):
            gone=[m.get('disconnect_at',{}).get(sx) for sx in seats]
            if all((not g) or _now()-float(g)>30 for g in gone):continue
        # Tek gerçek oyuncu + botlarla dolmuş masa kimsenin katılamayacağı bir
        # özel oyundur; lobide yer kaplamaz.
        if occupied>=4 and human<=1 and bot_count>=3:continue
        out.append({
            'room_id':rid,'name':st.room_name,'variant':st.variant,'entry_fee':st.entry_fee,
            'assisted':st.assisted,'turbo':st.turbo,'rounds':st.max_rounds,'players':occupied,'human_players':human,'bot_players':bot_count,
            'capacity':4,'multiplier':st.multiplier,'phase':st.phase,'started':st.started,'pot':st.pot,'game_mode':('turbo' if st.turbo else 'standard'),'team_mode':st.team_mode,
            'turn_seconds':st.turn_seconds,'locked':bool(m.get('password_hash')),'required_balance':_required_balance(st.entry_fee,st.turbo),
            'owner_name':_owner_name(r,m)
        })
    return {'rooms':out}

# Masadaki sesli hazır replikler (oyuncu kayıtları). Mobil: GameAudio.voiceLines.
VOICE_LINES=frozenset({
    'Hadi kardeşim, ağaç olduk!',
    'Okey bende!',
    'Taşını at da oynayalım!',
    'Bol şans!',
    'Son taş!',
    'Vay be!',
    'Çift gidiyorum!',
    'Eline sağlık!',
    'Ağaç olduk be!',
    'Tek taş kaldı!',
    'Selamün aleyküm masa!',
    'Çaylar benden, taşlar sizden!',
    'Hoş geldin, otur bakalım.',
    'Gösterge bende, alkışlarınızı alayım!',
    'Dur bir dakika, hesap yapıyorum…',
    'Okeyi kim sakladı?',
    'Tamam tamam, bu elde ben yokum…',
    'Bu ne şans be! Taşlara para mı verdin?',
    'Bu taşı atana kahve benden!',
    'Sakin ol şampiyon!',
    'Şu taşlarla fal bakılır!',
    'Bugün taşlar beni sevmedi…',
    'Afiyet olsun, masa benim!',
    'Rövanş istiyorum, hemen!',
    'İyi oyundu, eline sağlık kral!',
})

def _owner_name(r,m)->str:
    """Masa sahibinin görünen adı (oda listesinde gösterilir)."""
    try:
        seat=int(m.get('owner_seat',0) or 0)
        p=r.state.players[seat]
        return str(getattr(p,'name','') or '')[:24]
    except Exception:
        return ''

@router.get('/lobby/live-tables')
def list_live_tables():
    out=[]
    for room_id,room in list(ROOMS.items()):
        state=room.state;m=_ensure_meta(room_id,legacy=True)
        if not state.started or state.match_finished:continue
        players=[]
        for seat in range(4):
            player=state.players[seat]
            players.append({'seat':seat,'name':player.name,'bot':bool(player.bot),'opened':bool(player.opened)})
        out.append({
            'room_id':room_id,'name':state.room_name,'variant':state.variant,
            'turbo':bool(state.turbo),'team_mode':state.team_mode,'entry_fee':int(state.entry_fee),
            'round_index':int(state.round_index),'max_rounds':int(state.max_rounds),
            'phase':state.phase,'players':players,'spectators':len(m.setdefault('spectators',{})),
            'pot':int(state.pot),'turn_seconds':int(state.turn_seconds),
        })
    out.sort(key=lambda row:(-int(row['spectators']),-int(row['entry_fee'])))
    return {'tables':out[:30]}

@router.post('/game/{room_id}/spectate')
async def spectate_room(room_id:str,body:SpectatorIn):
    room=ROOMS.get(room_id)
    if not room:raise HTTPException(404,'room_not_found')
    account=_account(body.player_id,body.account_token)
    m=_ensure_meta(room_id,legacy=True);spectators=m.setdefault('spectators',{})
    if body.action=='join':
        if body.player_id in set(m.get('player_ids',{}).values()):raise HTTPException(409,'already_at_table')
        if not _can_spectate(m,body.player_id):raise HTTPException(403,'spectating_closed')
        if len(spectators)>=200 and body.player_id not in spectators:raise HTTPException(409,'spectators_full')
        previous=spectators.get(body.player_id) or {}
        spectators[body.player_id]={
            'player_id':body.player_id,'name':str(account.get('name') or 'Yancı')[:24],
            'avatar_url':account.get('avatar_url'),'points':int(previous.get('points',0) or 0),
            'prediction':dict(previous.get('prediction') or {}),'joined_at':float(previous.get('joined_at') or _now()),'last_seen':_now(),
        }
        _touch(room_id)
        return {'ok':True,'state':_spectator_state(room_id,body.player_id)}
    if body.action=='leave':
        _kick_spectator(room_id,body.player_id,'left');_touch(room_id)
        return {'ok':True}
    spectator=spectators.get(body.player_id)
    if not spectator:raise HTTPException(403,'spectator_not_joined')
    spectator['last_seen']=_now()
    if body.action=='state':
        return {'ok':True,'state':_spectator_state(room_id,body.player_id)}
    if body.action=='react':
        allowed={
            'nazar':('Nazar Boncuğu','totem'),'tea':('Çay','gift'),
            'coffee':('Türk Kahvesi','gift'),'applause':('Alkış','reaction'),
        }
        if body.value not in allowed:raise HTTPException(400,'spectator_reaction_not_allowed')
        if body.to_seat not in range(4):raise HTTPException(400,'target_required')
        last=float(spectator.get('last_reaction_at',0) or 0)
        if _now()-last<1.2:raise HTTPException(429,'spectator_reaction_cooldown')
        spectator['last_reaction_at']=_now();label,reaction_kind=allowed[body.value]
        event={
            'id':uuid.uuid4().hex[:10],'seat':-1,'player_id':body.player_id,
            'name':f"Yancı • {spectator['name']}",'kind':'gift','value':label,
            'reaction_kind':reaction_kind,'spectator':True,'to_seat':body.to_seat,
            'to_name':room.state.player(body.to_seat).name,'created_at':int(_now()),
        }
        m.setdefault('reactions',[]).append(event);m['reactions']=m['reactions'][-20:]
        m.setdefault('spectator_events',[]).append(event);m['spectator_events']=m['spectator_events'][-20:]
        _touch(room_id);await _broadcast(room_id)
        return {'ok':True,'event':event,'state':_spectator_state(room_id,body.player_id)}
    if body.action=='chat':
        mode=str(m.get('spectator_chat') or 'all')
        if mode=='off':raise HTTPException(403,'spectator_chat_off')
        from app.services.community import Community, CommunityError
        c=Community(STORE)
        try:
            c.can_chat(body.player_id)
            text=c._clean(body.value,120)
            c._anti_spam(body.player_id,text,f'spec:{room_id}')
        except CommunityError as e:
            raise HTTPException(e.status,e.code)
        event={'id':uuid.uuid4().hex[:10],'seat':-1,'player_id':body.player_id,'name':spectator['name'],'avatar_url':spectator.get('avatar_url'),
               'kind':'text','value':text,'spectator':True,'created_at':int(_now())}
        m.setdefault('spectator_messages',[]).append(event);m['spectator_messages']=m['spectator_messages'][-500:]
        if mode=='all':
            m['chat'].append(event);m['chat']=m['chat'][-30:]
            m.setdefault('chat_archive',[]).append(event);m['chat_archive']=m['chat_archive'][-1000:]
        _touch(room_id);await _broadcast(room_id)
        return {'ok':True,'event':event,'state':_spectator_state(room_id,body.player_id)}
    if body.action=='predict':
        if not room.state.started or room.state.phase in ('waiting','finished') or int(room.state.turn_no)>2:
            return {'ok':False,'code':'prediction_closed','state':_spectator_state(room_id,body.player_id)}
        allowed={f'winner:{seat}' for seat in range(4)}|{'joker_finish','pair_finish'}
        if body.value not in allowed:raise HTTPException(400,'prediction_not_allowed')
        spectator['prediction']={'round':int(room.state.round_index),'value':body.value,'settled':False,'created_at':int(_now())}
        _touch(room_id)
        return {'ok':True,'state':_spectator_state(room_id,body.player_id)}
    raise HTTPException(400,'bad_spectator_action')

@router.post('/lobby/rooms')
def create_room(body:CreateRoomIn):
    if body.variant not in ('non_fold','fold','duz'):raise HTTPException(400,'bad_variant')
    if body.team_mode not in ('solo','paired'):raise HTTPException(400,'bad_team_mode')
    if body.rounds not in (1,2,3):raise HTTPException(400,'bad_round_count')
    if body.entry_fee not in ALLOWED_ENTRY_FEES:raise HTTPException(400,'bad_entry_fee')
    account=_account(body.player_id,body.account_token,table=True)
    _preflight_balance(account,body.entry_fee,body.turbo)
    r=new_room(
        variant=body.variant,entry_fee=body.entry_fee,assisted=body.assisted,turbo=body.turbo,
        max_rounds=body.rounds,room_name=body.name,waiting=True,turn_seconds=body.turn_seconds,team_mode=body.team_mode,
        random_starter=True,intro_seconds=MATCH_INTRO_SECONDS
    )
    m=_ensure_meta(r.state.room_id);m['legacy']=False
    password=(body.password or '').strip()
    if password:
        if len(password)<3 or len(password)>24:raise HTTPException(400,'bad_room_password')
        m['password_hash']=hashlib.sha256(password.encode('utf-8')).hexdigest()
    token=_bind_human(r.state.room_id,0,body.player_id,account['name'])
    STORE.record_activity('room_created',body.player_id,f'{account["name"]} yeni bir 101 masası açtı',{'room_id':r.state.room_id,'entry_fee':body.entry_fee,'turbo':body.turbo})
    return {'room_id':r.state.room_id,'seat':0,'reconnect_token':token,'state':_state(r.state.room_id,0)}

@router.post('/lobby/quick')
async def quick_room(body:JoinRoomIn):
    """Quick matchmaking: share a real-player queue for up to 15 seconds,
    then fill any remaining seats with server-controlled bots and start.
    Four real players start immediately. The deadline is authoritative and
    is also exposed to clients for an accurate countdown.
    """
    account=_account(body.player_id,body.account_token,table=True)
    requested_fee=body.entry_fee if body.entry_fee in ALLOWED_ENTRY_FEES else 5000
    requested_turbo=bool(body.turbo) if body.turbo is not None else False

    # Reuse the player's active quick room, including a match that started
    # after the first request. A retry must not create a second paid session.
    for rid,r in list(ROOMS.items()):
        meta=_ensure_meta(rid,legacy=True)
        seat=next((s for s,pid in meta.get('player_ids',{}).items() if pid==body.player_id),None)
        if seat is not None and not r.state.match_finished and meta.get('quick_match'):
            if r.state.phase=='waiting':_schedule_quick_fill(rid)
            token=meta['seat_tokens'].get(seat) or _token();meta['seat_tokens'][seat]=token
            return {'room_id':rid,'seat':seat,'reconnect_token':token,'state':_state(rid,seat)}

    _preflight_balance(account,requested_fee,requested_turbo)

    my_level=int(account.get('level',1) or 1)
    # Önce seviyesi yakın odalar, yoksa ayarları aynı herhangi bir bekleyen oda
    # (sahip bildirimi 21.12.2026: iki arkadaş aynı anda hızlı eşleşmeye bastı,
    # seviye farkı yüzünden ayrı odalara düşüp botlarla oynadılar). Bekleyen
    # bir insanla oynamak her zaman botla oynamaktan iyidir.
    candidates=[(rid,r) for rid,r in list(ROOMS.items()) if r.state.phase=='waiting']
    candidates=[x for x in candidates if _level_compatible(x[0],my_level)]+[x for x in candidates if not _level_compatible(x[0],my_level)]
    for rid,r in candidates:
        if r.state.phase!='waiting':continue
        m=_ensure_meta(rid)
        if not m.get('quick_match') or m.get('cup'):continue
        # Herkesin çıktığı eski oda yeniden kullanılmaz (sahip bildirimi
        # 25.12.2026): 15 sn'lik sayacı çoktan dolduğu için ikinci girişte oyun
        # o an botlarla başlıyor, aynı anda basan arkadaş ayrı odaya düşüyordu.
        if _human_count(rid)<1:continue
        if m.get('password_hash'):continue
        if _kicked_recently(m,body.player_id) or _blocked_with_room(m,body.player_id) or _same_device_at_table(m,body.player_id):continue
        if body.turbo is not None and r.state.turbo!=body.turbo:continue
        if body.variant and r.state.variant!=body.variant:continue
        if body.team_mode and r.state.team_mode!=body.team_mode:continue
        if body.entry_fee is not None and r.state.entry_fee!=body.entry_fee:continue
        if body.rounds is not None and r.state.max_rounds!=body.rounds:continue
        if body.assisted is not None and r.state.assisted!=body.assisted:continue
        seat=_free_human_seat(rid)
        if seat is None:continue
        _preflight_balance(account,r.state.entry_fee,r.state.turbo)
        m['legacy']=False
        token=_bind_human(rid,seat,body.player_id,account['name'])
        STORE.record_activity('room_join',body.player_id,f'{account["name"]} hızlı eşleşme masasına katıldı',{'room_id':rid,'entry_fee':r.state.entry_fee,'turbo':r.state.turbo})
        # Four real players -> authoritative server starts the table. No client
        # has to win a race to press START.
        if _human_count(rid)>=4:
            task=QUICK_FILL_TASKS.pop(rid,None)
            if task:task.cancel()
            ok,code=_charge_entries(rid)
            if not ok:raise HTTPException(402,code)
            started=r.start_match(int(m.get('owner_seat',0) or 0))
            if not started.ok:
                _release_match_locks(rid);m['economy_charged']=False
                raise HTTPException(409,started.code)
            _canak_round_start(rid)
            _announce_in_game(rid)
            _touch(rid)
        else:
            _schedule_quick_fill(rid)
        await _broadcast(rid)
        return {'room_id':rid,'seat':seat,'reconnect_token':token,'state':_state(rid,seat)}

    # Create a WAITING quick-match room, not an instant bot table.
    r=new_room(
        room_name='Hızlı Eşleşme',waiting=True,
        turbo=requested_turbo,
        variant=body.variant if body.variant in ('fold','non_fold','duz') else 'non_fold',
        team_mode=body.team_mode if body.team_mode in ('solo','paired') else 'solo',
        entry_fee=requested_fee,
        # Hızlı maç varsayılan tek el; oyuncu ana ekrandan 2 ya da 3 el seçebilir.
        max_rounds=body.rounds if body.rounds in (1,2,3) else 1,
        assisted=True if body.assisted is None else body.assisted,
        random_starter=True,intro_seconds=MATCH_INTRO_SECONDS,
    )
    m=_ensure_meta(r.state.room_id);m['legacy']=False;m['quick_match']=True
    token=_bind_human(r.state.room_id,0,body.player_id,account['name'])
    m['quick_fill_at']=_now()+QUICK_BOT_FILL_SECONDS
    _schedule_quick_fill(r.state.room_id)
    STORE.record_activity('quick_play',body.player_id,f'{account["name"]} hızlı eşleşme kuyruğuna katıldı',{'room_id':r.state.room_id,'entry_fee':r.state.entry_fee,'turbo':r.state.turbo})
    return {'room_id':r.state.room_id,'seat':0,'reconnect_token':token,'state':_state(r.state.room_id,0)}

@router.post('/lobby/cup')
async def cup_room(body:JoinRoomIn):
    """Boğaz Kupası: oyuncuyu kendi turundaki kupa masasına oturtur. 15 sn gerçek
    oyuncu aranır, kalan koltuğu bot doldurur; giriş ücreti ve çanak yoktur."""
    from app.services.cup import STAGES,Cup
    account=_account(body.player_id,body.account_token,table=True)
    for rid,r in list(ROOMS.items()):
        meta=_ensure_meta(rid,legacy=True)
        seat=next((s for s,pid in meta.get('player_ids',{}).items() if pid==body.player_id),None)
        if seat is None or r.state.match_finished:continue
        if meta.get('cup'):
            if r.state.phase=='waiting':_schedule_quick_fill(rid)
            token=meta['seat_tokens'].get(seat) or _token();meta['seat_tokens'][seat]=token
            return {'room_id':rid,'seat':seat,'reconnect_token':token,'state':_state(rid,seat)}
        if r.state.started and not meta.get('practice'):raise HTTPException(409,'other_table_open')
    cup=Cup(STORE)
    run=cup.begin(body.player_id)
    if not run.get('ok'):raise HTTPException(409,run['code'])
    index=int(run['stage']);stage=STAGES[index]
    found=None
    for rid,r in list(ROOMS.items()):
        if r.state.phase!='waiting' or r.state.started:continue
        m=_ensure_meta(rid)
        if int((m.get('cup') or {}).get('stage',-1))!=index or _human_count(rid)<1:continue
        if _kicked_recently(m,body.player_id) or _blocked_with_room(m,body.player_id) or _same_device_at_table(m,body.player_id):continue
        seat=_free_human_seat(rid)
        if seat is not None:found=(rid,r,seat);break
    if found is None:
        r=new_room(
            room_name=f"Boğaz Kupası • {stage['name']}",waiting=True,turbo=False,variant='non_fold',team_mode='solo',
            entry_fee=0,max_rounds=stage['hands'],assisted=True,random_starter=True,intro_seconds=MATCH_INTRO_SECONDS,
        )
        rid=r.state.room_id;seat=0
        m=_ensure_meta(rid);m['legacy']=False;m['quick_match']=True;m['canak_enabled']=False;m['bot_level']=stage['bot']
        m['cup']={'stage':index,'name':stage['name'],'pass':stage['pass'],'coins':stage['coins'],'diamonds':stage['diamonds'],'final':index==len(STAGES)-1}
        m['quick_fill_at']=_now()+QUICK_BOT_FILL_SECONDS
    else:rid,r,seat=found
    m=ROOM_META[rid]
    token=_bind_human(rid,seat,body.player_id,account['name'])
    cup.seated(body.player_id,rid)
    if _human_count(rid)>=4:
        task=QUICK_FILL_TASKS.pop(rid,None)
        if task:task.cancel()
        started=r.start_match(int(m.get('owner_seat',0) or 0))
        if not started.ok:raise HTTPException(409,started.code)
        _announce_in_game(rid)
    else:_schedule_quick_fill(rid)
    _touch(rid)
    await _broadcast(rid)
    return {'room_id':rid,'seat':seat,'reconnect_token':token,'state':_state(rid,seat)}

@router.post('/lobby/practice')
async def practice_room(body:JoinRoomIn):
    """Botlarla antrenman: bahissiz, anında başlar, XP/lig/turnuva puanı vermez."""
    account=_account(body.player_id,body.account_token)
    # Zaten açık bir antrenman masası varsa onu geri ver (çift dokunma/yeniden deneme).
    for rid,r in list(ROOMS.items()):
        meta=_ensure_meta(rid,legacy=True)
        seat=next((s for s,pid in meta.get('player_ids',{}).items() if pid==body.player_id),None)
        if seat is not None and meta.get('practice') and not r.state.match_finished:
            token=meta['seat_tokens'].get(seat) or _token();meta['seat_tokens'][seat]=token
            return {'room_id':rid,'seat':seat,'reconnect_token':token,'state':_state(rid,seat)}
    r=new_room(
        room_name='Antrenman Masası',waiting=True,turbo=False,
        variant=body.variant if body.variant in ('fold','non_fold','duz') else 'non_fold',
        team_mode='solo',entry_fee=0,max_rounds=1,
        assisted=True if body.assisted is None else body.assisted,
        random_starter=True,intro_seconds=MATCH_INTRO_SECONDS,
    )
    rid=r.state.room_id
    m=_ensure_meta(rid);m['legacy']=False;m['practice']=True
    token=_bind_human(rid,0,body.player_id,account['name'])
    if not _fill_bots_and_start(rid,'medium'):raise HTTPException(409,'practice_start_failed')
    await _broadcast(rid)
    return {'room_id':rid,'seat':0,'reconnect_token':token,'state':_state(rid,0)}

@router.post('/game/{room_id}/join')
async def join_room(room_id:str,body:JoinRoomIn):
    r=ROOMS.get(room_id)
    if not r:raise HTTPException(404,'room_not_found')
    account=_account(body.player_id,body.account_token,table=True)
    m=_ensure_meta(room_id)
    if body.player_id in m.get('player_ids',{}).values():
        # Authenticated retry/rejoin of the same room, including after start.
        seat=next(s for s,pid in m['player_ids'].items() if pid==body.player_id)
        return {'room_id':room_id,'seat':seat,'reconnect_token':m['seat_tokens'][seat],'state':_state(room_id,seat)}
    if m.get('cup'):raise HTTPException(403,'cup_table')
    if r.state.phase!='waiting':raise HTTPException(409,'room_already_started')
    if _kicked_recently(m,body.player_id):raise HTTPException(403,'kicked_recently')
    if _blocked_with_room(m,body.player_id):raise HTTPException(403,'blocked_player_at_table')
    if _same_device_at_table(m,body.player_id):raise HTTPException(403,'same_device_at_table')
    _preflight_balance(account,r.state.entry_fee,r.state.turbo)
    password_hash=m.get('password_hash')
    invited=body.player_id in m.get('invited_player_ids',set())
    if password_hash and not invited:
        given=hashlib.sha256((body.password or '').encode('utf-8')).hexdigest()
        if not secrets.compare_digest(password_hash,given):raise HTTPException(401,'room_password_required')
    if m.get('quick_match') and _human_count(room_id)<1:
        # Boşalmış hızlı odaya listeden giren ilk oyuncu tam 15 sn beklesin.
        m['bot_seats']=set();m['quick_fill_at']=_now()+QUICK_BOT_FILL_SECONDS
        m.pop('quick_fill_error',None);m.pop('quick_fill_retry_count',None)
    seat=body.seat if body.seat is not None and _seat_is_open(room_id,body.seat) else _free_human_seat(room_id)
    if seat is None:raise HTTPException(409,'room_full')
    token=_bind_human(room_id,seat,body.player_id,account['name'])
    STORE.record_activity('room_join',body.player_id,f'{account["name"]} bir masaya katıldı',{'room_id':room_id,'entry_fee':r.state.entry_fee,'turbo':r.state.turbo})
    if m.get('quick_match') and _human_count(room_id)>=4:
        task=QUICK_FILL_TASKS.pop(room_id,None)
        if task:task.cancel()
        ok,code=_charge_entries(room_id)
        if not ok:raise HTTPException(402,code)
        started=r.start_match(int(m.get('owner_seat',0) or 0))
        if not started.ok:
            _release_match_locks(room_id);m['economy_charged']=False
            raise HTTPException(409,started.code)
        _announce_in_game(room_id)
        _touch(room_id)
    await _broadcast(room_id)
    return {'room_id':room_id,'seat':seat,'reconnect_token':token,'state':_state(room_id,seat)}

@router.post('/game/new')
def game_new(
    variant:str=Query('non_fold',pattern='^(non_fold|fold|duz)$'),
    entry_fee:int=5000,assisted:bool=True,turbo:bool=False,rounds:int=1,name:str='OkeyX Masası'
):
    # Legacy local test route; normal product flow uses lobby. Yayında kapalı.
    if settings.is_production and not settings.local_dev_mode:raise HTTPException(404,'not_found')
    r=new_room(variant=variant,entry_fee=entry_fee,assisted=assisted,turbo=turbo,max_rounds=rounds,room_name=name)
    _ensure_meta(r.state.room_id,legacy=True)
    return _state(r.state.room_id,0)

def _fast_json(obj):
    """Sık çağrılan masa uçları: FastAPI'nin yavaş jsonable_encoder'ını atla.

    Masa durumu zaten soket üzerinden json.dumps ile gönderiliyor (düz sözlük);
    beklenmedik bir tür çıkarsa eski yola düşülür. Yük testinde CPU'nun ~%10'u buydu.
    """
    from fastapi.responses import Response
    try:
        return Response(json.dumps(obj,ensure_ascii=False,separators=(',',':')),media_type='application/json')
    except (TypeError,ValueError):
        return obj

@router.get('/game/{room_id}')
async def game_state(room_id:str,seat:int=0,reconnect_token:str|None=None,x_seat_token:str|None=Header(None)):
    # Yeni istemci anahtarı başlıkta yollar (loglara düşmez); eski istemci adreste.
    reconnect_token=x_seat_token or reconnect_token
    if room_id not in ROOMS:raise HTTPException(404,'room_not_found')
    m=_ensure_meta(room_id,legacy=True)
    if not m.get('legacy'):_auth(room_id,seat,reconnect_token)
    return _fast_json(_state(room_id,seat))

@router.post('/game/reconnect')
def reconnect_game(body:ReconnectIn):
    """Restore an authenticated player after socket loss or an app restart."""
    _account(body.player_id,body.account_token)
    candidates=[];finished=[]
    for room_id,room in list(ROOMS.items()):
        meta=_ensure_meta(room_id,legacy=True)
        seat=next((s for s,pid in meta.get('player_ids',{}).items() if pid==body.player_id),None)
        if seat is None:continue
        if body.player_id in (meta.get('departed_ids') or set()):continue
        # Turbo maçta el sonunda kopuk diye çıkarılan oyuncu maç sürerken geri çekilmez.
        if body.player_id in (meta.get('turbo_dropped_ids') or set()) and not room.state.match_finished:continue
        if room.state.match_finished:
            if body.player_id not in meta.setdefault('finish_notified',set()):
                finished.append((meta.get('created_at',0),room_id,meta))
            continue
        candidates.append((meta.get('created_at',0),room_id,seat,meta))
    if not candidates:
        if finished:
            # Oyuncu yokken maç bitti: istemci "oyun bitti, lobiye dönülüyor"
            # der. Bir kez bildirilir; sonraki açılışlarda tekrar gösterilmez.
            _,room_id,meta=max(finished,key=lambda x:x[0])
            notified=meta.setdefault('finish_notified',set())
            if not isinstance(notified,set):notified=set(notified);meta['finish_notified']=notified
            notified.add(body.player_id)
            return {'ok':False,'code':'game_finished','room_id':room_id}
        return {'ok':False,'code':'active_game_not_found'}
    _,room_id,seat,meta=max(candidates,key=lambda x:x[0])
    token=meta['seat_tokens'].get(seat) or _token()
    meta['seat_tokens'][seat]=token
    ROOMS[room_id].restore_human(seat)
    meta.setdefault('afk_takeover',set()).discard(seat);meta['afk_strikes'][seat]=0
    _touch(room_id)
    return {'ok':True,'room_id':room_id,'seat':seat,'reconnect_token':token,'state':_state(room_id,seat)}

async def _execute_action(room_id:str,body:ActionIn):
    """Single authoritative action path used by HTTP and WebSocket clients."""
    r=ROOMS.get(room_id)
    if not r:raise HTTPException(404,'room_not_found')
    _m=ROOM_META.get(room_id)
    if _m is not None:_m['touched']=time.time()
    m=_auth(room_id,body.seat,body.reconnect_token)
    dedupe_key=f"{body.seat}:{body.request_id}" if body.request_id else None
    if dedupe_key and dedupe_key in m['dedupe']:
        return m['dedupe'][dedupe_key]
    _HUMAN_ACTED.add(room_id)
    _rate_limit(m,body.reconnect_token)

    # A valid reconnect token restores a human seat if a disconnect bot had taken it.
    if body.seat in m['player_ids'] and r.state.player(body.seat).bot:
        r.restore_human(body.seat)
    m.setdefault('afk_takeover',set()).discard(body.seat)

    if body.kind=='rematch' and m.get('cup'):
        # Kupa masası tek maçlıktır; sıradaki tur kupa ekranından oynanır.
        response={'ok':False,'code':'cup_table_finished','payload':{},'request_id':body.request_id,'state':_state(room_id,body.seat)}
        if dedupe_key:m['dedupe'][dedupe_key]=response
        return response

    if body.kind=='rematch' and not m.get('quick_match') and not m.get('practice'):
        # Özel masada maç sonu doğrudan yeni maça değil bekleme odasına döner:
        # bağlantısı kopan oyuncu yüzünden maç başlayıp bota kalmasın.
        body.payload=dict(body.payload or {},to_waiting=True)

    quick_rematch=body.kind=='rematch' and bool(m.get('quick_match')) and not m.get('practice')
    if quick_rematch and r.state.phase=='waiting' and body.seat in m.get('player_ids',{}):
        # Başka biri TEKRAR OYNA'ya basıp masayı bekleme odasına aldı; bu oyuncu da
        # kalmak istiyor: bekleyenler listesinden çıkar, koltuğu korunur.
        m.setdefault('rematch_pending',set()).discard(body.seat)
        m.setdefault('connected',{})[body.seat]=True
        _touch(room_id)
        await _broadcast(room_id)
        response={'ok':True,'code':'rematch_joined','payload':{},'request_id':body.request_id,'state':_state(room_id,body.seat)}
        if dedupe_key:m['dedupe'][dedupe_key]=response
        return response
    if quick_rematch:
        # Hızlı masa (kullanıcı kararı): TEKRAR OYNA maçı herkesle hemen başlatmaz.
        # Masa bekleme odasına döner; MENÜ'ye basan ya da seçim yapmayan oyuncu
        # yeni maça dahil edilmez, koltuğu gerçek oyuncu (yoksa bot) ile dolar.
        body.payload=dict(body.payload or {},to_waiting=True)

    if body.kind=='start_match':
        owner=int(m.get('owner_seat',0) or 0)
        if not m.get('quick_match') and body.seat!=owner:
            response={'ok':False,'code':'host_only','payload':{},'request_id':body.request_id,'state':_state(room_id,body.seat)}
            if dedupe_key:m['dedupe'][dedupe_key]=response
            return response
        if not m.get('quick_match'):
            # Özel masada Hazır sistemi yok. Dört koltuk gerçek oyuncu veya
            # hostun bilinçli eklediği botla dolduğunda başlatma tamamen hostta.
            open_seats=[seat for seat in range(4) if seat not in m.get('player_ids',{}) and not (seat in m.setdefault('bot_seats',set()) and r.state.player(seat).bot)]
            if open_seats:
                response={'ok':False,'code':'empty_seats','payload':{'seats':open_seats},'request_id':body.request_id,'state':_state(room_id,body.seat)}
                if dedupe_key:m['dedupe'][dedupe_key]=response
                return response
            not_ready=[seat for seat in m.get('player_ids',{}) if seat!=owner and seat not in m.setdefault('ready_seats',set())]
            # Bağlı ve HAZIRIM demeyen oyuncu varken oyun başlamaz. "Yine de
            # başlat" yalnız bağlantısı kopmuş (basamayacak) oyuncular içindir.
            if bool((body.payload or {}).get('force')):
                not_ready=[seat for seat in not_ready if m.get('connected',{}).get(seat,False)]
            if not_ready:
                response={'ok':False,'code':'players_not_ready','payload':{'seats':not_ready},'request_id':body.request_id,'state':_state(room_id,body.seat)}
                if dedupe_key:m['dedupe'][dedupe_key]=response
                return response
        # Hızlı eşleşmede varsayılan akış 15 sn gerçek oyuncu arar. Ancak
        # masa sahibi boş koltuklara BOT EKLE ile bot koyduysa bu botlar da
        # koltuk doldurur; 1 insan + 3 bot gibi masalar başlatılabilmelidir.
        if m.get('quick_match'):
            humans=_human_count(room_id)
            bots=_bot_count(room_id)
            occupied=_occupied_count(room_id)
            if occupied < 4:
                response={
                    'ok':False,'code':'quick_match_waiting_for_players','payload':{
                        'humans':humans,'bots':bots,'occupied':occupied,'empty':4-occupied,'required':4,
                    },'request_id':body.request_id,'state':_state(room_id,body.seat),
                }
                if dedupe_key:m['dedupe'][dedupe_key]=response
                return response
            if body.seat != int(m.get('owner_seat',0) or 0):
                response={'ok':False,'code':'host_only','payload':{},'request_id':body.request_id,'state':_state(room_id,body.seat)}
                if dedupe_key:m['dedupe'][dedupe_key]=response
                return response
        ok,code=_charge_entries(room_id)
        if not ok:
            response={'ok':False,'code':code,'payload':{},'request_id':body.request_id,'state':_state(room_id,body.seat)}
            return response

    # API katmanında host kimliği doğrulandıktan sonra motorun legacy seat-0
    # kilidini atla. Böylece oda sahibi ilk koltukta olmak zorunda kalmaz.
    # Rövanşta ilk "bekleme odası"na dönen oyuncu odayı sıfırlar; sonra gelenlerin
    # rematch isteği HAZIRIM diyenleri tekrar sıfırlamamalı (arkadaşın hazırı
    # sürekli düşüyordu).
    already_waiting=bool(body.kind=='rematch' and r.state.phase=='waiting' and not r.state.started)
    result=r.start_match(0) if body.kind=='start_match' else r.action(body.seat,body.kind,body.payload)
    if result.ok and body.kind=='start_match':
        task=QUICK_FILL_TASKS.pop(room_id,None)
        if task and task is not asyncio.current_task():
            task.cancel()
        host=m['player_ids'].get(int(m.get('owner_seat',0) or 0))
        if host and not m.get('practice'):
            _announce_in_game(room_id)
    if result.ok and body.kind=='show_indicator':
        # Klasik Okey göstergesi: gösteren oyuncuya küçük bir ödül (giriş bedelinin %10'u).
        pid=m['player_ids'].get(body.seat)
        if pid and not m.get('practice') and STORE.get(pid):
            bonus=max(100,int(r.state.entry_fee or 0)//10)*(2 if r.state.turbo else 1)
            STORE.credit(pid,bonus,'Klasik Okey • gösterge',notify=False)
            result.payload=dict(result.payload or {},bonus=bonus)
    if result.ok and body.kind=='rematch' and not already_waiting:
        # Same room, fresh match: allow a new settlement/stat cycle.
        m['match_seq']=int(m.get('match_seq',0) or 0)+1
        m['settled']=False
        m['recorded_rounds']=set()
        m['economy_charged']=False
        m['friends_announced']=False
        if r.state.phase=='waiting':
            if quick_rematch:
                # Otomatik eklenen botlar kalkar ki yeni gerçek oyuncular oturabilsin.
                m['bot_seats']=set()
            _reset_seats_for_waiting(room_id,body.seat)
            if quick_rematch:
                m['rematch_pending']={int(s2) for s2,pid in m.get('player_ids',{}).items() if pid and int(s2)!=int(body.seat)}
                m['quick_fill_at']=_now()+QUICK_BOT_FILL_SECONDS
                m.pop('quick_fill_retry_count',None);m.pop('quick_fill_error',None)
                _schedule_quick_fill(room_id)
        elif r.state.started and r.state.phase!='waiting':
            _announce_in_game(room_id)
    # Yalnız gerçek oyun hamlesi AFK sayacını sıfırlar; ıstaka sıralamak oyuncuyu
    # "aktif" saymaz (yoksa 30 sn'de bir Seri diz ile masa kilitlenebiliyordu).
    if result.ok and body.kind not in ('sort_series','sort_pairs'):m['afk_strikes'][body.seat]=0
    _record_round_if_finished(room_id)
    _settle_if_finished(room_id)
    _canak_round_start(room_id)
    # Even rejected rule actions can mutate the authoritative penalty/event
    # state, so every processed action advances a monotonic revision.
    _touch(room_id)
    response={'ok':result.ok,'code':result.code,'payload':result.payload or {},'request_id':body.request_id,'state':_state(room_id,body.seat)}
    if dedupe_key:
        m['dedupe'][dedupe_key]=response
        if len(m['dedupe'])>80:
            for k in list(m['dedupe'])[:-60]:m['dedupe'].pop(k,None)
    # Acting client receives the canonical state in the action result. Peers
    # receive the same revision immediately over their sockets.
    # Yayın arka planda: hamlenin cevabı yavaş bir oyuncunun soketini beklemez.
    _spawn_broadcast(room_id)
    return response

def _drop_turbo_disconnected(room_id:str)->bool:
    """Turbo maçta el bitince bağlantısı kopuk (45 sn'den uzun) oyuncu masadan
    çıkarılır (sahip kararı 20.12.2026: "turbo oyunda masadan çıkma olmasın,
    el bitince bağlantısı yoksa çıkarılsın"). Koltuğu bot oynamaya devam eder;
    oyuncu maçın hesaplaşmasında kalır (kural ve ekonomi değişmez), yalnız
    uygulamayı açınca bu masaya geri çekilmez, lobiye düşer. Maç bitince
    sonucu yine bildirilir."""
    r=ROOMS.get(room_id);m=ROOM_META.get(room_id)
    if not r or not m or not r.state.turbo:return False
    dropped=m.setdefault('turbo_dropped_ids',set());changed=False
    for seat,pid in list(m.get('player_ids',{}).items()):
        if not pid or pid in dropped or m.get('connected',{}).get(seat,False):continue
        disc=m.get('disconnect_at',{}).get(seat)
        if not disc or _now()-float(disc)<DISCONNECT_GRACE_SECONDS:continue
        dropped.add(pid)
        p=r.state.player(seat)
        if not p.bot:r.takeover_by_bot(seat,'afk')
        _announce_leave(m,str(p.name or 'Oyuncu'),bot=True)
        changed=True
    return changed

def _reset_seats_for_waiting(room_id:str,actor:int|None=None)->None:
    """Maç sonu bekleme odası: hazırlar sıfırlanır, bağlantısı kopan ya da
    oyundan ayrılan oyuncuların koltuğu boşaltılır, gerekirse masa sahibi devredilir."""
    r=ROOMS[room_id];m=ROOM_META[room_id]
    m['ready_seats']=set();m['left_seats']=set()
    explicit=m.setdefault('bot_seats',set())
    for seat in range(4):
        pid=m['player_ids'].get(seat)
        p=r.state.player(seat)
        # Kısa kopukluk (ekran kapandı, ağ değişti) koltuğu kaybettirmez; 45 sn'den
        # uzun kopuk olan ya da oyundan ayrılan oyuncunun koltuğu boşalır.
        gone_for=_now()-float(m.get('disconnect_at',{}).get(seat) or _now())
        if pid and (seat==actor or m['connected'].get(seat,False) or gone_for<DISCONNECT_GRACE_SECONDS):
            p.bot=False
            continue
        if seat in explicit and not pid:
            continue
        _remember_left(m,seat);m['player_ids'].pop(seat,None);m['seat_tokens'].pop(seat,None)
        p.bot=True;p.user_id=f'bot-seat-{seat}';p.name=['Sen','Deniz','Mert','Eylül'][seat]
    owner=int(m.get('owner_seat',0) or 0)
    if owner not in m['player_ids']:
        remaining=sorted(int(s) for s,pid in m['player_ids'].items() if pid)
        if remaining:m['owner_seat']=remaining[0]

@router.post('/game/{room_id}/action')
async def game_action(room_id:str,body:ActionIn):
    return _fast_json(await _execute_action(room_id,body))


@router.post('/game/{room_id}/manage')
async def manage_room(room_id:str,body:ManageRoomIn):
    r=ROOMS.get(room_id)
    if not r:raise HTTPException(404,'room_not_found')
    m=_auth(room_id,body.seat,body.reconnect_token)
    if m.get('cup'):raise HTTPException(403,'cup_table')
    if int(m.get('owner_seat',0))!=int(body.seat):raise HTTPException(403,'host_only')
    action=(body.action or '').strip().lower()
    if action=='kick':
        if r.state.phase!='waiting':raise HTTPException(409,'kick_waiting_only')
        target=body.target_seat
        if target is None or target not in range(4) or target==body.seat:raise HTTPException(400,'bad_target_seat')
        pid=m.get('player_ids',{}).get(target)
        if not pid:raise HTTPException(404,'player_not_found')
        m.setdefault('kicked',{})[pid]=_now()+KICK_COOLDOWN_SECONDS
        # Çıkarılan oyuncuya açıkça haber ver; aksi halde istemci yalnız
        # "bağlantı koptu" görüyordu.
        for ws in list((SOCKETS.get(room_id) or {}).pop(target,[]) or []):
            try:
                await ws.send_json({'type':'kicked','code':'player_kicked'})
                await ws.close(code=4409)
            except Exception:
                pass
        p=r.state.player(target)
        p.bot=True;p.user_id=f'bot-seat-{target}';p.name=['Sen','Deniz','Mert','Eylül'][target]
        _remember_left(m,target);m['player_ids'].pop(target,None);m['seat_tokens'].pop(target,None);m.setdefault('bot_seats',set()).discard(target);m.setdefault('ready_seats',set()).discard(target);m['connected'][target]=False;m['disconnect_at'][target]=_now()
        _touch(room_id)
        await _broadcast(room_id)
        return {'ok':True,'code':'player_kicked','seat':target}
    if action in {'add_bot','remove_bot'}:
        if r.state.phase!='waiting':raise HTTPException(409,'bot_waiting_only')
        target=body.target_seat
        if target is None or target not in range(4) or target==body.seat:raise HTTPException(400,'bad_target_seat')
        if target in m.get('player_ids',{}):return {'ok':False,'code':'seat_has_player'}
        p=r.state.player(target)
        if action=='remove_bot':
            m.setdefault('bot_seats',set()).discard(target);p.bot=True;p.bot_level='medium';p.user_id=f'bot-seat-{target}';p.name='Boş Koltuk'
        else:
            level=(body.bot_level or 'medium').strip().lower()
            if level not in {'easy','medium','hard'}:level='medium'
            m.setdefault('bot_seats',set()).add(target);p.bot=True;p.bot_level=level;p.user_id=f'bot-seat-{target}';p.name=['Mert','Ayşe','Kemal','Eylül'][target]
        _touch(room_id);await _broadcast(room_id)
        return {'ok':True,'code':action,'state':_state(room_id,body.seat)}
    if action=='spectators':
        # İzleme izni maç sürerken de açılıp kapatılabilir (masa sahibi).
        if body.spectate_policy in ('open','friends','closed'):
            if body.spectate_policy=='friends':
                m.pop('allow_spectators',None);m['spectate_friends_only']=True
            else:
                m.pop('spectate_friends_only',None);m['allow_spectators']=body.spectate_policy=='open'
        elif body.allow_spectators is not None:
            m.pop('spectate_friends_only',None)
            m['allow_spectators']=bool(body.allow_spectators)
        # Yeni politikada izleme hakkı kalmayanları çıkar.
        for pid in list(m.setdefault('spectators',{})):
            if not _can_spectate(m,pid):_kick_spectator(room_id,pid,'spectating_closed')
        if body.spectator_chat is not None:
            m['spectator_chat']=body.spectator_chat if body.spectator_chat in ('off','spectators','all') else 'all'
        _touch(room_id);await _broadcast(room_id)
        return {'ok':True,'code':'spectators_updated','state':_state(room_id,body.seat)}
    if action=='settings':
        if r.state.phase!='waiting':raise HTTPException(409,'settings_waiting_only')
        _settings_before=_settings_fingerprint(r,m)
        if body.room_name is not None:
            name=' '.join(body.room_name.strip().split())[:28]
            if name:r.state.room_name=name
        if body.turn_seconds is not None:r.state.turn_seconds=max(15,min(90,int(body.turn_seconds)))
        if body.turbo is not None:r.state.turbo=bool(body.turbo)
        if body.variant is not None:
            wanted=body.variant if body.variant in ('fold','non_fold','duz') else 'non_fold'
            # Düz Okey 14 taşla dağıtılır; dağıtılmış masada 101<->Düz geçişi yapılamaz.
            if (wanted=='duz')!=(r.state.variant=='duz'):raise HTTPException(409,'variant_change_needs_new_room')
            r.state.variant=wanted
        if body.team_mode is not None:r.state.team_mode='paired' if body.team_mode=='paired' else 'solo'
        if body.assisted is not None:r.state.assisted=bool(body.assisted)
        if body.rounds is not None:r.state.max_rounds=max(1,min(3,int(body.rounds)))
        if body.entry_fee is not None:
            requested=int(body.entry_fee)
            if requested not in ALLOWED_ENTRY_FEES:
                return {'ok':False,'code':'bad_entry_fee'}
            liability=requested*(10 if r.state.turbo else 1)
            for pid in m.get('player_ids',{}).values():
                if not pid:continue
                acc=STORE.get(pid)
                if acc and int(acc.get('chips',0) or 0)<liability:
                    return {'ok':False,'code':'room_player_insufficient_balance','required':liability}
            r.state.entry_fee=requested;r.state.pot=requested*4
        if body.chat_enabled is not None:m['chat_enabled']=bool(body.chat_enabled)
        if body.gifts_enabled is not None:m['gifts_enabled']=bool(body.gifts_enabled)
        if body.auto_rematch is not None:m['auto_rematch']=bool(body.auto_rematch)
        if body.allow_spectators is not None:
            m['allow_spectators']=bool(body.allow_spectators)
            if not m['allow_spectators']:
                for pid in list(m.setdefault('spectators',{})):_kick_spectator(room_id,pid,'spectating_closed')
        if body.spectator_chat is not None:
            m['spectator_chat']=body.spectator_chat if body.spectator_chat in ('off','spectators','all') else 'spectators'
        if body.password is not None:
            pw=body.password.strip()
            if not pw:m['password_hash']=None
            else:
                if len(pw)<3 or len(pw)>24:return {'ok':False,'code':'bad_room_password'}
                m['password_hash']=hashlib.sha256(pw.encode('utf-8')).hexdigest()
        r.recalculate_turbo()
        # Gerçekten bir ayar değiştiyse herkese (kurucu dahil) tek bir
        # "Masa ayarları değişti" bildirimi: sayaç artar, istemci bir kez gösterir.
        if _settings_fingerprint(r,m)!=_settings_before:
            m['settings_rev']=int(m.get('settings_rev',0) or 0)+1
        _try_auto_start(room_id)
        _touch(room_id)
        await _broadcast(room_id)
        return {'ok':True,'code':'settings_updated','state':_state(room_id,body.seat)}
    raise HTTPException(400,'bad_manage_action')

class ReadyIn(BaseModel):
    seat:int
    reconnect_token:str
    ready:bool=True

@router.post('/game/{room_id}/ready')
async def set_ready(room_id:str,body:ReadyIn):
    """Bekleme odasında HAZIRIM / HAZIR DEĞİLİM."""
    r=ROOMS.get(room_id)
    if not r:raise HTTPException(404,'room_not_found')
    m=_auth(room_id,body.seat,body.reconnect_token)
    if r.state.phase!='waiting' or r.state.started:return {'ok':False,'code':'waiting_only'}
    rs=m.setdefault('ready_seats',set())
    if body.ready:rs.add(int(body.seat))
    else:rs.discard(int(body.seat))
    started=bool(body.ready) and _try_auto_start(room_id)
    _touch(room_id);await _broadcast(room_id)
    return {'ok':True,'ready':bool(body.ready),'auto_started':started,'state':_state(room_id,body.seat)}

def _try_auto_start(room_id:str)->bool:
    """Özel masada kurucu "Otomatik başlat"ı açtıysa: dört koltuk dolu ve
    kurucu dışındaki herkes HAZIR olunca maç kendiliğinden başlar (kurucunun
    BAŞLAT'a basması beklenmez). Bakiyesi yetmeyen varsa başlamaz."""
    r=ROOMS.get(room_id);m=ROOM_META.get(room_id)
    if not r or not m or not m.get('auto_rematch') or m.get('quick_match') or m.get('practice'):return False
    if r.state.phase!='waiting' or r.state.started:return False
    if any(seat not in m.get('player_ids',{}) and not (seat in m.setdefault('bot_seats',set()) and r.state.player(seat).bot) for seat in range(4)):return False
    owner=int(m.get('owner_seat',0) or 0)
    if any(seat!=owner and seat not in m.setdefault('ready_seats',set()) for seat in m.get('player_ids',{})):return False
    ok,_code=_charge_entries(room_id)
    if not ok:return False
    result=r.start_match(0)
    if not result.ok:
        _release_match_locks(room_id);m['economy_charged']=False
        return False
    if not m.get('practice'):_announce_in_game(room_id)
    _canak_round_start(room_id)
    return True

@router.post('/game/{room_id}/sit')
async def change_seat(room_id:str,body:SitIn):
    """Bekleme odasında oyuncu istediği boş koltuğa geçer (eşli oyunda eşini seçer)."""
    r=ROOMS.get(room_id)
    if not r:raise HTTPException(404,'room_not_found')
    m=_auth(room_id,body.seat,body.reconnect_token)
    if m.get('cup'):raise HTTPException(403,'cup_table')
    if r.state.phase!='waiting' or r.state.started:raise HTTPException(409,'seat_change_waiting_only')
    src,dst=int(body.seat),int(body.to_seat)
    if src==dst:return {'ok':True,'room_id':room_id,'seat':src,'reconnect_token':body.reconnect_token,'state':_state(room_id,src)}
    if not _seat_is_open(room_id,dst):return {'ok':False,'code':'seat_not_free'}
    pid=m['player_ids'].get(src)
    if not pid:raise HTTPException(404,'player_not_found')
    name=r.state.player(src).name
    token=m['seat_tokens'].pop(src)
    m['player_ids'].pop(src,None)
    m['seat_tokens'][dst]=token;m['player_ids'][dst]=pid
    m['connected'][dst]=m['connected'].pop(src,False);m['disconnect_at'].pop(src,None)
    # Açık bağlantı da yeni koltuğa taşınır (sahip bildirimi 21.12.2026: koltuk
    # değiştirince telefon eski koltuğun -bot- görünümünü alıyor, bakiye 85 bin
    # görünüp "altının yok" deniyordu).
    socks=SOCKETS.setdefault(room_id,{})
    moved=socks.pop(src,[])
    if moved:socks.setdefault(dst,[]).extend(w for w in moved if w not in socks.get(dst,[]))
    m['afk_strikes'][dst]=0;m['afk_strikes'][src]=0
    r.set_player_identity(dst,pid,name,bot=False)
    r.set_player_identity(src,f'bot-seat-{src}','Boş Koltuk',bot=True)
    if int(m.get('owner_seat',0) or 0)==src:m['owner_seat']=dst
    rs=m.setdefault('ready_seats',set());was=src in rs;rs.discard(src)
    if was:rs.add(dst)
    _touch(room_id)
    await _broadcast(room_id)
    return {'ok':True,'room_id':room_id,'seat':dst,'reconnect_token':token,'state':_state(room_id,dst)}

RELEASED_TOKENS:dict[str,None]={}

def _remember_left(m:dict,seat:int)->None:
    """Boşalan koltuğun eski anahtarı: aynı telefon yeniden "ayrıl" derse hata değil, çıkmış sayılır."""
    token=m.get('seat_tokens',{}).get(seat)
    if not token:return
    RELEASED_TOKENS[token]=None
    while len(RELEASED_TOKENS)>5000:RELEASED_TOKENS.pop(next(iter(RELEASED_TOKENS)))

def _free_seat_to_placeholder(room_id:str,seat:int)->None:
    """Gerçek oyuncunun koltuğunu bırakır: yeri boş placeholder olur (hızlı
    eşleşme yeni oyuncu ya da bot oturtabilir). Masa sahipliği devredilir."""
    r=ROOMS[room_id];m=ROOM_META[room_id]
    p=r.state.player(seat)
    # Koltuğu ücretsiz bırakan oyuncunun maç kilidi de açılır (denetim 14.12):
    # eskiden altını maç bitene ya da 3 saate kadar kilitli kalıyordu.
    leaving_pid=m.get('player_ids',{}).get(seat)
    if leaving_pid:_release_match_locks(room_id,leaving_pid)
    p.bot=True;p.user_id=f'bot-seat-{seat}';p.name=['Sen','Deniz','Mert','Eylül'][seat]
    _remember_left(m,seat);m['player_ids'].pop(seat,None);m['seat_tokens'].pop(seat,None)
    m.setdefault('bot_seats',set()).discard(seat);m.setdefault('ready_seats',set()).discard(seat)
    m.setdefault('rematch_pending',set()).discard(seat)
    m.setdefault('connected',{})[seat]=False;m.setdefault('disconnect_at',{})[seat]=_now()
    if int(m.get('owner_seat',0))==int(seat):
        remaining=sorted(int(s) for s,pid in m.get('player_ids',{}).items() if pid)
        if remaining:m['owner_seat']=remaining[0]

def _evict_seat(room_id:str,seat:int,code:str)->None:
    """Koltuğu boşalan telefonun bağlantısını keser. Açık kalırsa o koltuğa
    oturan botun (ya da yeni oyuncunun) elini görmeye devam ediyordu: "ekranda
    ıstakam var ama yerime bot Kemal oynuyor" (sahip bildirimi 29.12.2026)."""
    async def bye(ws):
        try:
            await asyncio.wait_for(ws.send_json({'type':'kicked','code':code}),timeout=SEND_TIMEOUT)
            await ws.close(code=4409)
        except Exception:pass
    for ws in list((SOCKETS.get(room_id) or {}).pop(seat,[]) or []):
        task=asyncio.create_task(bye(ws));_BG_TASKS.add(task);task.add_done_callback(_BG_TASKS.discard)

@router.post('/game/{room_id}/leave')
async def leave_room(room_id:str,body:LeaveIn):
    # Ayrılmak hapsedemez: oda kapanmışsa ya da koltuk çoktan boşaltılmışsa
    # (TEKRAR OYNA süresi doldu, önceki Ayrıl cevabı yolda kayboldu) oyuncu
    # zaten çıkmıştır. Hiçbir koltuğa dokunulmaz. Hata dönmek telefonu bekleme
    # odasında kilitliyordu (sahip bildirimi 30.12.2026).
    r=ROOMS.get(room_id)
    if not r:
        if body.reconnect_token in RELEASED_TOKENS:return {'ok':True,'code':'already_left'}
        raise HTTPException(404,'room_not_found')
    try:
        m=_auth(room_id,body.seat,body.reconnect_token)
    except HTTPException as exc:
        left=body.reconnect_token in RELEASED_TOKENS
        vacant=body.seat not in (ROOM_META.get(room_id) or {}).get('player_ids',{})
        # Koltuk başkasındaysa ya da hesap yeni cihaza geçtiyse 401 sürer.
        if exc.status_code!=401 or not body.reconnect_token or not (left or vacant):raise
        return {'ok':True,'code':'already_left'}

    # Waiting room / finished match / pre-deal intro: free exit. Countdown
    # is still pre-game, so Turbo lock has not started from the player's POV.
    intro_active=bool(getattr(r,'intro_until_ms',0) and int(time.time()*1000)<int(r.intro_until_ms))
    leaver_name=str(r.state.player(body.seat).name or 'Oyuncu')
    if m.get('cup') and m.get('player_ids',{}).get(body.seat):
        from app.services.cup import Cup
        Cup(STORE).leave(m['player_ids'][body.seat],room_id,playing=not (r.state.phase=='waiting' or intro_active or bool(r.state.match_finished)))
    # Maç bittikten sonra (sonuç ekranı / bekleme odası) çıkış da ücretsizdir
    # ve koltuk HEMEN boşalır: oyuncu bir daha bu masaya geri çekilmez,
    # diğerleri de çıktığını görür. Eller arası (maç sürüyor) cezalıdır.
    match_over=r.state.phase=='finished' and bool(r.state.match_finished)
    others=_human_count(room_id)- (1 if m.get('player_ids',{}).get(body.seat) else 0)
    # Masada başka gerçek oyuncu kalmadıysa çıkış ücretsizdir. Turbo kilidi ve
    # masa bedeli, boşalmış odaya oyuncuyu hapsedemez. Bilinçli ayrılan kişi
    # yeniden bağlanınca aynı odaya geri çekilmez.
    if others<=0 and not (r.state.phase=='waiting' or intro_active or match_over):
        pid=m.get('player_ids',{}).get(body.seat)
        if pid:m.setdefault('departed_ids',set()).add(pid)
        _free_seat_to_placeholder(room_id,body.seat)
        _announce_leave(m,leaver_name)
        _touch(room_id)
        await _broadcast(room_id)
        return {'ok':True,'code':'left_empty'}
    if r.state.phase=='waiting' or intro_active or match_over:
        _free_seat_to_placeholder(room_id,body.seat)
        _announce_leave(m,leaver_name)
        _touch(room_id)
        await _broadcast(room_id)
        return {'ok':True,'code':'left_intro' if intro_active else 'left_free'}

    # Turbo match cannot be intentionally abandoned from the table.
    # Closing/disconnecting is handled by reconnect grace -> bot takeover while
    # the original player stays financially tied to the match.
    if r.state.turbo:
        return {'ok':False,'code':'turbo_leave_locked'}

    # Standard 101: leaving mid-match forfeits exactly the table stake and a bot
    # takes over the seat. The leaver is removed from final settlement so they
    # are never charged twice.
    pid=m['player_ids'].get(body.seat)
    stake=max(0,int(r.state.entry_fee))
    if pid and STORE.get(pid):
        ok=STORE.debit(pid,stake,f'{r.state.room_name} • maçtan ayrılma cezası',notify=False,ignore_lock=True)
        if not ok:
            return {'ok':False,'code':'leave_forfeit_insufficient_balance'}
        _release_match_locks(room_id,pid)
    if pid:m.setdefault('departed_ids',set()).add(pid)
    r.takeover_by_bot(body.seat,'medium')
    m.setdefault('left_seats',set()).add(int(body.seat))
    _remember_left(m,body.seat);m['player_ids'].pop(body.seat,None);m['seat_tokens'].pop(body.seat,None);m.setdefault('bot_seats',set()).discard(body.seat)
    m['connected'][body.seat]=False;m['disconnect_at'][body.seat]=_now()
    _announce_leave(m,leaver_name,bot=True)
    if pid:
        try:
            STORE.set_last_match(pid,{'id':f'leave:{room_id}:{_now()}','room':r.state.room_name,'turbo':False,'variant':r.state.variant,
                                      'rank':0,'delta':-stake,'away':True,'kind':'left','at':_now()})
        except Exception:
            pass
    _touch(room_id)
    await _broadcast(room_id)
    return {'ok':True,'code':'left_forfeit','forfeit':stake}

def _announce_leave(m:dict,name:str,bot:bool=False)->None:
    """Masadakilere sohbet akışında görünür bir sistem satırı."""
    event={'id':uuid.uuid4().hex[:10],'seat':-1,'player_id':'','name':'Masa','kind':'text','system':True,
           'value':f'{name} masadan ayrıldı'+(' • yerine bot oynuyor' if bot else ''),'created_at':int(_now())}
    m.setdefault('chat',[]).append(event);m['chat']=m['chat'][-30:]
    m.setdefault('chat_archive',[]).append(event);m['chat_archive']=m['chat_archive'][-1000:]

# Çıkartma paketleri (istemcide kStickerPacks ile aynı).
STICKER_PACKS={
    'emoji_okx':(':okx_kahkaha:',':okx_sasir:',':okx_goz:',':okx_kutlama:',':okx_havali:'),
    'emoji_kemal':(':okx_k_sevinc:',':okx_k_goz:',':okx_k_sinir:',':okx_k_aglama:',':okx_k_sevgi:'),
    'emoji_ikram':(':okx_alkis:',':okx_kalp:',':okx_cay:',':okx_parti:',':okx_tac:'),
    'emoji_leylacan':(':okx_l_kahkaha:',':okx_l_sasir:',':okx_l_sinir:',':okx_l_aglama:',':okx_l_super:',':okx_c_kahkaha:',':okx_c_sasir:',':okx_c_sinir:',':okx_c_uzgun:',':okx_c_hey:'),
}

@router.post('/game/{room_id}/chat')
async def table_chat(room_id:str,body:ChatIn):
    r=ROOMS.get(room_id)
    if not r:raise HTTPException(404,'room_not_found')
    m=_auth(room_id,body.seat,body.reconnect_token)
    gift_request_key=f'{body.seat}:{body.request_id}' if body.kind=='gift' and body.request_id else None
    if gift_request_key and gift_request_key in m.setdefault('gift_dedupe',{}):
        return m['gift_dedupe'][gift_request_key]
    sender_id=m.get('player_ids',{}).get(body.seat)
    if sender_id:
        from app.services.phase4_service import Phase4Service
        san=Phase4Service(STORE).active_sanctions(sender_id)
        if san.get('muted') or san.get('chat_locked'):raise HTTPException(403,'account_muted')
        if body.kind=='gift' and san.get('gift_locked'):raise HTTPException(403,'gifts_locked')
    if body.kind not in ('quick','emoji','text','voice','gift'):raise HTTPException(400,'bad_chat_kind')
    if body.kind=='gift' and not bool(m.get('gifts_enabled',True)):raise HTTPException(403,'gifts_disabled')
    if body.kind!='gift' and not bool(m.get('chat_enabled',True)):raise HTTPException(403,'chat_disabled')
    value=body.value.strip()
    if body.kind=='emoji':
        allowed={'😂','😎','🔥','👏','🤝','😱','🍀','⭐','❤️','🥳','😅','🤩','😈','🤔','🙈','💯','👑','🎯','🫶','🤣','🎉','🕺','💃','✨','🏆','☕','🫖','🧿','😄','🪑','🤡','😏','🙃','👀','🫠','🧂','🐔','🩴','💜','💙','🩵','⚡','🌌','🎵'}
        if value not in allowed:
            # Mağaza çıkartma paketleri (":okx_…:" kodları): yalnız paketi takılı oyuncu gönderir.
            pack=str(((STORE.get(sender_id) or {}).get('equipped') or {}).get('emoji_pack') or '') if sender_id else ''
            if value not in STICKER_PACKS.get(pack,()):raise HTTPException(400,'emoji_not_allowed')
        _chat_rate_limit(m,body.reconnect_token,body.kind)
    elif body.kind=='quick':
        allowed={
            'İyi oyun!','Bol şans!','Güzel el.','Hadi bakalım 😄','Tebrikler!','Biraz hızlı 😅',
            'Okey sende mi?','Çift gidiyorum 😄','Eline sağlık.','Şans bugün benden yana 🍀',
            'Son taş!','Vay be!','Devam devam 🔥','Kusura bakma 😅',
            # 1.0.5 masa içi hazır mesaj düğmesi
            'Hadi 🙂','Güzel hamle 👏','Şanslıydın 🍀','İyi oyun 🤝'
        }
        if value not in allowed:raise HTTPException(400,'quick_message_not_allowed')
        _chat_rate_limit(m,body.reconnect_token,body.kind)
    elif body.kind=='text':
        if len(value)>120:raise HTTPException(400,'message_too_long')
        value=_moderate_chat_text(value)
        _chat_rate_limit(m,body.reconnect_token,body.kind)
    elif body.kind=='voice':
        if value not in VOICE_LINES:raise HTTPException(400,'voice_line_not_allowed')
        _chat_rate_limit(m,body.reconnect_token,body.kind)
    else:
        table_gift=body.to_seat == -1
        if body.to_seat is None or (not table_gift and body.to_seat not in range(4)) or body.to_seat==body.seat:raise HTTPException(400,'target_required')
        if value not in GIFT_CATALOG:raise HTTPException(400,'gift_not_found')
        # Aynı hediye aynı oyuncudan 10 sn içinde tekrar atılamaz (istemcide
        # geri sayım halkası gösterilir; sunucu da zorlar).
        gift_cd=m.setdefault('gift_cooldowns',{});cd_key=f"{body.seat}:{value}"
        if _now()-float(gift_cd.get(cd_key,0.0))<float(GIFT_CATALOG[value].get('cooldown_s',GIFT_COOLDOWN_S)):
            raise HTTPException(429,'gift_cooldown')
        # Kişi başı genel bekleme (hangi hediye olursa olsun): bir hediye atınca
        # başka hediyeye basarak 20 tane art arda atılamaz (sunucu ve masa akıcılığı için).
        if _now()<float(gift_cd.get(f"{body.seat}:*",0.0)):
            raise HTTPException(429,'gift_cooldown')
        _chat_rate_limit(m,body.reconnect_token,body.kind)
        gift_id=value
        from_id=m['player_ids'].get(body.seat);to_id=None if table_gift else m['player_ids'].get(body.to_seat)
        if to_id:
            # Hediye kalkanı: alıcı hediyeleri kapattıysa ya da yalnız arkadaşlara açtıysa.
            recv=STORE.get(to_id) or {}
            shield=str((recv.get('notification_prefs') or {}).get('gift_shield') or 'all')
            if shield=='off' or (shield=='friends' and from_id not in (recv.get('friends') or [])):
                raise HTTPException(403,'gifts_off')
            # Spam sınırı: aynı kişiye en az 1,2 sn arayla ve dakikada en fazla 8 hediye.
            spam=m.setdefault('gift_pair_log',{});key=f"{body.seat}>{body.to_seat}"
            recent=[t for t in spam.get(key,[]) if _now()-t<60]
            if (recent and _now()-recent[-1]<1.2) or len(recent)>=8:raise HTTPException(429,'gift_too_fast')
            spam[key]=recent+[_now()]
        gift=GIFT_CATALOG[value]
        # A table gift is paid once and animates around all seats; it is not persisted
        # as three separate profile gifts. Direct gifts keep normal recipient history.
        if table_gift:
            cost=max(0,int(gift.get('cost',0) or 0))
            if from_id and cost and not STORE.debit(from_id,cost,f"Masaya hediye • {gift['name']}",notify=False):
                return {'ok':False,'code':'insufficient_coins','required':cost}
            value=str(gift['name'])
        elif from_id and to_id:
            g=STORE.send_gift(from_id,to_id,value,body.request_id,notify=False)
            if not g.get('ok'):return g
            value=str(g.get('gift',{}).get('name') or gift['name'])
        else:
            cost=max(0,int(gift.get('cost',0) or 0))
            if from_id and cost:
                if not STORE.debit(from_id,cost,f"Masa hediyesi • {gift['name']}",notify=False):
                    return {'ok':False,'code':'insufficient_coins','required':cost}
            value=str(gift['name'])
    event=_append_chat(room_id,body.seat,body.kind,value,body.to_seat)
    if body.kind=='gift':
        m.setdefault('gift_cooldowns',{})[f"{body.seat}:{gift_id}"]=_now()
        m['gift_cooldowns'][f"{body.seat}:*"]=_now()+gift_global_wait(gift_id,body.to_seat==-1)
        event['gift_id']=gift_id
        event['style']=str(GIFT_CATALOG[gift_id].get('style','float'))
    _touch(room_id)
    result={'ok':True,'event':event}
    if gift_request_key:
        cache=m['gift_dedupe'];cache[gift_request_key]=result
        if len(cache)>80:
            for key in list(cache)[:-60]:cache.pop(key,None)
    # Hediye/sohbet gönderen beklemesin: yayın arka planda.
    _spawn_broadcast(room_id)
    return result

@router.websocket('/game/{room_id}/spectate/ws')
async def spectator_socket(ws:WebSocket,room_id:str,player_id:str='',token:str=''):
    token=ws.headers.get('x-account-token') or token
    """İzleyici canlı akışı: yalnız seyirci görünümü (gizli el asla gönderilmez).
    İzleyici hamle yapamaz; bu soket yalnız durum yayını ve ping alır."""
    r=ROOMS.get(room_id)
    if not r or not player_id or not STORE.verify(player_id,token):
        await ws.close(code=4401);return
    m=_ensure_meta(room_id,legacy=True)
    if player_id not in m.setdefault('spectators',{}):
        await ws.close(code=4403);return
    await ws.accept()
    SPECTATOR_SOCKETS.setdefault(room_id,{}).setdefault(player_id,[]).append(ws)
    try:
        await ws.send_json({'type':'spectator_state','state':_spectator_state(room_id,player_id)})
        while True:
            msg=await ws.receive_text()
            if msg=='ping':
                row=(m.get('spectators') or {}).get(player_id)
                if not row:
                    await ws.send_json({'type':'kicked','code':'spectator_not_joined'});break
                row['last_seen']=_now()
                await ws.send_text('pong')
    except (WebSocketDisconnect,RuntimeError):
        pass
    finally:
        rows=(SPECTATOR_SOCKETS.get(room_id) or {}).get(player_id)
        if rows and ws in rows:rows.remove(ws)

@router.get('/game/{room_id}/chat/history')
def table_chat_history(room_id:str,seat:int,reconnect_token:str|None=None,before:str='',limit:int=30,channel:str='table',x_seat_token:str|None=Header(None)):
    reconnect_token=x_seat_token or reconnect_token
    """Masa sohbetinin sayfalı geçmişi. Ekrandaki görünüm son mesajlarla
    sınırlıdır; eski mesajlar buradan sayfa sayfa yüklenir (kayıt silinmez)."""
    if not ROOMS.get(room_id):raise HTTPException(404,'room_not_found')
    m=_auth(room_id,seat,reconnect_token)
    rows=m.setdefault('spectator_messages',[]) if channel=='spectators' else m.setdefault('chat_archive',list(m.get('chat',[])))
    viewer_pid=m.get('player_ids',{}).get(seat)
    acc=STORE.get(viewer_pid) if viewer_pid else None
    hidden=set((acc or {}).get('muted',[]))|set((acc or {}).get('blocked',[]))
    limit=max(1,min(50,int(limit)))
    end=len(rows)
    if before:
        idx=next((i for i,x in enumerate(rows) if x.get('id')==before),None)
        if idx is not None:end=idx
    out=[];i=end-1
    while i>=0 and len(out)<limit:
        x=rows[i]
        if x.get('kind')!='gift' and x.get('player_id') not in hidden and not x.get('deleted'):out.append(x)
        i-=1
    out.reverse()
    return {'messages':out,'has_more':i>=0}

@router.websocket('/game/{room_id}/ws')
async def game_ws(ws:WebSocket,room_id:str,seat:int=0,reconnect_token:str|None=None):
    reconnect_token=ws.headers.get('x-seat-token') or reconnect_token
    r=ROOMS.get(room_id)
    if not r:
        await ws.close(code=4404);return
    m=_ensure_meta(room_id,legacy=True)
    if not m.get('legacy'):
        expected=m['seat_tokens'].get(seat)
        if not expected or not reconnect_token or not secrets.compare_digest(expected,reconnect_token):
            await ws.close(code=4401);return
    await ws.accept()
    # Bağlantının yenilenmesi "oyuncu döndü" sayılmaz (mobil veride sık olur):
    # yalnız KOPMA yüzünden devralınan koltuk geri verilir; süre dolumu sayacı
    # yalnız oyuncunun gerçek hamlesinde sıfırlanır (_execute_action).
    if seat in m['player_ids'] and r.state.player(seat).bot and seat not in m.setdefault('afk_takeover',set()):
        r.restore_human(seat);m['afk_strikes'][seat]=0
    m['connected'][seat]=True;m['disconnect_at'].pop(seat,None)
    SOCKETS.setdefault(room_id,{}).setdefault(seat,[]).append(ws)
    _touch(room_id)
    await _broadcast(room_id)
    last_ping_at=0.0
    last_sync_at=0.0
    try:
        while True:
            msg=await ws.receive_text()
            # Koltuk değişmişse bu bağlantı artık yeni koltuğa aittir.
            seat=_ws_seat(room_id,ws,seat)
            if _socket_message_too_large(msg):
                await ws.close(code=1009)
                return
            if msg=='ping':
                now=_now()
                if now-last_ping_at>=0.5:
                    last_ping_at=now
                    m['connected'][seat]=True
                    await ws.send_text('pong')
                continue
            # V8 supports low-latency authoritative actions over the existing
            # authenticated game socket. HTTP remains a fallback for old clients.
            try:
                packet=json.loads(msg)
            except Exception:
                await ws.send_json({'type':'error','code':'bad_socket_payload'})
                continue
            if not isinstance(packet,dict):
                await ws.send_json({'type':'error','code':'bad_socket_payload'})
                continue
            kind=str(packet.get('type') or '')
            if kind=='action':
                try:
                    body=ActionIn(
                        seat=seat,
                        kind=str(packet.get('kind') or ''),
                        payload=packet.get('payload') if isinstance(packet.get('payload'),dict) else {},
                        reconnect_token=reconnect_token,
                        request_id=str(packet.get('request_id') or '') or None,
                    )
                    result=await _execute_action(room_id,body)
                    await ws.send_json({'type':'action_result',**result})
                except HTTPException as exc:
                    await ws.send_json({'type':'action_result','ok':False,'code':str(exc.detail),'request_id':packet.get('request_id'),'payload':{},'state':_state(room_id,seat)})
                except Exception as exc:
                    await ws.send_json({'type':'action_result','ok':False,'code':'socket_action_failed','request_id':packet.get('request_id'),'payload':{'error':type(exc).__name__},'state':_state(room_id,seat)})
            elif kind=='sync':
                now=_now()
                if now-last_sync_at<0.1:
                    await ws.send_json({'type':'error','code':'sync_rate_limited'})
                    continue
                last_sync_at=now
                await ws.send_json({'type':'state','state':_state(room_id,seat)})
            else:
                await ws.send_json({'type':'error','code':'unknown_socket_message'})
    except WebSocketDisconnect:
        pass
    finally:
        seat=_ws_seat(room_id,ws,seat)
        lst=SOCKETS.get(room_id,{}).get(seat,[])
        if ws in lst:lst.remove(ws)
        if not lst:
            m['connected'][seat]=False;m['disconnect_at'][seat]=_now()
            _touch(room_id)
        await _broadcast(room_id)

BOT_SOCIAL:dict[str,BotSocial]={}
_BOT_SOCIAL_AT:dict[str,float]={}

def _bot_social_tick(rid:str,room,m:dict,now:float)->bool:
    """Botların sohbeti: masada bağlı bir insan varken, saniyede en çok bir kez."""
    if not settings.bot_social_enabled or now-_BOT_SOCIAL_AT.get(rid,0.0)<1.0:return False
    _BOT_SOCIAL_AT[rid]=now
    st=room.state;pids=m.get('player_ids',{})
    if not st.started or room.intro_until_ms:return False
    # Gerçek kişinin adını taşıyan koltuk (yerine bot oynasa da) konuşturulmaz.
    bots=[s for s in range(4) if st.player(s).bot and not pids.get(s) and s not in (m.get('left_seats') or set())]
    humans=[s for s,pid in pids.items() if pid and not st.player(s).bot and m.get('connected',{}).get(s,False)]
    if not bots or not humans:return False
    def open_to_gifts(s:int)->bool:
        return str(((STORE.get(pids[s]) or {}).get('notification_prefs') or {}).get('gift_shield') or 'all')=='all'
    social=BOT_SOCIAL.setdefault(rid,BotSocial())
    playing=st.phase in ('draw','discard')
    out=social.tick(now=now,match=f"{rid}:{m.get('match_seq',0)}",bots=bots,humans=humans,events=list(st.event_history),
        talk=[x for x in [*m.get('chat',[]),*m.get('reactions',[])] if x.get('player_id')],playing=playing,turn_seat=st.current_seat,
        turn_since=(float(st.turn_deadline_ms)/1000-float(st.turn_seconds)) if st.turn_deadline_ms else 0.0,
        chat_on=bool(m.get('chat_enabled',True)),gifts_on=bool(m.get('gifts_enabled',True)),
        finish=(f'{st.round_index}',int(st.winner_seat)) if st.phase=='finished' and st.winner_seat is not None else None,listeners=tuple(str(pids[h]) for h in humans),
        opening=st.round_index==1 and int(st.turn_no or 0)<=3)
    done=False
    for item in out:
        if item['kind']=='gift':
            if not open_to_gifts(item['to_seat']):continue
            # Yalnız görsel hediye olayı: hesap, altın ve hediye rozeti değişmez.
            gift=GIFT_CATALOG[item['value']]
            event=_append_chat(rid,item['seat'],'gift',str(gift['name']),item['to_seat'])
            event['gift_id']=item['value'];event['style']=str(gift.get('style','float'))
        else:_append_chat(rid,item['seat'],item['kind'],item['value'])
        done=True
    return done

async def room_watchdog():
    """AFK + reconnect monitor. Never let one broken room kill all auto-turns."""
    while True:
        await _catch_up_after_deploy()
        now=_now()
        for rid,room in list(ROOMS.items()):
            try:
                m=_ensure_meta(rid,legacy=True);changed=False
                if (room.state.phase=='waiting' and m.get('quick_match') and not room.state.started
                        and now-float(m.get('quick_fill_at',float(m.get('created_at',now))+QUICK_BOT_FILL_SECONDS))>=0):
                    # Zamanlayıcıdan önce buraya gelinirse de seçim yapmayan oyuncu alınmaz.
                    if m.get('rematch_pending'):_drop_undecided(rid);changed=True
                    try:changed=_fill_bots_and_start(rid) or changed
                    except HTTPException:pass
                if room.state.started and room.intro_until_ms:
                    changed=room.advance_intro_if_ready() or changed
                # Sahip kararı 14.12: çok elli maçta el bitince kimse "Sonraki el"e
                # basmazsa masa beklemesin; 30 sn sonra yeni el kendiliğinden başlar.
                # Çıkan/kopan oyuncunun yerine (45 sn tanınan süreden sonra) bot
                # oynar; maç sonunda hesaplaşmaya o da sonucuna göre katılır.
                if room.state.started and room.state.phase=='finished' and not room.state.match_finished:
                    fin=m.get('hand_finished_at')
                    if room.state.turbo and _drop_turbo_disconnected(rid):changed=True
                    if not fin:
                        m['hand_finished_at']=now
                    elif now-float(fin)>=NEXT_HAND_AUTO_SECONDS:
                        m.pop('hand_finished_at',None)
                        if room.new_hand().ok:
                            room.state.log.append('AUTO_NEXT_HAND')
                            changed=True
                elif m.get('hand_finished_at'):
                    m.pop('hand_finished_at',None)
                if room.state.started and not room.intro_until_ms and room.state.phase in ('draw','discard'):
                    seat=room.state.current_seat;p=room.state.player(seat)
                    if not p.bot and seat in m['player_ids'] and not m['connected'].get(seat,False):
                        disc=m['disconnect_at'].get(seat)
                        # Telefon kilitlenince/uygulama arka plana atılınca hemen bota
                        # devretme: yeniden bağlanmak için 45 sn tanı.
                        if disc and now-disc>=DISCONNECT_GRACE_SECONDS:
                            room.takeover_by_bot(seat,'afk');changed=True
                    if not p.bot and room.state.turn_deadline_ms and int(now*1000)>=room.state.turn_deadline_ms:
                        result=room.timeout_turn(seat)
                        changed=True
                        if result.ok:
                            m['afk_strikes'][seat]=m['afk_strikes'].get(seat,0)+1
                            # Sahip kararı: üst üste 3 sırada süre dolarsa bot devralır (öncesinde otomatik hamle).
                            if m['afk_strikes'][seat]>=AFK_STRIKES_FOR_BOT:
                                room.takeover_by_bot(seat,'afk')
                                # Oyuncu masada ama oynamıyor: bot, soket yenilense de kalır;
                                # yalnız oyuncunun kendi hamlesi / OYUNA DÖN ile bırakır.
                                m.setdefault('afk_takeover',set()).add(seat)
                        else:
                            room.state.log.append(f'WATCHDOG_TIMEOUT_RETRY seat={seat} code={result.code}')
                            room._set_turn_deadline()
                    elif p.bot and room.state.current_seat==seat:
                        changed=room.run_bots_until_human() or changed
                _record_round_if_finished(rid);_settle_if_finished(rid);_canak_round_start(rid)
                try:changed=_bot_social_tick(rid,room,m,now) or changed
                except Exception as exc:print(f'OKEYX_BOT_SOCIAL_FAIL {type(exc).__name__}:{exc}',flush=True)
                if changed:
                    _touch(rid)
                    _spawn_broadcast(rid)
            except Exception as exc:
                try:room.state.log.append(f'WATCHDOG_ERROR {type(exc).__name__}:{exc}')
                except Exception:pass
            # Her odadan sonra olay döngüsüne nefes ver: çok masada HTTP istekleri beklemesin.
            await asyncio.sleep(0)
        for rid in [x for x in BOT_SOCIAL if x not in ROOMS]:BOT_SOCIAL.pop(rid,None);_BOT_SOCIAL_AT.pop(rid,None)
        if _RUNTIME_DIRTY and time.monotonic()-_LAST_PERSIST_AT>=PERSIST_MIN_INTERVAL:_persist_runtime(force=True)
        # Bot taşı 0,5 sn'de bir aksın. 0,75 sn'lik tur bütün masayı dilimliyordu.
        await asyncio.sleep(.12)

def start_watchdog():
    global WATCHDOG_TASK
    _restore_runtime_once()
    if WATCHDOG_TASK is None or WATCHDOG_TASK.done():
        WATCHDOG_TASK=asyncio.create_task(room_watchdog())
