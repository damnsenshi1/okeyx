from __future__ import annotations
import json, os, threading, time, uuid, secrets, hashlib, random, re
import contextvars
from copy import deepcopy
from pathlib import Path
from app.core import player_names
from app.services.remote_store import SupabaseKV, RemoteSync, split_state, merge_state

# Bakiye hareket kaydı (20.11.24): her kaydetmede hesapların altın/elmas bakiyesi
# son bilinen değerle karşılaştırılır; fark varsa hesaba bir satır eklenir.
# Kaynak, isteği işleyen ara katmanın yazdığı LEDGER_REASON'dan gelir
# (ör. "POST /phase4/store/buy"). Böylece bakiyeyi değiştiren hiçbir yol atlanmaz.
LEDGER_REASON:contextvars.ContextVar[str]=contextvars.ContextVar('okeyx_ledger_reason',default='sistem')
LEDGER_KEEP=300
# Transfer kötüye kullanım önlemleri (tutar ve günlük sınır YOK; kullanıcı kararı).
TRANSFER_MIN=1
TRANSFER_BURST=(8,600)          # 10 dakikada en fazla 8 gönderim
TRANSFER_REVIEW_AT=10_000_000   # bu tutar ve üstü yetkili incelemesine düşer

# Hareket kaynağı → okunur etiket (ilk eşleşen önek kazanır).
LEDGER_LABELS=[
    ('transfer:','Altın transferi'),('POST /api/social/transfer-coins','Altın transferi'),('POST /api/social/gift','Hediye'),
    ('POST /api/phase4/store/buy','Mağaza satın alma'),('POST /api/phase4/store/google-verify','Google Play satın alma'),
    ('POST /api/phase4/dev/verify-purchase','Test satın alma'),('POST /api/phase4/side-games/play','Şans Salonu'),
    ('POST /api/phase4/salon/claim','Şans Salonu ödülü'),('POST /api/phase4/vip','VIP günlük ödül'),('POST /api/phase4/event','Etkinlik ödülü'),
    ('POST /api/phase4/pass','Okey Pass'),('POST /api/phase4/ads','Reklam ödülü'),('POST /api/account/:id/daily','Günlük ödül'),
    ('POST /api/account/:id/wheel','Şans çarkı'),('POST /api/account/:id/chest','Sandık'),('POST /api/account/:id/missions','Görev ödülü'),
    ('POST /api/account/:id/achievements','Başarım ödülü'),('POST /api/account/:id/season','Sezon ödülü'),('POST /api/clubs','Kulüp'),
    ('POST /api/tournament','Turnuva ödülü'),('POST /api/lobby','Masa giriş ücreti'),('POST /api/game','Oyun / masa'),
    ('POST /api/fun','Eğlence Köyü'),('POST /api/staff2/op','Yetkili düzeltmesi'),('POST /api/phase4/staff/wallet','Yetkili düzeltmesi'),
    ('POST /api/phase4/admin/refund','İade'),('POST /api/account/referral','Davet ödülü'),('sistem','Oyun sonucu / sistem'),
]

def ledger_label(source:str)->str:
    src=str(source or '')
    for prefix,label in LEDGER_LABELS:
        if src.startswith(prefix):return label
    return 'Diğer'

class ledger_reason:
    """with ledger_reason('transfer:...'): içindeki bakiye değişiklikleri bu kaynakla kaydedilir."""
    def __init__(self,reason:str):self.reason=reason;self._tok=None
    def __enter__(self):self._tok=LEDGER_REASON.set(self.reason);return self
    def __exit__(self,*a):LEDGER_REASON.reset(self._tok)

DATA_PATH=Path(os.getenv('OKEYX_DATA_PATH') or (Path(__file__).resolve().parents[2]/'data'/'accounts.json'))

DAILY_REWARDS=[2500,3000,3500,4000,5000,6500,10000]
GIFT_CATALOG={
    # Social gifts are short table moments, not gameplay advantages.
    'tea': {'name':'Çay','cost':0,'emoji':'🫖','reaction':False,'persistent':False},
    'coffee': {'name':'Türk Kahvesi','cost':0,'emoji':'☕','reaction':False,'persistent':False},
    'nazar': {'name':'Nazar Boncuğu','cost':0,'emoji':'🧿','reaction':False,'persistent':False},
    'rose': {'name':'Gül','cost':0,'emoji':'🌹','reaction':False,'persistent':False},
    'simit': {'name':'Simit','cost':0,'emoji':'🥨','reaction':False,'persistent':False},
    'cake': {'name':'Pasta','cost':0,'emoji':'🎂','reaction':False,'persistent':True},
    'trophy': {'name':'Altın Kupa','cost':0,'emoji':'🏆','reaction':False,'persistent':True},
    'fireworks': {'name':'Havai Fişek','cost':0,'emoji':'🎆','reaction':False,'persistent':True},
    # Masada fırlatılan eğlenceli tepkiler (oyunu etkilemez).
    'tomato': {'name':'Domates','cost':0,'emoji':'🍅','reaction':True,'persistent':False,'hidden':False},
    'egg': {'name':'Yumurta','cost':0,'emoji':'🥚','reaction':True,'persistent':False,'hidden':False},
    'heart': {'name':'Kalp','cost':0,'emoji':'❤️','reaction':False,'persistent':False,'hidden':False},
    'fire': {'name':'Ateş','cost':0,'emoji':'🔥','reaction':False,'persistent':False,'hidden':False},
    # Hidden aliases keep sessions from an older APK from failing mid-table.
    'punch': {'name':'Yumruk','cost':0,'emoji':'👊','reaction':True,'persistent':False,'hidden':False},
    'applause': {'name':'Alkış','cost':0,'emoji':'👏','reaction':True,'persistent':False,'hidden':False},
    'slipper': {'name':'Terlik','cost':0,'emoji':'🩴','reaction':False,'persistent':False,'hidden':False},
    'fish': {'name':'Balık Tokadı','cost':0,'emoji':'🐟','reaction':False,'persistent':False,'hidden':False},
    'rubber_chicken': {'name':'Lastik Tavuk','cost':0,'emoji':'🐔','reaction':False,'persistent':False,'hidden':False},
    'plunger': {'name':'Pompa','cost':0,'emoji':'🪠','reaction':False,'persistent':False,'hidden':False},
    'censored_banana': {'name':'Sansürlü Muz','cost':0,'emoji':'🍌','reaction':False,'persistent':False,'hidden':False},
    'money_rain': {'name':'Para Yağmuru','cost':0,'emoji':'💸','reaction':False,'persistent':False,'hidden':False},
    'crown': {'name':'Altın Taç','cost':0,'emoji':'👑','reaction':False,'persistent':False,'hidden':False},
    'rocket': {'name':'Roket','cost':0,'emoji':'🚀','reaction':False,'persistent':False,'hidden':False},
    'sports_car': {'name':'Spor Araba','cost':0,'emoji':'🏎️','reaction':False,'persistent':False,'hidden':False},
    'dragon': {'name':'Ejderha','cost':0,'emoji':'🐉','reaction':False,'persistent':False,'hidden':False},
    # Yeni hediyeler
    'lokum': {'name':'Lokum','cost':0,'emoji':'🍬','reaction':False,'persistent':False,'hidden':False},
    'doner': {'name':'Döner','cost':0,'emoji':'🥙','reaction':False,'persistent':False,'hidden':False},
    'ayran': {'name':'Ayran','cost':0,'emoji':'🥛','reaction':False,'persistent':False,'hidden':False},
    'balloon': {'name':'Balon','cost':0,'emoji':'🎈','reaction':False,'persistent':False,'hidden':False},
    'kiss': {'name':'Öpücük','cost':0,'emoji':'💋','reaction':False,'persistent':False,'hidden':False},
    'ghost': {'name':'Hayalet','cost':0,'emoji':'👻','reaction':False,'persistent':False,'hidden':False},
    'clown': {'name':'Palyaço Burnu','cost':0,'emoji':'🤡','reaction':True,'persistent':False,'hidden':False},
    'water': {'name':'Su Balonu','cost':0,'emoji':'💦','reaction':True,'persistent':False,'hidden':False},
    'pie': {'name':'Yüze Pasta','cost':0,'emoji':'🥧','reaction':True,'persistent':False,'hidden':False},
    'bomb': {'name':'Bomba','cost':0,'emoji':'💣','reaction':True,'persistent':False,'hidden':False},
    'gold_rain': {'name':'Altın Yağmuru','cost':0,'emoji':'🪙','reaction':False,'persistent':False,'hidden':False},
    'confetti': {'name':'Konfeti','cost':0,'emoji':'🎉','reaction':False,'persistent':False,'hidden':False},
    'unicorn': {'name':'Unicorn','cost':0,'emoji':'🦄','reaction':False,'persistent':False,'hidden':False},
    'lightning': {'name':'Şimşek','cost':0,'emoji':'⚡','reaction':False,'persistent':False,'hidden':False},
    'diamond_ring': {'name':'Pırlanta Yüzük','cost':0,'emoji':'💍','reaction':False,'persistent':False,'hidden':False},
    # v24 komik fırlatmalıklar (avatara yapışır, iz bırakır)
    'rolling_pin': {'name':'Oklava','cost':0,'emoji':'🥖','reaction':True,'persistent':False,'hidden':False},
    'pan': {'name':'Tava','cost':0,'emoji':'🍳','reaction':True,'persistent':False,'hidden':False},
    'watermelon': {'name':'Karpuz','cost':0,'emoji':'🍉','reaction':True,'persistent':False,'hidden':False},
    'cabbage': {'name':'Lahana','cost':0,'emoji':'🥬','reaction':True,'persistent':False,'hidden':False},
    'snowball': {'name':'Kartopu','cost':0,'emoji':'⚪','reaction':True,'persistent':False,'hidden':False},
    'pillow': {'name':'Yastık','cost':0,'emoji':'🛏️','reaction':True,'persistent':False,'hidden':False},
    'rubber_duck': {'name':'Lastik Ördek','cost':0,'emoji':'🦆','reaction':True,'persistent':False,'hidden':False},
    'smelly_sock': {'name':'Kokulu Çorap','cost':0,'emoji':'🧦','reaction':True,'persistent':False,'hidden':False},
    'onion': {'name':'Soğan','cost':0,'emoji':'🧅','reaction':True,'persistent':False,'hidden':False},
    'mud': {'name':'Çamur Topu','cost':0,'emoji':'🟤','reaction':True,'persistent':False,'hidden':False},
    'disco_ball': {'name':'Disko Küresi','cost':0,'emoji':'🪩','reaction':False,'persistent':True,'hidden':False},
    'party_popper': {'name':'Konfeti Patlatıcı','cost':0,'emoji':'🎊','reaction':False,'persistent':True,'hidden':False},
    # Eğlence sekmesi (tam ekran gösteri değil): her birinin kendi sesi ve çizimi var.
    'davul': {'name':'Davul','cost':0,'emoji':'🥁','reaction':False,'persistent':False,'hidden':False},
    'fener': {'name':'Fener','cost':0,'emoji':'🏮','reaction':False,'persistent':False,'hidden':False},
    'duduk': {'name':'Düdük','cost':0,'emoji':'📯','reaction':False,'persistent':False,'hidden':False},
    'maytap': {'name':'Maytap','cost':0,'emoji':'🎇','reaction':False,'persistent':False,'hidden':False},
    'zurna': {'name':'Zurna','cost':0,'emoji':'🎺','reaction':False,'persistent':False,'hidden':False},
    'halay': {'name':'Halay','cost':0,'emoji':'💃','reaction':False,'persistent':False,'hidden':False},
    'tesbih': {'name':'Tesbih','cost':0,'emoji':'📿','reaction':False,'persistent':False,'hidden':False},
    'kemence': {'name':'Kemençe','cost':0,'emoji':'🎻','reaction':False,'persistent':False,'hidden':False},
}
# Masadaki gösterim biçimi: 'stick' = avatara "tak" diye yapışır,
# 'big' = tüm ekranı kaplayan kısa gösteri, 'float' = avatarın üstünde süzülür.
GIFT_STICK={'tomato','egg','punch','slipper','fish','rubber_chicken','plunger','censored_banana','clown','water','pie','bomb',
            'rolling_pin','pan','watermelon','cabbage','snowball','pillow','rubber_duck','smelly_sock','onion','mud'}
GIFT_BIG={'dragon','sports_car','rocket','money_rain','crown','fireworks','trophy','cake','gold_rain','confetti','unicorn','lightning','diamond_ring','disco_ball','party_popper'}
GIFT_FUN={'davul','fener','duduk','maytap','zurna','halay','tesbih','kemence'}
# Profilde iz bırakma: büyük (gösterişli) hediyeler KALICI — yeni kalıcı
# hediye gelince eskisinin yerine geçer. Diğerleri GEÇİCİ: fırlatılanlar
# (terlik, domates…) 10 dk, ikramlar (çay, gül…) 5 dk görünür, sonra düşer.
GIFT_PERMANENT=set(GIFT_BIG)
# Yüze atılan hediyenin izi 5 sn sonra silinir (kullanıcı kararı); ikram rozetleri 5 dk.
GIFT_TEMP_SECONDS={'stick':5,'float':300}

def gift_mode(gift_type:str)->str:
    return 'permanent' if gift_type in GIFT_PERMANENT else 'temporary'

def gift_badges(a:dict,now:float|None=None)->dict:
    """Oyuncunun profilinde/masada görünen hediye izleri (süresi dolanlar düşer)."""
    now=now or _now()
    d=a.get('gift_display') or {}
    temp=[x for x in (d.get('temporary') or []) if float(x.get('expires_at',0) or 0)>now][-3:]
    return {'permanent':deepcopy(d.get('permanent')),'temporary':deepcopy(temp)}

# Aynı hediye için bekleme: küçük hediyeler 3 sn, tam ekran gösteriler 6 sn.
GIFT_COOLDOWN_S=3.0
GIFT_BIG_COOLDOWN_S=6.0
for _gid,_row in GIFT_CATALOG.items():
    _row.setdefault('style','stick' if _gid in GIFT_STICK else ('big' if _gid in GIFT_BIG else ('fun' if _gid in GIFT_FUN else 'float')))
    _row.setdefault('cooldown_s',GIFT_BIG_COOLDOWN_S if _row['style']=='big' else GIFT_COOLDOWN_S)
WHEEL_REWARDS=[500,1000,1500,2500,5000,10000,25000]
CHEST_REWARDS=[750,1250,2000,3500,5000,7500,15000]
SEASON_ID='2026-S1'
SEASON_MILESTONES=[
    {'id':'s1_5','points':5,'chips':1500},
    {'id':'s1_15','points':15,'chips':3500},
    {'id':'s1_30','points':30,'chips':7500},
    {'id':'s1_60','points':60,'chips':15000},
]


def _now()->int:return int(time.time())

# Maç kilidi: masada maç sürerken masa ücreti (turbo'da gereken bakiye) kadar
# altın kilitlenir. Transfer, mağaza, yan oyun gibi harcamalar kilidin altına
# inemez; böylece kaybeden maç ortasında altınını boşaltıp hesaplaşmadan
# kaçamaz. Kilit hesaplaşmada kalkar; oda kaybolursa süresi dolunca düşer.
MATCH_LOCK_TTL_S=3*3600
# Güvenli bakiye tavanı: 1 katrilyon. Hata/hileyle sayının taşıp bozulmasını önler
# (64 bit sınırı ~9,2 kentilyon); oyunda kimse bu seviyeye yaklaşmaz.
CHIPS_CAP=1_000_000_000_000_000

def locked_chips(a:dict,now:int|None=None)->int:
    locks=a.get('match_locks') or {}
    if not isinstance(locks,dict):return 0
    now=now or _now()
    return sum(int(v.get('amount',0) or 0) for v in locks.values() if isinstance(v,dict) and int(v.get('until',0) or 0)>now)

def spendable_chips(a:dict)->int:
    return max(0,int(a.get('chips',0) or 0)-locked_chips(a))

# Oyun günü Türkiye saatine göre döner (Render sunucusu UTC çalışır).
# Eskiden gece 00:00-03:00 arası istemci "ödül hazır" derken sunucu hâlâ
# önceki günü sayıyor ve "Bu işlem şu anda tamamlanamadı" hatası çıkıyordu.
GAME_UTC_OFFSET_SECONDS=int(os.environ.get('OKEYX_GAME_UTC_OFFSET_SECONDS','10800'))

# player_id -> son nabız (yalnız bellekte; sunucu yeniden başlarsa herkes çevrimdışı başlar)
PRESENCE:dict[str,float]={}
PRESENCE_WINDOW_SECONDS=60.0

def seen_recently(player_id:str,window:float=PRESENCE_WINDOW_SECONDS)->bool:
    ts=PRESENCE.get(player_id)
    return bool(ts and _now()-ts<window)

# Masada yalnızca sahip olunan kozmetikler gösterilir. Varsayılanlar
# (rack_classic, tiles_classic, cloth_green, frame_none) herkese açıktır.
_DEFAULT_COSMETICS={'rack':'rack_classic','tiles':'tiles_classic','cloth':'cloth_green','frame':'frame_none'}


def _owned_equipped(a:dict)->dict:
    inv=set(a.get('inventory') or [])
    out={}
    for cat,item in dict(a.get('equipped') or {}).items():
        item=str(item or '')
        if not item:continue
        if item in inv or item==_DEFAULT_COSMETICS.get(cat):
            out[cat]=item
        elif cat in _DEFAULT_COSMETICS:
            out[cat]=_DEFAULT_COSMETICS[cat]
    return out


def _game_time(ts:int|float|None=None):
    return time.gmtime((ts or _now())+GAME_UTC_OFFSET_SECONDS)

def _day_key(ts:int|None=None)->str:
    return time.strftime('%Y-%m-%d',_game_time(ts))

def _month_key(ts:int|None=None)->str:
    return time.strftime('%Y-%m',_game_time(ts))


def _week_key(ts:int|None=None)->str:
    return time.strftime('%Y-W%W',_game_time(ts))


def _sanitize_social_text(value:str,max_len:int=160)->str:
    from ..core.textfilter import mask,is_spam
    text=' '.join((value or '').split())
    if not text:return ''
    if is_spam(text):return ''
    text,_flag=mask(text)
    return text[:max_len]

def _referral_code(player_id:str)->str:
    digest=hashlib.sha256(player_id.encode('utf-8')).hexdigest()[:8].upper()
    return f'OKX{digest}'

def _public_id(player_id:str)->str:
    """Stable, human-shareable public id.

    UUID fragments were too long and looked like database keys in the UI.
    A six digit number is short enough to read over voice/chat while the full
    auth UUID remains the private primary identity. Collisions are resolved by
    AccountStore._ensure_unique_public_id when accounts are loaded/created.
    """
    digest=hashlib.sha256((player_id or 'okeyx').encode('utf-8')).digest()
    number=100000+(int.from_bytes(digest[:8],'big')%900000)
    return f'OX-{number:06d}'

def _league_tier(points:int)->str:
    if points>=1800:return 'Şampiyonlar'
    if points>=900:return 'Elmas'
    if points>=450:return 'Altın'
    if points>=180:return 'Gümüş'
    return 'Bronz'

def _level_for_xp(xp:int)->int:
    # Fast early progression, gradually slower.
    level=1
    need=600
    left=max(0,int(xp))
    while left>=need and level<100:
        left-=need;level+=1;need=int(need*1.14+80)
    return level

def _base_account(player_id:str,name:str='Oyuncu',email:str|None=None,avatar_url:str|None=None,is_guest:bool=False)->dict:
    return {
        'id':player_id,'public_id':_public_id(player_id),'is_guest':bool(is_guest),'name':(name or 'Oyuncu')[:24],'email':email,'avatar_url':avatar_url,'session_token':secrets.token_urlsafe(32),
        'chips':1_000_000,'economy_schema_version':2,'xp':0,'level':1,'created_at':_now(),'last_seen':_now(),
        'stats':{
            'games':0,'wins':0,'losses':0,'rounds':0,'okey_finishes':0,'pair_finishes':0,
            'series_opens':0,'pair_opens':0,'best_streak':0,'current_streak':0,
            'total_xp_earned':0,'chips_won':0,'chips_spent':0,
        },
        'daily':{'last_claim_day':None,'streak':0,'last_claim_at':None},
        'mission_state':{'day':_day_key(),'week':_week_key(),'daily':{},'weekly':{}},
        'achievements':[],
        'friends':[],
        'friend_requests':[],
        'sent_friend_requests':[],
        'recent_players':[],
        'notifications':[],
        'gifts_received':[],
        'wheel':{'last_spin_day':None,'last_reward':0,'spins':0},
        'chests':{'keys':1,'last_free_day':None,'opened':0},
        'blocked':[],
        'muted':[],
        'reports_made':0,
        'referral':{'code':_referral_code(player_id),'redeemed_code':None,'referrals':[]},
        'league':{'week':_week_key(),'points':0,'city':'Denizli','tier':'Bronz'},
        'club_id':None,
        'club_rewards':{'claimed_weeks':[]},
        'season':{'id':SEASON_ID,'points':0,'claimed':[]},
        'push_tokens':[],
        'device_ids':[],
        'security':{'risk_flags':[],'device_account_count':1},
        'match_history':[],
        'settings':{'notifications':True,'friend_requests':True,'invites':True,'gifts':True,'chat':True},
        'coin_transfers':{'day':_day_key(),'sent_today':0,'received_today':0,'history':[]},
    }

DAILY_MISSIONS=[
    {'id':'daily_play_1','title':'1 oyun oyna','target':1,'metric':'games','reward_chips':1200,'reward_xp':80},
    {'id':'daily_win_1','title':'1 oyun kazan','target':1,'metric':'wins','reward_chips':2200,'reward_xp':150},
    {'id':'daily_rounds_3','title':'3 el tamamla','target':3,'metric':'rounds','reward_chips':1600,'reward_xp':110},
]
WEEKLY_MISSIONS=[
    {'id':'weekly_play_10','title':'10 oyun oyna','target':10,'metric':'games','reward_chips':9000,'reward_xp':700},
    {'id':'weekly_win_4','title':'4 oyun kazan','target':4,'metric':'wins','reward_chips':12000,'reward_xp':1000},
    {'id':'weekly_rounds_20','title':'20 el tamamla','target':20,'metric':'rounds','reward_chips':10000,'reward_xp':850},
]

# Önemli bildirimler anında FCM ile gider (yedek yoklama Android'de 15+ dk gecikir).
PUSH_KINDS={'friend_request','friend','friend_table','invite','gift_received','canak','vip','support','season','referral','tournament','daily_ready','event','admin','moderation','social_transfer','club_reward'}

# ── Bildirim politikası (tek kaynak) ─────────────────────────────────────────
# Telefona (push ya da Android yedek yoklaması) düşüp düşmeyeceğine yalnız burası
# karar verir; uygulama içi zil her zaman tam listeyi gösterir.
NOTI_PROMO_KINDS={'event','tournament','canak','daily_ready','season','referral','club_reward','vip'}
NOTI_ALWAYS_KINDS={'support','moderation','admin'}
NOTI_GROUP_WINDOW=600  # aynı kişiden 10 dk içindeki hediye/transfer tek bildirimde toplanır


def _istanbul_hour(ts:float|None=None)->int:
    # Türkiye yaz saati uygulamıyor: sabit UTC+3.
    return int(((ts if ts is not None else time.time())+3*3600)//3600%24)


def noti_pref_key(kind:str)->str|None:
    if kind=='friend_table':return 'friend_table'
    if kind.startswith('friend'):return 'friend'
    if kind=='invite':return 'invite'
    if kind in ('gift_received','social_transfer'):return 'gift'
    if kind in ('event','tournament','canak'):return 'event'
    if kind in ('daily_ready',):return 'daily'
    if kind in ('season','referral','club_reward','vip'):return 'reward'
    return None


def push_allowed(acc:dict,kind:str,ts:float|None=None)->bool:
    """Bu bildirim telefona düşmeli mi? (tercih + sessiz saat; çevrimiçi kontrolü çağıranda)."""
    if kind not in PUSH_KINDS:return False
    prefs=acc.get('notification_prefs') or {}
    if kind in NOTI_ALWAYS_KINDS:return prefs.get('push') is not False
    if prefs.get('push') is False:return False
    key=noti_pref_key(kind)
    if key and prefs.get(key) is False:return False
    h=_istanbul_hour(ts)
    # Gece sessiz (varsayılan açık): tanıtım/ödül hatırlatmaları 23:00–09:00 arası susar.
    # Günlük çağrı ve etkinlik duyurusu kendi zaman penceresiyle (sabah/akşam) gönderilir;
    # burada duvar saatine bakmak zamanlayıcının saatini ezer.
    if kind in NOTI_PROMO_KINDS and kind not in ('daily_ready','event') and prefs.get('quiet',True) is not False and (h>=23 or h<9):return False
    # Rahatsız etme (varsayılan kapalı): 00:00–09:00 arası destek dışında hiçbir şey çalmaz.
    if prefs.get('dnd') is True and h<9:return False
    return True


def _table_pet(a:dict)->dict|None:
    """Masada avatarın yanında oturan evcil dost: yalnız tok (beslenmiş) olanı gelir."""
    best=None
    now=_now()
    for p in (a.get('pets') or {}).values():
        try:
            hours=max(0,now-int(p.get('tick_at',now) or now))/3600.0
            hunger=float(p.get('hunger',0))-4.0*hours
            joy=float(p.get('joy',0))-3.0*hours
        except Exception:
            continue
        if hunger<20:continue
        xp=int(p.get('xp',0) or 0)
        cand={'kind':str(p.get('kind') or ''),'name':str(p.get('name') or '')[:16],'xp':xp,'mood':'happy' if hunger>=70 and joy>=70 else ('sad' if joy<20 else 'ok')}
        if best is None or xp>best['xp']:best=cand
    if best:best.pop('xp',None)
    return best

class AccountStore:
    def __init__(self,path:Path=DATA_PATH,remote:'SupabaseKV|None'=None,local_only:bool=False):
        # local_only=True: sistem testi gibi geçici depolar ASLA uzak veritabanına
        # bağlanmaz (canlı veriye yazma riski sıfır).
        self.local_only=local_only
        self.path=path
        self.path.parent.mkdir(parents=True,exist_ok=True)
        self._lock=threading.RLock()
        self._data=self._empty_data()
        self._sync:RemoteSync|None=None
        self._remote_error:str|None=None
        # Bakiye hareket kaydı için son bilinen bakiyeler (pid → (altın, elmas)).
        self._bal:dict[str,tuple[int,int]]={}
        # remote verilmezse ve ortamda Supabase service anahtarı varsa otomatik bağlanır.
        if local_only:
            remote=None
        elif remote is None:
            from app.core.config import settings
            if settings.remote_store_enabled:
                remote=SupabaseKV(settings.supabase_url,settings.supabase_service_role_key)
        self._load()
        if remote is not None:
            self._sync=RemoteSync(remote,self._snapshot_rows)
            self._remote_error='not_loaded'
            self._load_remote()
            self._sync.start()
        self.prime_ledger()

    @staticmethod
    def _empty_data()->dict:
        return {'accounts':{},'clubs':{},'reports':[],'referral_devices':{},'device_accounts':{},'canak':{'balance':0,'history':[]},'activity':[]}

    @property
    def ready(self)->bool:
        """Uzak depo tanımlıysa yalnızca başarıyla yüklendikten sonra hazırdır.

        Hazır değilken hesap açmak/okumak, oyuncuya sıfırdan (taze coinli) hesap
        vermek ve sonra gerçek hesabı ezmek demek olurdu; bu yüzden 503 döneriz."""
        return self._sync is None or self._sync.loaded

    def _snapshot_rows(self)->dict:
        with self._lock:
            return split_state(deepcopy(self._data))

    def _load_remote(self)->bool:
        """Supabase'den tüm veriyi çeker. Başarısızsa False; arka planda yeniden denenir."""
        sync=self._sync
        if sync is None:return True
        try:
            rows=sync.kv.load_all()
        except Exception as exc:
            self._remote_error=str(exc)[:300]
            print(f'OKEYX_REMOTE_LOAD_FAIL {self._remote_error}',flush=True)
            threading.Thread(target=self._retry_remote_load,name='okeyx-remote-load-retry',daemon=True).start()
            return False
        with self._lock:
            if rows:
                self._data=merge_state(rows,self._empty_data())
                for key,default in self._empty_data().items():
                    self._data.setdefault(key,default)
            # rows boşsa: ilk kurulum; yerel (varsa) veri ilk flush'ta yüklenir.
            sync.mark_known(rows)
            sync.loaded=True
            self._remote_error=None
        sync.mark_dirty()
        print(f'OKEYX_REMOTE_LOADED rows={len(rows)}',flush=True)
        return True

    def _retry_remote_load(self):
        delay=3.0
        while self._sync is not None and not self._sync.loaded:
            time.sleep(delay)
            try:
                if self._load_remote_quiet():return
            except Exception:
                pass
            delay=min(delay*2,60.0)

    def _load_remote_quiet(self)->bool:
        sync=self._sync
        try:
            rows=sync.kv.load_all()
        except Exception as exc:
            self._remote_error=str(exc)[:300];return False
        with self._lock:
            if rows:
                local_only={k:v for k,v in self._data.get('accounts',{}).items() if f'account:{k}' not in rows}
                self._data=merge_state(rows,self._empty_data())
                for key,default in self._empty_data().items():
                    self._data.setdefault(key,default)
                self._data['accounts'].update(local_only)
            sync.mark_known(rows);sync.loaded=True;self._remote_error=None
        sync.mark_dirty();print(f'OKEYX_REMOTE_LOADED rows={len(rows)}',flush=True)
        return True

    def flush(self)->int:
        """Bekleyen değişiklikleri hemen Supabase'e yazar (kapanışta çağrılır)."""
        if self._sync is None:return 0
        try:return self._sync.flush()
        except Exception as exc:
            self._remote_error=str(exc)[:300];return 0

    def remote_status(self)->dict:
        return {'enabled':self._sync is not None,'loaded':self.ready,'error':self._remote_error,'accounts':len(self._data.get('accounts',{}))}

    def link_play_games(self,player_id:str,pgs_id:str,name:str='')->dict:
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return {'ok':False,'code':'account_not_found'}
            owner=self._data.setdefault('play_games_links',{}).get(pgs_id)
            if owner and owner!=player_id and owner in self._data['accounts']:
                return {'ok':False,'code':'play_games_linked_elsewhere'}
            prev=(a.get('play_games') or {}).get('player_id')
            if prev and prev!=pgs_id:self._data['play_games_links'].pop(prev,None)
            self._data['play_games_links'][pgs_id]=player_id
            a['play_games']={'player_id':pgs_id,'name':name,'linked_at':_now()}
            self._save()
            return {'ok':True,'play_games':deepcopy(a['play_games'])}

    def purge_account(self,player_id:str)->bool:
        """Hesabı ve diğer oyuncuların listelerindeki izini siler (KVKK / hesap silme)."""
        with self._lock:
            gone=self._data['accounts'].pop(player_id,None)
            existed=gone is not None
            pg=((gone or {}).get('play_games') or {}).get('player_id')
            if pg:self._data.setdefault('play_games_links',{}).pop(pg,None)
            for a in self._data['accounts'].values():
                for key in ('friends','friend_requests','sent_friend_requests','recent_players','blocked','muted'):
                    if isinstance(a.get(key),list):a[key]=[x for x in a[key] if x!=player_id and (not isinstance(x,dict) or x.get('id')!=player_id)]
            for club in self._data.get('clubs',{}).values():
                if isinstance(club.get('members'),list):
                    club['members']=[m for m in club['members'] if (m if isinstance(m,str) else (m or {}).get('id'))!=player_id]
            self._save()
            return existed

    def _load(self):
        with self._lock:
            try:
                if self.path.exists():
                    raw=json.loads(self.path.read_text(encoding='utf-8'))
                    if isinstance(raw,dict) and isinstance(raw.get('accounts'),dict):
                        self._data=raw
                        self._data.setdefault('clubs',{})
                        self._data.setdefault('reports',[])
                        self._data.setdefault('referral_devices',{})
                        self._data.setdefault('device_accounts',{})
                        self._data.setdefault('canak',{'balance':0,'history':[]})
                        self._data.setdefault('activity',[])
            except Exception:
                self._data={'accounts':{},'clubs':{},'reports':[],'referral_devices':{},'device_accounts':{},'canak':{'balance':0,'history':[]},'activity':[]}

    def _track_balances(self)->None:
        """Bakiyesi değişen hesaplara hareket satırı ekler (kilit içinde çağrılır)."""
        reason=LEDGER_REASON.get()
        now=_now()
        for pid,a in self._data.get('accounts',{}).items():
            if not isinstance(a,dict):continue
            try:cur=(int(a.get('chips',0) or 0),int(a.get('diamonds',0) or 0))
            except (TypeError,ValueError):continue
            prev=self._bal.get(pid)
            self._bal[pid]=cur
            if prev is None or prev==cur:continue
            row={'at':now,'coins':cur[0]-prev[0],'diamonds':cur[1]-prev[1],'coins_after':cur[0],'diamonds_after':cur[1],'source':reason[:80]}
            led=a.setdefault('ledger',[])
            led.insert(0,row)
            if len(led)>LEDGER_KEEP:del led[LEDGER_KEEP:]

    def prime_ledger(self)->None:
        """Yüklemeden sonra mevcut bakiyeleri başlangıç kabul eder (geçmişe satır yazılmaz)."""
        with self._lock:
            self._bal={pid:(int(a.get('chips',0) or 0),int(a.get('diamonds',0) or 0)) for pid,a in self._data.get('accounts',{}).items() if isinstance(a,dict)}

    def ledger_view(self,player_id:str,limit:int=100)->list[dict]:
        with self._lock:
            a=self._data['accounts'].get(player_id) or {}
            rows=deepcopy((a.get('ledger') or [])[:max(1,min(LEDGER_KEEP,int(limit or 100)))])
        for r in rows:r['label']=ledger_label(r.get('source',''))
        return rows

    def _save(self):
        with self._lock:
            self._track_balances()
            if self._sync is not None:
                # Kalıcılık Supabase'de; yerel disk geçici olduğu için yazılmaz.
                self._sync.mark_dirty()
                return
            tmp=self.path.with_suffix('.tmp')
            tmp.write_text(json.dumps(self._data,ensure_ascii=False,separators=(',',':')),encoding='utf-8')
            tmp.replace(self.path)

    RETIRED_LOGINS_KEEP=20

    def claim_login(self,player_id:str,login_id:str|None)->str:
        """Tek cihaz kuralı (sahip isteği 26.12.2026): hesaba en son hangi
        cihazdan GİRİŞ yapıldıysa yalnız o açık kalır. login_id, Supabase'in her
        girişte ürettiği oturum kimliğidir (uygulama kapanıp açılınca değişmez).
        Dönen: 'same' | 'new' (eski cihaz düştü) | 'retired' (bu cihaz eskisi)."""
        login_id=str(login_id or '')
        if not login_id:return 'same'
        with self._lock:
            a=self._data.get('accounts',{}).get(player_id)
            if not a:return 'same'
            retired=a.setdefault('retired_logins',[])
            if login_id in retired:return 'retired'
            current=str(a.get('login_id') or '')
            if current==login_id:return 'same'
            a['login_id']=login_id
            if not current:
                self._save();return 'same'
            retired.append(current);del retired[:-self.RETIRED_LOGINS_KEEP]
            self._save()
            return 'new'

    def rotate_session(self,player_id:str)->dict|None:
        """Invalidate every older app session and issue one fresh account token."""
        with self._lock:
            account=self._data.get('accounts',{}).get(player_id)
            if not account:return None
            account['session_token']=secrets.token_urlsafe(32)
            self._maybe_comeback(player_id,account)
            account['last_seen']=_now()
            self._save()
            return deepcopy(account)

    def verify(self,player_id:str,token:str|None)->bool:
        if not player_id or not token:return False
        with self._lock:
            a=self._data['accounts'].get(player_id)
            expected=str((a or {}).get('session_token') or '')
            if expected and secrets.compare_digest(expected,str(token)):return True
        return self._verify_remote(player_id,str(token))

    # Render yeni sürümü açarken eski sunucu birkaç saniye daha çalışır. Yeni
    # sunucu veriyi açılışta yüklediği için, o arada eski sunucuda yenilenen
    # oturum anahtarı burada eski kalır ve oyuncu "başka cihazda açıldı" diye
    # atılırdı. Anahtar tutmazsa Supabase'deki güncel satıra bir kez bakılır:
    # orada da tutmuyorsa gerçekten başka bir cihaz girmiştir.
    REMOTE_VERIFY_GAP=10.0

    def _verify_remote(self,player_id:str,token:str)->bool:
        sync=self._sync
        if sync is None or not sync.loaded:return False
        now=time.time()
        with self._lock:
            checks=self.__dict__.setdefault('_remote_checks',{})
            if now-float(checks.get(player_id,0))<self.REMOTE_VERIFY_GAP:return False
            checks[player_id]=now
            if len(checks)>5000:
                for k in [k for k,v in checks.items() if now-float(v)>60]:checks.pop(k,None)
        key=f'account:{player_id}'
        try:
            remote=sync.kv.get(key)
        except Exception as exc:
            print(f'OKEYX_SESSION_REMOTE_CHECK_FAIL {str(exc)[:120]}',flush=True)
            return False
        if not isinstance(remote,dict):return False
        rt=str(remote.get('session_token') or '')
        if not rt or not secrets.compare_digest(rt,token):return False
        with self._lock:
            local=self._data['accounts'].get(player_id)
            if local is None or sync.is_unchanged(key,local):
                # Yerelde dokunulmamış: eski sunucunun son hâli (bakiye dahil) alınır.
                self._data['accounts'][player_id]=deepcopy(remote)
                sync.mark_row_known(key,remote)
            else:
                # Bu sunucuda da değişiklik var: yalnız oturum anahtarı alınır.
                cur=str(local.get('session_token') or '')
                if cur and secrets.compare_digest(cur,token):return True
                local['session_token']=rt
                self._save()
            checks.pop(player_id,None)
        print(f'OKEYX_SESSION_RECOVERED {player_id[:8]}',flush=True)
        return True

    # ------------------------------------------------ Oyuncu adı (tek kişiye ait)
    GUEST_NAME_HOLD=30*86400  # girmeyen misafirin adı bu süreden sonra boşa çıkar

    def _name_holder(self,player_id:str,name:str)->str|None:
        """Adı kullanan BAŞKA hesap; uzun süredir girmeyen misafir adı tutmaz."""
        key=player_names.name_key(name)
        for pid,a in self._data.get('accounts',{}).items():
            if pid==player_id or player_names.name_key(a.get('name') or '')!=key:continue
            if a.get('is_guest') and _now()-float(a.get('last_seen') or 0)>self.GUEST_NAME_HOLD:continue
            return pid
        return None

    def _guest_name(self,player_id:str,guest:bool=True)->str:
        word='Misafir' if guest else 'Oyuncu'
        seed=int(hashlib.sha256(player_id.encode()).hexdigest()[:12],16)
        for i in range(200):
            name=f'{word}{1000+(seed+i*7919)%9000}' if i<100 else f'{word}{10000+(seed+i*7919)%90000}'
            if not self._name_holder(player_id,name):return name
        return f'{word}{seed%10**9}'

    def name_suggestions(self,player_id:str,name:str,count:int=3)->list[str]:
        base=re.sub(r'\d+$','',player_names.clean(name)).strip()[:18]
        if player_names.is_generic(base) or player_names.problem(base+'xx'):base='Okeyci'
        seed=int(hashlib.sha256(f'{player_id}:{name}'.encode()).hexdigest()[:8],16);out=[]
        for cand in [f'{base}Usta',f'{base}{10+seed%89}',f'{base}101',*[f'{base}{100+(seed+i*37)%899}' for i in range(60)]]:
            if len(out)>=count:break
            if cand not in out and not player_names.problem(cand) and not self._name_holder(player_id,cand):out.append(cand)
        return out

    def check_name(self,player_id:str,name:str)->dict:
        from app.core.config import settings
        with self._lock:
            name=player_names.clean(name);mine=(self._data.get('accounts',{}).get(player_id) or {}).get('name') or ''
            if mine and player_names.name_key(mine)==player_names.name_key(name) and not player_names.is_generic(name):
                return {'ok':True,'name':name,'mine':True}
            code=player_names.problem(name,owner=player_id in settings.owner_ids)
            if not code and self._name_holder(player_id,name):code='name_taken'
            if code:
                return {'ok':False,'code':code,'name':name,'suggestions':self.name_suggestions(player_id,name) if code in ('name_taken','name_reserved') else []}
            return {'ok':True,'name':name}

    def _release_idle_guests(self,player_id:str,name:str)->None:
        key=player_names.name_key(name)
        for pid,a in self._data.get('accounts',{}).items():
            if pid!=player_id and a.get('is_guest') and player_names.name_key(a.get('name') or '')==key:a['name']=self._guest_name(pid)

    def _resolve_name(self,player_id:str,name:str,current:str='',guest:bool=True)->str:
        """Girişte gelen ad: uygunsa o, değilse eldeki ad, o da yoksa boş bir benzeri.
        Giriş ad yüzünden asla durmaz."""
        name=player_names.clean(name)
        if not player_names.is_generic(name):
            got=self.check_name(player_id,name)
            if got['ok']:
                if not got.get('mine'):self._release_idle_guests(player_id,name)
                return name
            if current and not player_names.is_generic(current):return current
            if got['code'] in ('name_taken','name_reserved'):
                free=[x for x in self.name_suggestions(player_id,name,6) if re.search(r'\d$',x)]
                if free:return free[0]
        if current and not player_names.is_generic(current):return current
        return self._guest_name(player_id,guest)

    def claim_name(self,player_id:str,name:str)->dict:
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return {'ok':False,'code':'account_not_found'}
            got=self.check_name(player_id,name)
            if not got['ok']:return got
            if not got.get('mine'):self._release_idle_guests(player_id,got['name'])
            a['name']=got['name'];self._save()
            return {'ok':True,'name':got['name']}

    def bootstrap_guest(self,player_id:str,name:str='Oyuncu',session_token:str|None=None)->dict|None:
        if not player_id:raise ValueError('player_id_required')
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if a:
                if not self.verify(player_id,session_token):return None
                a['name']=self._resolve_name(player_id,name,a.get('name') or '')
                a['last_seen']=_now();self._normalize(a);self._save();return deepcopy(a)
            a=_base_account(player_id,self._resolve_name(player_id,name),is_guest=True);a['chips']=int(self.economy()['welcome_chips'])
            a['public_id']=self._ensure_unique_public_id(player_id,a.get('public_id'))
            self._data['accounts'][player_id]=a;self._save();return deepcopy(a)

    def ensure(self,player_id:str,name:str='Oyuncu',email:str|None=None,avatar_url:str|None=None,is_guest:bool=False)->dict:
        if not player_id:raise ValueError('player_id_required')
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:
                a=_base_account(player_id,self._resolve_name(player_id,name,guest=is_guest),email,avatar_url,is_guest=is_guest);a['chips']=int(self.economy()['welcome_chips'])
                a['public_id']=self._ensure_unique_public_id(player_id,a.get('public_id'))
                self._data['accounts'][player_id]=a
            else:
                a['name']=self._resolve_name(player_id,name,a.get('name') or '',is_guest)
                if email:a['email']=email
                if avatar_url:a['avatar_url']=avatar_url
                a['is_guest']=bool(is_guest)
                # One-time DEVELOPMENT economy migration. Old test accounts
                # created before the million-coin economy kept tiny balances
                # even after a clean APK install because accounts.json lives on
                # the PC backend. Never run this refill in production.
                if int(a.get('economy_schema_version',1) or 1)<2 and os.getenv('ENV','development').lower()!='production':
                    a['chips']=max(1_000_000,int(a.get('chips',0) or 0))
                    a['economy_schema_version']=2
                a['public_id']=self._ensure_unique_public_id(player_id,a.get('public_id'))
                self._maybe_comeback(player_id,a)
                a['last_seen']=_now()
                self._normalize(a)
            self._save()
            return deepcopy(a)

    def sync_local_wallet(self,player_id:str,coins:int,diamonds:int=0)->dict:
        """Developer-only wallet hydration for LAN/USB gameplay builds.

        The phone has already loaded the authenticated Supabase profile. Keeping
        the local game engine on that exact balance prevents false
        insufficient-funds errors and makes table entry testable.
        """
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a: raise ValueError('account_not_found')
            a['chips']=max(0,int(coins))
            a['diamonds']=max(0,int(diamonds))
            a['economy_schema_version']=3
            a['last_seen']=_now()
            self._save()
            return deepcopy(a)

    def _ensure_unique_public_id(self,player_id:str,current:str|None=None)->str:
        candidate=(current or '').strip().upper()
        if not re.fullmatch(r'OX-\d{6}',candidate):
            candidate=_public_id(player_id)
        # O(1) dizin: eskiden her get() çağrısında tüm hesaplar taranıyordu
        # (10 bin hesapta her durum sorgusu 40 bin döngü demekti).
        accounts=self._data.get('accounts',{})
        idx=self.__dict__.get('_public_index')
        if idx is None or self.__dict__.get('_public_index_src') is not accounts:
            idx={}
            for pid,x in accounts.items():
                p_=str(x.get('public_id') or '').upper()
                if p_ and p_ not in idx:idx[p_]=pid
            self._public_index=idx;self._public_index_src=accounts
        owner=idx.get(candidate)
        if owner is None or owner==player_id or owner not in accounts or str(accounts[owner].get('public_id') or '').upper()!=candidate:
            idx[candidate]=player_id
            return candidate
        value=int(candidate.split('-')[-1])
        for step in range(1,900000):
            nxt=100000+((value-100000+step)%900000)
            probe=f'OX-{nxt:06d}'
            o=idx.get(probe)
            if o is None or o not in accounts or str(accounts[o].get('public_id') or '').upper()!=probe:
                idx[probe]=player_id
                return probe
        raise RuntimeError('public_id_space_exhausted')

    def _normalize(self,a:dict):
        base=_base_account(a.get('id','unknown'),a.get('name','Oyuncu'),a.get('email'),a.get('avatar_url'),bool(a.get('is_guest',False)))
        for k,v in base.items():
            if k not in a:a[k]=deepcopy(v)
        for k,v in base['stats'].items():a['stats'].setdefault(k,v)
        a['public_id']=self._ensure_unique_public_id(str(a.get('id') or ''),a.get('public_id'))
        self._reset_missions_if_needed(a)
        league=a.setdefault('league',deepcopy(base['league']))
        if league.get('week')!=_week_key():
            league.update({'week':_week_key(),'points':0,'tier':'Bronz'})
        league['tier']=_league_tier(int(league.get('points',0)))
        season=a.setdefault('season',deepcopy(base['season']))
        if season.get('id')!=SEASON_ID:season.update({'id':SEASON_ID,'points':0,'claimed':[]})
        a['level']=_level_for_xp(a.get('xp',0))

    def get(self,player_id:str)->dict|None:
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return None
            self._normalize(a)
            # Performans: her durum sorgusunda tüm hesap veritabanını yazma.
            # Bir hesap bu süreçte ilk kez normalize edildiğinde bir kez kaydet;
            # sonraki değişiklikler zaten kendi işlemleriyle kaydedilir.
            seen=self.__dict__.setdefault('_normalized_ids',set())
            if player_id not in seen:
                seen.add(player_id);self._save()
            return deepcopy(a)

    def table_view(self,player_id:str)->dict|None:
        """Masa durumu için hafif, kopyasız okuma (normalize/deepcopy yok).
        Her durum sorgusunda 4 oyuncu için tam hesap kopyalamak kilidi tıkıyordu."""
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return None
            vip=a.get('vip') or {};stats=a.get('stats') or {};league=a.get('league') or {}
            return {
                'avatar_url':a.get('avatar_url'),'level':a.get('level',1),'chips':a.get('chips',0),
                'vip':{'level':vip.get('level',0),'badge':vip.get('badge'),'name_color':vip.get('name_color')},
                'equipped':_owned_equipped(a),
                'stats':{k:stats.get(k,0) for k in ('games','wins','losses','best_streak','current_streak')},
                'league':{'city':league.get('city','Denizli'),'tier':league.get('tier','Bronz')},
                'mode_leagues':{k:{'tier':v.get('tier','Bronz'),'points':int(v.get('points',0) or 0)} for k,v in (a.get('mode_leagues') or {}).items()},
                'gifts_received':list((a.get('gifts_received') or [])[:8]),
                'gift_badges':gift_badges(a),
                'elite':int((a.get('elite_member') or {}).get('until',0) or 0)>_now(),
                'pet':_table_pet(a),
            }

    def public(self,player_id:str)->dict|None:
        a=self.get(player_id)
        if not a:return None
        return {
            'id':a['id'],'public_id':a.get('public_id') or _public_id(a['id']),'is_guest':bool(a.get('is_guest',False)),'name':a['name'],'avatar_url':a.get('avatar_url'),'level':a['level'],'xp':a['xp'],
            'stats':a['stats'],'stats_by_mode':deepcopy(a.get('stats_by_mode',{})),'achievements':a['achievements'][-8:],
            'league':deepcopy(a.get('league',{})),'mode_leagues':deepcopy(a.get('mode_leagues',{})),'club_id':a.get('club_id'),'last_seen':float(a.get('last_seen',0) or 0),
            'gifts_received':deepcopy([x for x in a.get('gifts_received',[]) if bool(x.get('persistent',False))][:12]),
            'gift_badges':gift_badges(a),
            # Her yerden açılan profil kartı için (masa kartıyla aynı bilgiler).
            'chips':int(a.get('chips',0) or 0),'vip_level':int((a.get('vip') or {}).get('level',0) or 0),
            'name_color':str((a.get('vip') or {}).get('name_color') or ''),'elite':bool(a.get('elite')),
            'profile_frame':str((a.get('equipped') or {}).get('frame') or ''),'loadout':dict(a.get('equipped') or {}),
            'online':_now()-float(PRESENCE.get(player_id,0) or 0)<90,
        }

    def touch_presence(self,player_id:str)->None:
        # Gerçek çevrimiçi bilgisi yalnızca oyuncunun kendi istemcisinden gelen
        # nabızla güncellenir. `ensure()` arkadaş aramasında gölge hesap
        # açarken de last_seen yazdığı için eskiden herkes "aktif" görünüyordu.
        PRESENCE[player_id]=_now()
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return
            a['last_seen']=_now()
            # Presence heartbeats are intentionally not fsynced every second;
            # the in-memory value is enough for live friend cards and the next
            # normal account mutation persists it.

    def update_profile(self,player_id:str,*,name:str|None=None,avatar_url:str|None=None)->dict:
        with self._lock:
            a=self._data['accounts'][player_id]
            if name:
                got=self.claim_name(player_id,name)
                if not got['ok']:raise ValueError(got['code'])
            if avatar_url is not None:a['avatar_url']=avatar_url
            self._save();return deepcopy(a)

    def record_activity(self,kind:str,player_id:str|None,message:str,meta:dict|None=None)->dict:
        with self._lock:
            name='OkeyX'
            public_id=None
            if player_id and player_id in self._data.get('accounts',{}):
                a=self._data['accounts'][player_id];name=str(a.get('name') or 'Oyuncu')[:24];public_id=a.get('public_id') or _public_id(player_id)
            row={'id':uuid.uuid4().hex[:12],'kind':(kind or 'info')[:24],'player_id':player_id,'public_id':public_id,'name':name,'message':(message or '')[:120],'meta':deepcopy(meta or {}),'created_at':_now()}
            feed=self._data.setdefault('activity',[]);feed.insert(0,row);self._data['activity']=feed[:80]
            self._save();return deepcopy(row)

    def activity_feed(self,limit:int=20)->list[dict]:
        with self._lock:
            return deepcopy(self._data.setdefault('activity',[])[:max(1,min(int(limit),40))])

    def add_notification(self,player_id:str,title:str,message:str,kind:str='info',data:dict|None=None)->dict:
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return {}
            n={'id':uuid.uuid4().hex[:12],'title':title,'message':message,'kind':kind,'data':dict(data or {}),'read':False,'created_at':_now()}
            dedupe=str((data or {}).get('dedupe') or '')
            if dedupe:
                for old in a.get('notifications') or []:
                    if old.get('kind')==kind and str((old.get('data') or {}).get('dedupe') or '')==dedupe and not old.get('read'):
                        return deepcopy(old)
            # Aynı kişiden art arda gelen hediye/transfer: yeni satır açma, sayacı artır.
            group=str((data or {}).get('group') or '')
            if group:
                rows=a.get('notifications') or []
                for i,old in enumerate(rows):
                    od=old.get('data') or {}
                    if old.get('kind')==kind and str(od.get('group') or '')==group and not old.get('read') and _now()-int(old.get('created_at') or 0)<=NOTI_GROUP_WINDOW:
                        cnt=int(od.get('count') or 1)+1;prev_total=int(od.get('total') or od.get('amount') or 0)
                        od.update({k:v for k,v in (data or {}).items()});od['count']=cnt
                        old['data']=od;old['title']=title;old['created_at']=_now()
                        if 'amount' in (data or {}):od['total']=prev_total+int((data or {}).get('amount') or 0)
                        tpl=str(od.get('group_msg') or '')
                        old['message']=tpl.format(count=cnt,total=f"{int(od.get('total') or 0):,}".replace(',','.')) if tpl else f"{message} • Toplam {cnt} kez"
                        rows.insert(0,rows.pop(i));self._save();out=deepcopy(old)
                        try:
                            from app.services import live_hub
                            live_hub.publish(player_id,{'type':'notification','notification':out})
                        except Exception:pass
                        return out  # telefona ikinci kez çalmaz
            a['notifications'].insert(0,n);a['notifications']=a['notifications'][:80]
            self._save();out=deepcopy(n)
        # Uygulama açıksa bildirim canlı hattan anında gider (davetler dahil).
        try:
            from app.services import live_hub
            live_hub.publish(player_id,{'type':'notification','notification':out})
        except Exception:
            pass
        hook=getattr(self,'push_hook',None)
        if hook and kind in PUSH_KINDS:
            # Ağ çağrısı kilit dışında ve arka planda: oyun akışı push yüzünden yavaşlamaz.
            threading.Thread(target=self._safe_push,args=(hook,player_id,title,message,kind,{**(data or {}),'nid':out.get('id','')}),daemon=True).start()
        return out

    @staticmethod
    def _safe_push(hook,player_id,title,message,kind,data):
        try:hook(player_id,title,message,{'kind':kind,**{k:str(v) for k,v in data.items()}})
        except Exception:pass

    def set_notification_prefs(self,player_id:str,prefs:dict)->dict:
        with self._lock:
            a=self._data['accounts'][player_id];cur=a.setdefault('notification_prefs',{})
            for k in ('push','friend','invite','daily','event','friend_table','gift','reward','quiet','dnd'):
                if k in prefs:cur[k]=bool(prefs[k])
            if str(prefs.get('gift_shield') or '') in ('all','friends','off'):cur['gift_shield']=str(prefs['gift_shield'])
            # İstemci iki anahtarla da ayarlayabilir: hediye al (aç/kapa) ve yalnız arkadaşlardan.
            if 'gifts_on' in prefs or 'gift_friends_only' in prefs:
                on=bool(prefs.get('gifts_on',cur.get('gift_shield','all')!='off'))
                fo=bool(prefs.get('gift_friends_only',cur.get('gift_shield')=='friends'))
                cur['gift_shield']='off' if not on else ('friends' if fo else 'all')
                cur['gifts_on']=on;cur['gift_friends_only']=fo
            self._save();return dict(cur)

    def mark_notification_read(self,player_id:str,nid:str)->bool:
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return False
            for n in a.get('notifications') or []:
                if n.get('id')==nid:
                    if not n.get('read'):
                        n['read']=True
                        try:
                            from app.services import broadcasts as _bc
                            _bc.mark_opened(self,n.get('data'))
                        except Exception:pass
                        self._save()
                    return True
            return False

    def delete_notification(self,player_id:str,nid:str)->bool:
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return False
            rows=a.get('notifications') or [];keep=[n for n in rows if n.get('id')!=nid]
            if len(keep)==len(rows):return False
            a['notifications']=keep;self._save();return True

    def clear_notifications(self,player_id:str,*,only_read:bool=False)->int:
        """Zili temizler. Bekleyen arkadaşlık isteği kaybolmasın diye o tür okunmamışsa kalır."""
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return 0
            rows=a.get('notifications') or []
            keep=[n for n in rows if (only_read and not n.get('read')) or (n.get('kind')=='friend_request' and not n.get('read') and (n.get('data') or {}).get('from_id') in (a.get('friend_requests') or []))]
            removed=len(rows)-len(keep);a['notifications']=keep;self._save();return removed

    def mark_notifications_read(self,player_id:str)->int:
        with self._lock:
            a=self._data['accounts'][player_id];count=0
            for n in a['notifications']:
                if not n.get('read'):n['read']=True;count+=1
            self._save();return count

    def debit(self,player_id:str,amount:int,reason:str='',*,notify:bool=True,ignore_lock:bool=False)->bool:
        amount=max(0,int(amount))
        with self._lock:
            a=self._data['accounts'][player_id]
            if (a['chips'] if ignore_lock else spendable_chips(a))<amount:return False
            a['chips']-=amount;a['stats']['chips_spent']+=amount
            self._save();return True

    def debit_upto(self,player_id:str,amount:int,reason:str='')->int:
        """Bakiyede olan kadarını (en fazla amount) atomik düşer; düşülen tutarı döner."""
        amount=max(0,int(amount))
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return 0
            take=min(amount,max(0,int(a.get('chips',0) or 0)))
            if take:
                a['chips']=int(a['chips'])-take;a['stats']['chips_spent']=int(a['stats'].get('chips_spent',0))+take
                self._save()
            return take

    def lock_match_chips(self,player_id:str,key:str,amount:int)->None:
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return
            locks=a.setdefault('match_locks',{})
            now=_now()
            for k in [k for k,v in locks.items() if not isinstance(v,dict) or int(v.get('until',0) or 0)<=now]:locks.pop(k,None)
            locks[key]={'amount':max(0,int(amount)),'until':now+MATCH_LOCK_TTL_S}
            self._save()

    def unlock_match_chips(self,player_id:str,key:str)->None:
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a or key not in (a.get('match_locks') or {}):return
            a['match_locks'].pop(key,None)
            self._save()

    # ── Şüpheli ikili takibi: aynı iki gerçek oyuncu sık sık aynı masada
    # oynayıp altın hep aynı yöne akıyorsa personel listesine düşer.
    PAIR_MIN_MATCHES=6
    PAIR_ONE_SIDED=0.8

    def record_pair_results(self,rows:list[dict])->None:
        """rows: [{'pid','delta','rank'}] — bir maçtaki gerçek oyuncular."""
        rows=[r for r in rows if r.get('pid') and self._data['accounts'].get(r['pid'])]
        if len(rows)<2:return
        with self._lock:
            stats=self._data.setdefault('pair_stats',{})
            now=_now()
            for i in range(len(rows)):
                for j in range(i+1,len(rows)):
                    x,y=sorted([rows[i],rows[j]],key=lambda r:str(r['pid']))
                    key=f"{x['pid']}|{y['pid']}"
                    st=stats.setdefault(key,{'a':x['pid'],'b':y['pid'],'matches':0,'a_above':0,'a_net':0,'b_net':0,'first':now})
                    st['matches']+=1
                    if int(x.get('rank',9))<int(y.get('rank',9)):st['a_above']+=1
                    st['a_net']+=int(x.get('delta',0));st['b_net']+=int(y.get('delta',0))
                    st['last']=now
            if len(stats)>20000:
                for k in sorted(stats,key=lambda k:stats[k].get('last',0))[:4000]:stats.pop(k,None)
            self._save()

    def suspicious_pairs(self,limit:int=100)->list[dict]:
        with self._lock:
            out=[]
            accounts=self._data['accounts']
            for st in (self._data.get('pair_stats') or {}).values():
                n=int(st.get('matches',0))
                if n<self.PAIR_MIN_MATCHES:continue
                ratio=int(st.get('a_above',0))/n
                one_sided=max(ratio,1-ratio)
                gainer,loser=(st['a'],st['b']) if ratio>=.5 else (st['b'],st['a'])
                flow=abs(int(st.get('a_net',0))-int(st.get('b_net',0)))//2
                a,b=accounts.get(gainer) or {},accounts.get(loser) or {}
                shared=bool(set(a.get('device_ids') or [])&set(b.get('device_ids') or []))
                if one_sided<self.PAIR_ONE_SIDED and not shared:continue
                out.append({'gainer':gainer,'gainer_name':a.get('name'),'loser':loser,'loser_name':b.get('name'),
                            'matches':n,'one_sided_pct':int(round(one_sided*100)),'flow':flow,'shared_device':shared,
                            'friends':loser in (a.get('friends') or []),'last':st.get('last')})
            out.sort(key=lambda r:(not r['shared_device'],-r['one_sided_pct']*r['matches'],-r['flow']))
            return out[:max(1,min(500,int(limit)))]

    def mark_emulator(self,player_id:str)->None:
        """Emülatörden açılan hesap (otomatik ekran turu / test): yönetim
        panelinde toplu temizlik için işaretlenir; oyunu etkilemez."""
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if a and not a.get('emulator'):
                a['emulator']=True;self._save()

    def record_integrity(self,player_id:str,verdict:dict)->None:
        """Play Integrity sonucu (yumuşak mod): yalnız kayıt + risk bayrağı."""
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return
            sec=a.setdefault('security',{'risk_flags':[],'device_account_count':1})
            sec['integrity']=dict(verdict)
            flags=set(sec.get('risk_flags') or [])
            for f in ('integrity_device_failed','integrity_app_tampered','integrity_request_mismatch'):flags.discard(f)
            flags.update(verdict.get('flags') or [])
            sec['risk_flags']=sorted(flags)
            self._save()

    def integrity_flagged(self,limit:int=100)->list[dict]:
        with self._lock:
            out=[]
            for pid,a in self._data['accounts'].items():
                integ=((a.get('security') or {}).get('integrity') or {})
                if integ.get('flags'):
                    out.append({'id':pid,'name':a.get('name'),'flags':integ['flags'],'device':integ.get('device'),'at':integ.get('at')})
            out.sort(key=lambda r:-(r.get('at') or 0))
            return out[:limit]

    def multi_account_devices(self,limit:int=100)->list[dict]:
        with self._lock:
            out=[]
            for device,pids in (self._data.get('device_accounts') or {}).items():
                if len(pids)<3:continue
                out.append({'device':str(device)[:10]+'…','accounts':[{'id':p,'name':(self._data['accounts'].get(p) or {}).get('name')} for p in pids]})
            out.sort(key=lambda r:-len(r['accounts']))
            return out[:limit]

    def claim_once(self,namespace:str,key:str)->bool:
        """Kalıcı tek seferlik anahtar: aynı maç hesaplaşması / ödül ikinci kez
        uygulanamaz (sunucu yeniden başlasa ve oda görüntüsü eski olsa bile)."""
        with self._lock:
            bucket=self._data.setdefault('once_keys',{}).setdefault(namespace,{})
            if key in bucket:return False
            bucket[key]=int(_now())
            if len(bucket)>6000:
                for k in sorted(bucket,key=bucket.get)[:1000]:bucket.pop(k,None)
            self._save();return True

    def credit(self,player_id:str,amount:int,reason:str='',*,notify:bool=True)->int:
        """Altın ekler; bakiye tavanı (CHIPS_CAP) aşılmaz. GERÇEKTE eklenen
        tutarı döndürür (tavana yakın hesapta istenenden az olabilir), böylece
        maç kaydı cüzdandaki gerçek değişimi yazar."""
        amount=max(0,int(amount))
        with self._lock:
            a=self._data['accounts'][player_id]
            room=max(0,CHIPS_CAP-int(a.get('chips',0) or 0))
            amount=min(amount,room)
            a['chips']+=amount;a['stats']['chips_won']+=amount
            self._save()
            return amount

    def transfer_coins(self,from_id:str,to_id:str,amount:int)->dict:
        """Server-authoritative friend-to-friend chip transfer.

        No daily or per-transfer cap: a player may send any positive whole
        amount up to their available balance. Friendship, balance and both
        wallet mutations are checked atomically under the same lock.
        """
        amount=int(amount or 0)
        if from_id==to_id:return {'ok':False,'code':'cannot_transfer_self'}
        if amount<TRANSFER_MIN:return {'ok':False,'code':'transfer_minimum','minimum':TRANSFER_MIN}
        # 20.11.24: tutar serbest, günlük sınır yok (kullanıcı kararı). Bunun yerine
        # kötüye kullanım önlemleri: arkadaşlık şartı, bakiye kontrolü tek kilit
        # altında, aynı cihazdaki hesaplar arası transfer engeli, kısa sürede çok
        # sayıda gönderim engeli, büyük tutarlarda yetkili incelemesi ve kayıt.
        with self._lock:
            sender=self._data.get('accounts',{}).get(from_id)
            receiver=self._data.get('accounts',{}).get(to_id)
            if not sender or not receiver:return {'ok':False,'code':'user_not_found'}
            self._normalize(sender);self._normalize(receiver)
            if to_id not in sender.get('friends',[]) or from_id not in receiver.get('friends',[]):
                return {'ok':False,'code':'friends_only'}
            today=_day_key()
            st=sender.setdefault('coin_transfers',{'day':today,'sent_today':0,'received_today':0,'history':[]})
            rt=receiver.setdefault('coin_transfers',{'day':today,'sent_today':0,'received_today':0,'history':[]})
            if st.get('day')!=today:st.update({'day':today,'sent_today':0,'received_today':0})
            if rt.get('day')!=today:rt.update({'day':today,'sent_today':0,'received_today':0})
            already=int(st.get('sent_today',0) or 0)
            shared=set(sender.get('device_ids') or [])&set(receiver.get('device_ids') or [])
            if shared:return {'ok':False,'code':'transfer_same_device'}
            now_t=time.time()
            burst=[t for t in (st.get('recent_sends') or []) if now_t-float(t)<TRANSFER_BURST[1]]
            if len(burst)>=TRANSFER_BURST[0]:return {'ok':False,'code':'transfer_too_frequent','retry_after':int(TRANSFER_BURST[1]-(now_t-float(burst[0])))+1}
            if int(sender.get('chips',0) or 0)<amount:return {'ok':False,'code':'insufficient_balance'}
            if spendable_chips(sender)<amount:return {'ok':False,'code':'chips_locked_in_match','spendable':spendable_chips(sender)}
            if int(receiver.get('chips',0) or 0)+amount>CHIPS_CAP:return {'ok':False,'code':'receiver_balance_cap'}
            burst.append(now_t);st['recent_sends']=burst[-TRANSFER_BURST[0]:]
            sender['chips']=int(sender.get('chips',0))-amount
            receiver['chips']=int(receiver.get('chips',0))+amount
            sender.setdefault('stats',{})['chips_spent']=int(sender.get('stats',{}).get('chips_spent',0))+amount
            receiver.setdefault('stats',{})['chips_won']=int(receiver.get('stats',{}).get('chips_won',0))+amount
            st['sent_today']=int(st.get('sent_today',0) or 0)+amount
            rt['received_today']=int(rt.get('received_today',0) or 0)+amount
            transfer_id=uuid.uuid4().hex[:12]
            created=_now()
            review=amount>=TRANSFER_REVIEW_AT
            log=self._data.setdefault('transfer_log',[])
            log.append({'id':transfer_id,'from':from_id,'to':to_id,'amount':amount,'at':created,'review':review,
                        'from_name':sender.get('name'),'to_name':receiver.get('name')})
            if len(log)>5000:del log[:len(log)-5000]
            sent_row={'id':transfer_id,'direction':'sent','other_id':to_id,'other_name':receiver.get('name','Oyuncu'),'amount':amount,'created_at':created}
            recv_row={'id':transfer_id,'direction':'received','other_id':from_id,'other_name':sender.get('name','Oyuncu'),'amount':amount,'created_at':created}
            st.setdefault('history',[]).insert(0,sent_row);st['history']=st['history'][:40]
            rt.setdefault('history',[]).insert(0,recv_row);rt['history']=rt['history'][:40]
            self._save()
            # Canlı hat + telefon bildirimi ortak yoldan; aynı kişiden art arda gelen transferler toplanır.
            self.add_notification(to_id,'Altın geldi 🪙',f'{sender.get("name","Arkadaşın")} sana {amount:,} altın gönderdi.'.replace(',', '.'),
                                  'social_transfer',{'from_id':from_id,'amount':amount,'total':amount,'transfer_id':transfer_id,'group':f'transfer:{from_id}',
                                   'group_msg':f'{sender.get("name","Arkadaşın")} sana toplam {{total}} altın gönderdi ({{count}} kez).'})
            return {
                'ok':True,'transfer_id':transfer_id,'amount':amount,
                'sender_chips':sender['chips'],'receiver_chips':receiver['chips'],
                'sent_today':st['sent_today'],'review':review,
            }

    def add_xp(self,player_id:str,amount:int,reason:str='')->dict:
        amount=max(0,int(amount))
        with self._lock:
            a=self._data['accounts'][player_id]
            old=a['level'];a['xp']+=amount;a['stats']['total_xp_earned']+=amount;a['level']=_level_for_xp(a['xp'])
            leveled=a['level']>old
            if leveled:self.add_notification(player_id,'Seviye atladın!',f'Seviye {a["level"]} oldun.','level')
            self._save()
            return {'xp':a['xp'],'level':a['level'],'leveled_up':leveled}

    def set_last_match(self,player_id:str,record:dict)->None:
        """Oyuncunun son maç sonucu: masadan ayrılan / yerine bot oynayan oyuncu
        lobiye dönünce ne kazandığını ya da kaybettiğini görsün."""
        if not player_id:return
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return
            a['last_match']=dict(record)
            self._save()

    def claim_daily(self,player_id:str)->dict:
        with self._lock:
            a=self._data['accounts'][player_id]
            today=_day_key()
            if a['daily'].get('last_claim_day')==today:
                return {'ok':False,'code':'already_claimed','account':deepcopy(a)}
            # consecutive if claimed yesterday
            yesterday=_day_key(_now()-86400)
            if a['daily'].get('last_claim_day')==yesterday:
                streak=(int(a['daily'].get('streak',0))%7)+1
            else:
                streak=1
            reward=DAILY_REWARDS[streak-1]
            a['daily']={'last_claim_day':today,'streak':streak,'last_claim_at':_now()}
            a['chips']+=reward;a['stats']['chips_won']+=reward
            self._save()
            return {'ok':True,'reward':reward,'streak':streak,'account':deepcopy(a)}

    def _reset_missions_if_needed(self,a:dict):
        ms=a.setdefault('mission_state',{})
        day=_day_key();week=_week_key()
        if ms.get('day')!=day:
            ms['day']=day;ms['daily']={}
        if ms.get('week')!=week:
            ms['week']=week;ms['weekly']={}
        ms.setdefault('daily',{});ms.setdefault('weekly',{})

    def _mission_view(self,a:dict,defs:list[dict],bucket:str)->list[dict]:
        self._reset_missions_if_needed(a)
        state=a['mission_state'][bucket]
        out=[]
        for d in defs:
            st=state.setdefault(d['id'],{'progress':0,'claimed':False})
            out.append({**d,'progress':min(int(st['progress']),d['target']),'claimed':bool(st['claimed']),'complete':int(st['progress'])>=d['target']})
        return out

    def missions(self,player_id:str)->dict:
        with self._lock:
            a=self._data['accounts'][player_id]
            out={'daily':self._mission_view(a,DAILY_MISSIONS,'daily'),'weekly':self._mission_view(a,WEEKLY_MISSIONS,'weekly')}
            self._save();return deepcopy(out)

    def _advance_metric(self,a:dict,metric:str,amount:int):
        self._reset_missions_if_needed(a)
        for defs,bucket in ((DAILY_MISSIONS,'daily'),(WEEKLY_MISSIONS,'weekly')):
            for d in defs:
                if d['metric']!=metric:continue
                st=a['mission_state'][bucket].setdefault(d['id'],{'progress':0,'claimed':False})
                st['progress']=int(st.get('progress',0))+amount

    def advance(self,player_id:str,metric:str,amount:int=1):
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return
            self._advance_metric(a,metric,amount);self._save()

    def claim_mission(self,player_id:str,mission_id:str)->dict:
        with self._lock:
            a=self._data['accounts'][player_id];self._reset_missions_if_needed(a)
            pair=None
            for defs,bucket in ((DAILY_MISSIONS,'daily'),(WEEKLY_MISSIONS,'weekly')):
                d=next((x for x in defs if x['id']==mission_id),None)
                if d:pair=(d,bucket);break
            if not pair:return {'ok':False,'code':'mission_not_found'}
            d,bucket=pair;st=a['mission_state'][bucket].setdefault(mission_id,{'progress':0,'claimed':False})
            if st.get('claimed'):return {'ok':False,'code':'already_claimed'}
            if int(st.get('progress',0))<d['target']:return {'ok':False,'code':'not_complete'}
            st['claimed']=True
            a['chips']+=d['reward_chips'];a['stats']['chips_won']+=d['reward_chips']
            a['xp']+=d['reward_xp'];a['stats']['total_xp_earned']+=d['reward_xp'];a['level']=_level_for_xp(a['xp'])
            self._save()
            return {'ok':True,'reward_chips':d['reward_chips'],'reward_xp':d['reward_xp'],'account':deepcopy(a)}

    def add_recent_players(self,player_id:str,others:list[dict]):
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return
            current=[x for x in a['recent_players'] if x.get('id') not in {o.get('id') for o in others}]
            stamp=_now()
            a['recent_players']=[{'id':o['id'],'name':o['name'],'played_at':stamp} for o in others if o.get('id') and o['id']!=player_id]+current
            a['recent_players']=a['recent_players'][:30]
            self._save()

    def request_friend(self,from_id:str,to_id:str)->dict:
        if from_id==to_id:return {'ok':False,'code':'cannot_friend_self'}
        with self._lock:
            a=self._data['accounts'].get(from_id);b=self._data['accounts'].get(to_id)
            if not a or not b:return {'ok':False,'code':'user_not_found'}
            if to_id in a.get('blocked',[]) or from_id in b.get('blocked',[]):return {'ok':False,'code':'relationship_blocked'}
            if to_id in a['friends']:return {'ok':False,'code':'already_friends'}
            if to_id in a.get('friend_requests',[]):return self.accept_friend(from_id,to_id)
            if from_id in b['friend_requests']:
                return {'ok':True,'code':'already_requested'}
            b['friend_requests'].append(from_id)
            if to_id not in a['sent_friend_requests']:a['sent_friend_requests'].append(to_id)
            self.add_notification(to_id,'Arkadaşlık isteği',f'{a["name"]} seni arkadaş olarak eklemek istiyor.','friend_request',{'from_id':from_id,'dedupe':f'friend_request:{from_id}'})
            self._save();return {'ok':True}

    def accept_friend(self,player_id:str,from_id:str)->dict:
        with self._lock:
            a=self._data['accounts'].get(player_id);b=self._data['accounts'].get(from_id)
            if not a or not b:return {'ok':False,'code':'user_not_found'}
            if from_id not in a['friend_requests']:return {'ok':False,'code':'request_not_found'}
            a['friend_requests']=[x for x in a['friend_requests'] if x!=from_id]
            b['sent_friend_requests']=[x for x in b['sent_friend_requests'] if x!=player_id]
            if from_id not in a['friends']:a['friends'].append(from_id)
            if player_id not in b['friends']:b['friends'].append(player_id)
            self._settle_request_noti(a,from_id)
            self.add_notification(from_id,'Arkadaşlık kabul edildi',f'{a["name"]} artık arkadaşın.','friend')
            self._save();return {'ok':True}

    def decline_friend(self,player_id:str,from_id:str)->dict:
        with self._lock:
            a=self._data['accounts'].get(player_id);b=self._data['accounts'].get(from_id)
            if not a or not b:return {'ok':False,'code':'user_not_found'}
            a['friend_requests']=[x for x in a.get('friend_requests',[]) if x!=from_id];b['sent_friend_requests']=[x for x in b.get('sent_friend_requests',[]) if x!=player_id];self._settle_request_noti(a,from_id);self._save();return {'ok':True}

    @staticmethod
    def _settle_request_noti(a:dict,from_id:str)->None:
        """Cevaplanan isteğin zil satırı okundu olur; bekleyen buton olarak kalmaz."""
        for n in a.get('notifications') or []:
            if n.get('kind')=='friend_request' and (n.get('data') or {}).get('from_id')==from_id:n['read']=True;n.setdefault('data',{})['settled']=True
    def cancel_friend_request(self,player_id:str,to_id:str)->dict:
        with self._lock:
            a=self._data['accounts'].get(player_id);b=self._data['accounts'].get(to_id)
            if not a or not b:return {'ok':False,'code':'user_not_found'}
            a['sent_friend_requests']=[x for x in a.get('sent_friend_requests',[]) if x!=to_id];b['friend_requests']=[x for x in b.get('friend_requests',[]) if x!=player_id];self._save();return {'ok':True}
    def remove_friend(self,player_id:str,target_id:str)->dict:
        with self._lock:
            a=self._data['accounts'].get(player_id);b=self._data['accounts'].get(target_id)
            if not a or not b:return {'ok':False,'code':'user_not_found'}
            a['friends']=[x for x in a.get('friends',[]) if x!=target_id];b['friends']=[x for x in b.get('friends',[]) if x!=player_id];self._save();return {'ok':True}

    def friends_view(self,player_id:str)->dict:
        with self._lock:
            a=self._data['accounts'][player_id]
            friends=[self.public(fid) for fid in a['friends']]
            req=[self.public(fid) for fid in a['friend_requests']]
            return {'friends':[x for x in friends if x],'requests':[x for x in req if x],'sent_requests':list(a.get('sent_friend_requests',[])),'recent_players':deepcopy(a['recent_players'])}

    def send_gift(self,from_id:str,to_id:str,gift_type:str,request_id:str|None=None,notify:bool=True)->dict:
        if gift_type not in GIFT_CATALOG:return {'ok':False,'code':'gift_not_found'}
        if from_id==to_id:return {'ok':False,'code':'cannot_gift_self'}
        with self._lock:
            a=self._data['accounts'].get(from_id);b=self._data['accounts'].get(to_id)
            if not a or not b:return {'ok':False,'code':'user_not_found'}
            if to_id in a.get('blocked',[]) or from_id in b.get('blocked',[]):return {'ok':False,'code':'relationship_blocked'}
            # Hediye kalkanı her yerde geçerli (masa, profil, lobi): alıcı kapattıysa
            # ya da yalnız arkadaşlara açtıysa (madde 8).
            shield=str((b.get('notification_prefs') or {}).get('gift_shield') or 'all')
            if shield=='off' or (shield=='friends' and from_id not in (b.get('friends') or [])):return {'ok':False,'code':'gifts_off'}
            request_id=(request_id or '').strip()[:80]
            fingerprint=f'{to_id}:{gift_type}'
            requests=a.setdefault('gift_requests',{})
            if request_id and request_id in requests:
                cached=requests[request_id]
                if cached.get('fingerprint')!=fingerprint:return {'ok':False,'code':'idempotency_conflict'}
                return deepcopy(cached['result'])
            # Profilden hediye yağmuru olmasın: aynı kişiye en az 1,2 sn arayla,
            # dakikada en fazla 8 (masa içi hediyelerin kendi sınırı ayrıca var).
            if notify:
                now_t=time.time();log=a.setdefault('gift_pair_log',{})
                recent=[t for t in log.get(to_id,[]) if now_t-float(t)<60]
                if (recent and now_t-float(recent[-1])<1.2) or len(recent)>=8:return {'ok':False,'code':'gift_too_fast'}
                log[to_id]=recent+[now_t]
                if len(log)>50:
                    for k in list(log)[:-40]:log.pop(k,None)
            gift=GIFT_CATALOG[gift_type]
            item={'id':uuid.uuid4().hex[:10],'from_id':from_id,'from_name':a['name'],'gift_type':gift_type,'name':gift['name'],'emoji':gift.get('emoji','🎁'),'cost':0,'persistent':bool(gift.get('persistent',False)),'created_at':_now()}
            b.setdefault('gifts_received',[]).insert(0,item);b['gifts_received']=b['gifts_received'][:80]
            mode=gift_mode(gift_type);item['mode']=mode
            disp=b.setdefault('gift_display',{'permanent':None,'temporary':[]})
            badge={'gift_type':gift_type,'emoji':item['emoji'],'name':item['name'],'from_name':a['name'],'at':item['created_at']}
            if mode=='permanent':
                disp['permanent']=badge  # yeni kalıcı hediye eskisinin yerine geçer
            else:
                secs=GIFT_TEMP_SECONDS['stick' if gift_type in GIFT_STICK else 'float']
                badge['expires_at']=item['created_at']+secs
                disp['temporary']=[x for x in (disp.get('temporary') or []) if float(x.get('expires_at',0) or 0)>item['created_at'] and x.get('gift_type')!=gift_type][-4:]+[badge]
            result={'ok':True,'gift':item,'cost':0,'wallet':{'coins':int(a.get('chips',0) or 0)}}
            if request_id:
                requests[request_id]={'fingerprint':fingerprint,'result':deepcopy(result)}
                # Tekrar-gönderim koruması yalnız yakın geçmiş için gerekir; sınırsız büyüyüp
                # hesabı (ve her senkronu) şişiriyordu. Son 60 istek tutulur.
                if len(requests)>60:
                    for old_key in list(requests)[:len(requests)-60]:requests.pop(old_key,None)
                if len(requests)>100:
                    for key in list(requests)[:-80]:requests.pop(key,None)
            # Masa içi hediyeler (domates, çay…) ekranda zaten oynar; telefona
            # bildirim yalnız profilden gönderilen hediyeler için düşer.
            if notify:self.add_notification(to_id,'Yeni hediye',f'{a["name"]} sana {gift["name"]} gönderdi.','gift_received',{'from_id':from_id,'gift_id':item['id'],'gift_type':gift_type,'group':f'gift:{from_id}','group_msg':f'{a["name"]} sana {{count}} hediye gönderdi. Son: {gift["name"]}'})
            self._save();return result

    def record_round(self,player_id:str,*,opening_mode:str|None=None,winner:bool=False,okey_finish:bool=False,pair_finish:bool=False):
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return
            a['stats']['rounds']+=1
            self._advance_metric(a,'rounds',1)
            if opening_mode=='series':a['stats']['series_opens']+=1
            elif opening_mode=='pairs':a['stats']['pair_opens']+=1
            if winner and okey_finish:a['stats']['okey_finishes']+=1
            if winner and pair_finish:a['stats']['pair_finishes']+=1
            self._save()

    def settle_match(self,participants:list[dict],winner_id:str|None,pot:int,rounds:int,finish_meta:dict|None=None,xp_multiplier:float=1.0):
        """participants: [{'id','name'}]. Bot ids can be omitted by caller."""
        with self._lock:
            human_ids=[p['id'] for p in participants if p.get('id') in self._data['accounts']]
            for pid in human_ids:
                a=self._data['accounts'][pid]
                a['stats']['games']+=1
                self._advance_metric(a,'games',1)
                won=pid==winner_id or pid in set((finish_meta or {}).get('winner_ids',[]))
                if won:
                    a['stats']['wins']+=1;a['stats']['current_streak']+=1;a['stats']['best_streak']=max(a['stats']['best_streak'],a['stats']['current_streak'])
                    self._advance_metric(a,'wins',1)
                    a['salon_chips']=int(a.get('salon_chips',20000))+25000
                else:
                    a['stats']['losses']+=1;a['stats']['current_streak']=0
                    a['salon_chips']=int(a.get('salon_chips',20000))+7500
                try:
                    from .food import on_match as _food_on_match
                    _food_on_match(a,won,_now())
                except Exception:
                    pass
                try:
                    from .tournament import record_result
                    record_result(self,_week_key(),pid,a.get('name','Oyuncu'),won)
                except Exception:
                    pass
                xp_base=350 if won else 120
                elite_k=1.25 if int((a.get('elite_member') or {}).get('until',0) or 0)>_now() else 1.0
                xp=max(1,int(round(xp_base*max(1.0,min(5.0,float(xp_multiplier or 1.0)))*elite_k)))
                a['xp']+=xp;a['stats']['total_xp_earned']+=xp;a['level']=_level_for_xp(a['xp'])
                league=a.setdefault('league',{'week':_week_key(),'points':0,'city':'Denizli','tier':'Bronz'})
                if league.get('week')!=_week_key():league.update({'week':_week_key(),'points':0,'tier':'Bronz'})
                league['points']=int(league.get('points',0))+(30 if won else 8);league['tier']=_league_tier(league['points'])
                # Klasik Okey ve 101 Okey için AYRI lig: yalnız doğrulanmış
                # rekabetçi maçlar (en az 2 gerçek oyuncu, bot/özel masa değil).
                if (finish_meta or {}).get('ranked'):
                    mode='duz' if (finish_meta or {}).get('game_type')=='duz' else 'okey101'
                    ml=a.setdefault('mode_leagues',{}).setdefault(mode,{'week':_week_key(),'points':0,'tier':'Bronz','games':0,'wins':0,'season_points':0})
                    if ml.get('week')!=_week_key():ml.update({'week':_week_key(),'points':0,'tier':'Bronz'})
                    gain=30 if won else 8
                    ml['points']=int(ml.get('points',0))+gain;ml['season_points']=int(ml.get('season_points',0))+gain
                    ml['games']=int(ml.get('games',0))+1;ml['wins']=int(ml.get('wins',0))+(1 if won else 0)
                    ml['tier']=_league_tier(ml['points'])
                monthly=a.setdefault('monthly',{'month':_month_key(),'points':0})
                if monthly.get('month')!=_month_key():monthly.update({'month':_month_key(),'points':0})
                monthly['points']=int(monthly.get('points',0))+(30 if won else 8)
                mode_key=f"{(finish_meta or {}).get('game_type','okey101')}:{(finish_meta or {}).get('variant','non_fold')}"+(':turbo' if (finish_meta or {}).get('turbo') else '')
                ms=a.setdefault('stats_by_mode',{}).setdefault(mode_key,{'games':0,'wins':0,'best_streak':0,'streak':0})
                ms['games']+=1
                if won:ms['wins']+=1;ms['streak']+=1;ms['best_streak']=max(ms['best_streak'],ms['streak'])
                else:ms['streak']=0
                season=a.setdefault('season',{'id':SEASON_ID,'points':0,'claimed':[]})
                if season.get('id')!=SEASON_ID:season.update({'id':SEASON_ID,'points':0,'claimed':[]})
                season_delta=3 if won else 1
                season['points']=int(season.get('points',0))+season_delta
                club_id=a.get('club_id')
                if club_id and club_id in self._data.setdefault('clubs',{}):
                    club=self._data['clubs'][club_id]
                    club['season_points']=int(club.get('season_points',0))+season_delta
                    # Haftalık kulüp sezonu: üyelerin bu haftaki maçları kulübe puan yazar.
                    wk=club.setdefault('week_stats',{})
                    if wk.get('week')!=_week_key():wk.clear();wk.update({'week':_week_key(),'games':0,'wins':0,'points':0,'members':{}})
                    wk['games']=int(wk.get('games',0))+1;wk['wins']=int(wk.get('wins',0))+(1 if won else 0)
                    wk['points']=int(wk.get('points',0))+(10 if won else 3)
                    mm=wk.setdefault('members',{});mm[pid]=int(mm.get(pid,0))+(10 if won else 3)
                if won:a.setdefault('chests',{'keys':1,'last_free_day':None,'opened':0})['keys']=min(9,int(a['chests'].get('keys',0))+1)
                hist={'id':uuid.uuid4().hex[:10],'created_at':_now(),'won':won,'rounds':rounds,'finish_meta':deepcopy(finish_meta or {}),'players':[{'id':p.get('id'),'name':p.get('name'),'seat':p.get('seat')} for p in participants]}
                a.setdefault('match_history',[]).insert(0,hist);a['match_history']=a['match_history'][:50]
                self._unlock_achievements(a)
            if winner_id in self._data['accounts'] and pot>0:
                w=self._data['accounts'][winner_id];w['chips']+=pot;w['stats']['chips_won']+=pot
                if pot>=50000:self.record_activity('match_win',winner_id,f'{w["name"]} masada {pot:,} altın kazandı'.replace(',', '.'),{'coins':pot})
            # Recent-player network.
            for pid in human_ids:
                self.add_recent_players(pid,[p for p in participants if p.get('id')!=pid and p.get('id') in self._data['accounts']])
            self._save()

    def _achievement_defs(self,a:dict):
        st=a.get('stats',{})
        return [
            ('first_game','İlk Masa','İlk oyununu tamamla',int(st.get('games',0)),1,1500),
            ('first_win','İlk Zafer','İlk oyununu kazan',int(st.get('wins',0)),1,2500),
            ('ten_games','Müdavim','10 oyun tamamla',int(st.get('games',0)),10,7500),
            ('five_wins','Kazanan','5 oyun kazan',int(st.get('wins',0)),5,9000),
            ('streak3','Seri 3','3 maçlık galibiyet serisi yap',int(st.get('best_streak',0)),3,12000),
            ('twenty_games','20 Masa','20 oyun tamamla',int(st.get('games',0)),20,15000),
            ('ten_wins','10 Zafer','10 oyun kazan',int(st.get('wins',0)),10,20000),
            ('okey_finish','Okeyle Bitir','Okey atarak bir el bitir',int(st.get('okey_finishes',0)),1,18000),
            ('pair_finish','Çift Ustası','Çiftten bitir',int(st.get('pair_finishes',0)),1,18000),
            ('series_10','Seri Ustası','10 kez seri aç',int(st.get('series_opens',0)),10,12500),
            ('pairs_10','Çiftçi','10 kez çift aç',int(st.get('pair_opens',0)),10,12500),
            ('fifty_games','Masa Veteranı','50 oyun tamamla',int(st.get('games',0)),50,50000),
        ]

    def _unlock_achievements(self,a:dict):
        existing={x['id'] for x in a.setdefault('achievements',[])}
        for aid,title,detail,progress,target,reward in self._achievement_defs(a):
            if progress>=target and aid not in existing:
                a['achievements'].append({'id':aid,'title':title,'detail':detail,'reward_chips':reward,'unlocked_at':_now()})
                existing.add(aid)
                self.add_notification(a['id'],'Başarım açıldı',f'{title} • {reward:,} altın ödülü hazır'.replace(',','.'),'achievement')

    def achievements_view(self,player_id:str)->list[dict]:
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return []
            self._unlock_achievements(a)
            unlocked={x.get('id'):x for x in a.setdefault('achievements',[])}
            claims=set(a.setdefault('achievement_claims',[]))
            out=[]
            for aid,title,detail,progress,target,reward in self._achievement_defs(a):
                out.append({'id':aid,'title':title,'detail':detail,'progress':min(progress,target),'target':target,'reward_chips':reward,'unlocked':aid in unlocked,'claimed':aid in claims,'claimable':aid in unlocked and aid not in claims})
            return out

    def claim_achievement(self,player_id:str,achievement_id:str)->dict:
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return {'ok':False,'code':'account_not_found'}
            self._unlock_achievements(a)
            item=next((x for x in self.achievements_view(player_id) if x['id']==achievement_id),None)
            if not item:return {'ok':False,'code':'achievement_not_found'}
            if not item['unlocked']:return {'ok':False,'code':'achievement_locked'}
            claims=a.setdefault('achievement_claims',[])
            if achievement_id in claims:return {'ok':False,'code':'achievement_claimed'}
            reward=int(item['reward_chips']);a['chips']+=reward;a['stats']['chips_won']+=reward;claims.append(achievement_id)
            self._save();return {'ok':True,'reward':reward,'chips':a['chips'],'achievement':item}

    def reward_config(self)->dict:
        """Panelde ve oyunda kullanılan GERÇEK içerik: hiç düzenlenmediyse
        varsayılan çark/sandık ödülleri döner (boş liste gösterilmez)."""
        with self._lock:
            cfg=deepcopy(self._data.setdefault('reward_config',{}))
        w=cfg.setdefault('wheel',{});w.setdefault('daily_limit',1)
        if not w.get('segments'):w['segments']=[{'reward':x,'weight':1} for x in WHEEL_REWARDS]
        c=cfg.setdefault('chest',{});c.setdefault('daily_limit',5)
        if not c.get('rewards'):c['rewards']=[{'reward':x,'weight':1} for x in CHEST_REWARDS]
        cfg['daily']={'rewards':list(DAILY_REWARDS)}  # günlük giriş takvimi (istemci gösterir)
        return cfg

    # Geri dönen oyuncu ödülü (madde 24C): miktarlar sahip onayıyla panelden
    # sahip onayıyla (20.12.2026) açık: 10+ gün 100K+5 elmas, 15+ gün 250K+10 elmas; 0 = kapalı.
    _ECONOMY_DEFAULTS={'commission_percent':15,'canak_percent':10,'welcome_chips':1_000_000,
                       'comeback_10_chips':100_000,'comeback_10_diamonds':5,'comeback_15_chips':250_000,'comeback_15_diamonds':10,'comeback_cooldown_days':30}

    def _maybe_comeback(self,player_id:str,a:dict)->dict|None:
        """Kilit içinde, last_seen güncellenmeden ÖNCE çağrılır. 10+ ve 15+ gün
        sonra dönen oyuncuya (miktar verildiyse) bir kez hoş geldin ödülü."""
        try:
            prev=float(a.get('last_seen') or 0)
            if prev<=0 or a.get('is_guest'):return None
            days=(_now()-prev)/86400
            if days<10:return None
            eco=self.economy();tier='15' if days>=15 else '10'
            chips=max(0,int(eco.get(f'comeback_{tier}_chips',0) or 0));dia=max(0,int(eco.get(f'comeback_{tier}_diamonds',0) or 0))
            if chips<=0 and dia<=0:return None
            cb=a.setdefault('comeback',{})
            if _now()-float(cb.get('last_at',0) or 0)<max(1,int(eco.get('comeback_cooldown_days',30) or 30))*86400:return None
            if int(a.get('chips',0) or 0)+chips>CHIPS_CAP:chips=max(0,CHIPS_CAP-int(a.get('chips',0) or 0))
            a['chips']=int(a.get('chips',0) or 0)+chips
            a['diamonds']=int(a.get('diamonds',0) or 0)+dia
            cb.update({'last_at':_now(),'tier':tier,'chips':chips,'diamonds':dia,'count':int(cb.get('count',0) or 0)+1})
            parts=[x for x in (f'{chips:,} altın'.replace(',','.') if chips else '',f'{dia} elmas' if dia else '') if x]
            self.add_notification(player_id,'Tekrar hoş geldin!',f"{int(days)} gün sonra döndün; hesabına {' ve '.join(parts)} eklendi.",'reward',{'comeback':tier,'dedupe':f'comeback:{int(_now()//86400)}'})
            return {'tier':tier,'chips':chips,'diamonds':dia}
        except Exception:
            return None
    def economy(self)->dict:
        cfg=self._data.setdefault('economy',{})
        return {k:cfg.get(k,v) for k,v in self._ECONOMY_DEFAULTS.items()}
    def update_economy(self,patch:dict)->dict:
        with self._lock:
            cfg=self._data.setdefault('economy',{})
            if 'commission_percent' in patch:cfg['commission_percent']=max(0,min(30,int(patch['commission_percent'])))
            if 'canak_percent' in patch:cfg['canak_percent']=max(0,min(50,int(patch['canak_percent'])))
            if 'welcome_chips' in patch:cfg['welcome_chips']=max(0,min(100_000_000,int(patch['welcome_chips'])))
            for k in ('comeback_10_chips','comeback_15_chips'):
                if k in patch:cfg[k]=max(0,min(100_000_000,int(patch[k])))
            for k in ('comeback_10_diamonds','comeback_15_diamonds'):
                if k in patch:cfg[k]=max(0,min(10_000,int(patch[k])))
            if 'comeback_cooldown_days' in patch:cfg['comeback_cooldown_days']=max(15,min(365,int(patch['comeback_cooldown_days'])))
            self._save();return self.economy()

    def update_reward_config(self,patch:dict)->dict:
        with self._lock:
            cfg=self._data.setdefault('reward_config',{})
            if 'wheel' in patch and isinstance(patch['wheel'],dict):
                w=cfg.setdefault('wheel',{}); w['daily_limit']=max(1,min(10,int(patch['wheel'].get('daily_limit',w.get('daily_limit',1)))))
                seg=patch['wheel'].get('segments')
                if isinstance(seg,list) and seg:
                    rows=[]
                    for x in seg[:12]:
                        if isinstance(x,dict):rows.append({'reward':max(0,min(2_000_000_000,int(x.get('reward',0)))),'weight':max(1,min(10000,int(x.get('weight',1))))})
                    if rows:w['segments']=rows
            if 'chest' in patch and isinstance(patch['chest'],dict):
                c=cfg.setdefault('chest',{}); c['daily_limit']=max(1,min(10,int(patch['chest'].get('daily_limit',c.get('daily_limit',5)))))
                rewards=patch['chest'].get('rewards')
                if isinstance(rewards,list) and rewards:
                    rows=[]
                    for x in rewards[:12]:
                        if isinstance(x,dict):rows.append({'reward':max(0,min(2_000_000_000,int(x.get('reward',0)))),'weight':max(1,min(10000,int(x.get('weight',1))))})
                    if rows:c['rewards']=rows
            self._save();return deepcopy(cfg)

    def spin_wheel(self,player_id:str)->dict:
        with self._lock:
            a=self._data['accounts'][player_id];today=_day_key();w=a.setdefault('wheel',{'last_spin_day':None,'last_reward':0,'spins':0,'day':None,'spins_today':0})
            if w.get('day')!=today:w['day']=today;w['spins_today']=0
            cfg=self._data.setdefault('reward_config',{}).setdefault('wheel',{'daily_limit':1,'segments':[]});limit=max(1,int(cfg.get('daily_limit',1)))
            if int(w.get('spins_today',0))>=limit:return {'ok':False,'code':'daily_wheel_limit','wheel':deepcopy(w),'daily_limit':limit}
            seg=cfg.get('segments') or [{'reward':x,'weight':1} for x in WHEEL_REWARDS]
            reward=random.choices([int(x['reward']) for x in seg],weights=[max(1,int(x.get('weight',1))) for x in seg],k=1)[0]
            w.update({'last_spin_day':today,'last_reward':reward,'spins':int(w.get('spins',0))+1,'spins_today':int(w.get('spins_today',0))+1})
            a['chips']+=reward;a['stats']['chips_won']+=reward
            self._save();return {'ok':True,'reward':reward,'wheel':deepcopy(w),'chips':a['chips'],'segments':deepcopy(seg),'daily_limit':limit}

    def open_chest(self,player_id:str)->dict:
        with self._lock:
            a=self._data['accounts'][player_id];today=_day_key();c=a.setdefault('chests',{'keys':1,'last_free_day':None,'opened':0,'day':None,'opened_today':0})
            if c.get('day')!=today:c['day']=today;c['opened_today']=0
            cfg=self._data.setdefault('reward_config',{}).setdefault('chest',{'daily_limit':5,'rewards':[]});limit=max(1,int(cfg.get('daily_limit',5)))
            if int(c.get('opened_today',0))>=limit:return {'ok':False,'code':'daily_chest_limit','chests':deepcopy(c),'daily_limit':limit}
            free=c.get('last_free_day')!=today
            if not free and int(c.get('keys',0))<=0:return {'ok':False,'code':'no_chest_key','chests':deepcopy(c),'daily_limit':limit}
            if free:c['last_free_day']=today
            else:c['keys']=int(c.get('keys',0))-1
            rows=cfg.get('rewards') or [{'reward':x,'weight':1} for x in CHEST_REWARDS]
            reward=random.choices([int(x['reward']) for x in rows],weights=[max(1,int(x.get('weight',1))) for x in rows],k=1)[0]
            c['opened']=int(c.get('opened',0))+1;c['opened_today']=int(c.get('opened_today',0))+1
            a['chips']+=reward;a['stats']['chips_won']+=reward
            self._save();return {'ok':True,'reward':reward,'free':free,'chests':deepcopy(c),'chips':a['chips'],'daily_limit':limit}

    @staticmethod
    def searchable(a:dict)->bool:
        """Aramada gösterilecek gerçek oyuncu hesabı mı?
        Silinmiş, test/sistem ve hiç kullanılmamış isimsiz misafir hesaplar çıkarılır."""
        if not isinstance(a,dict) or a.get('deleted') or a.get('test_account') or a.get('hidden_from_search'):return False
        pid=str(a.get('id') or '')
        name=str(a.get('name') or '').strip()
        low=name.casefold()
        if not pid or not name:return False
        if pid.startswith(('test','selftest','e2e','bot-','bot_','tour')):return False
        if low.startswith(('test','e2e ','selftest','qa-','qa_')):return False
        stats=a.get('stats') or {}
        played=int(stats.get('games',0) or stats.get('games_played',0) or 0)
        if a.get('is_guest') and player_names.is_auto(low) and played<=0:return False
        return True

    def search_players(self,query:str,viewer_id:str|None=None,limit:int=20)->list[dict]:
        """Gerçek oyuncu araması (20.11.24).

        • Oyuncu ID'si (OX-123456 ya da 6 hane) tam eşleşir.
        • İç kimlik (UUID) yalnız TAMAMI yazılırsa eşleşir; parça eşleşmesi yoktur
          (eskiden "a" araması UUID'sinde "a" geçen herkesi getiriyordu).
        • İsim: tam > baş > içinde (içinde araması en az 3 harf).
        • Silinmiş / test / isimsiz misafir hesaplar gösterilmez; görüntüleyeni
          engelleyen oyuncular gösterilmez; görüntüleyenin engelledikleri işaretli gelir.
        """
        raw=(query or '').strip()
        q=raw.casefold()
        if len(q)<2 and not q.isdigit():return []
        pub_q=q.upper().replace(' ','')
        if pub_q.isdigit():pub_q=f'OX-{pub_q.zfill(6)}' if len(pub_q)<=6 else pub_q
        with self._lock:
            viewer=self._data['accounts'].get(viewer_id or '') or {}
            my_blocks=set(viewer.get('blocked',[]) or [])
            scored=[]
            for pid,a in self._data['accounts'].items():
                if viewer_id and pid==viewer_id:continue
                if not self.searchable(a):continue
                if viewer_id and viewer_id in (a.get('blocked') or []):continue
                public_id=str(a.get('public_id') or _public_id(pid)).upper()
                name=str(a.get('name','')).casefold()
                if pid.casefold()==q or public_id==pub_q:score=0
                elif name==q:score=1
                elif name.startswith(q):score=2
                elif len(q)>=3 and q in name:score=3
                else:continue
                last=float(a.get('last_seen',0) or 0)
                scored.append((score,-last,pid))
            scored.sort()
            rows=[]
            for _,__,pid in scored[:max(1,min(50,int(limit or 20)))]:
                row=self.public(pid)
                if row:
                    row['blocked_by_me']=pid in my_blocks
                    rows.append(row)
            return rows

    def set_social_safety(self,player_id:str,target_id:str,kind:str,enabled:bool=True)->dict:
        if player_id==target_id:return {'ok':False,'code':'cannot_target_self'}
        with self._lock:
            a=self._data['accounts'].get(player_id);b=self._data['accounts'].get(target_id)
            if not a or not b:return {'ok':False,'code':'user_not_found'}
            key='blocked' if kind=='block' else 'muted'
            arr=a.setdefault(key,[])
            if enabled and target_id not in arr:arr.append(target_id)
            if not enabled:a[key]=[x for x in arr if x!=target_id]
            if kind=='block' and enabled:
                a['friends']=[x for x in a.get('friends',[]) if x!=target_id]
                b['friends']=[x for x in b.get('friends',[]) if x!=player_id]
                a['friend_requests']=[x for x in a.get('friend_requests',[]) if x!=target_id]
                b['friend_requests']=[x for x in b.get('friend_requests',[]) if x!=player_id]
                a['sent_friend_requests']=[x for x in a.get('sent_friend_requests',[]) if x!=target_id]
                b['sent_friend_requests']=[x for x in b.get('sent_friend_requests',[]) if x!=player_id]
            self._save();return {'ok':True,key:deepcopy(a[key])}

    def report_player(self,player_id:str,target_id:str,reason:str,room_id:str|None=None)->dict:
        if player_id==target_id:return {'ok':False,'code':'cannot_report_self'}
        with self._lock:
            if target_id not in self._data['accounts']:return {'ok':False,'code':'user_not_found'}
            item={'id':uuid.uuid4().hex[:12],'from_id':player_id,'target_id':target_id,'reason':(reason or 'other')[:80],'room_id':room_id,'created_at':_now()}
            self._data.setdefault('reports',[]).append(item);self._data['reports']=self._data['reports'][-500:]
            self._data['accounts'][player_id]['reports_made']=int(self._data['accounts'][player_id].get('reports_made',0))+1
            self._save();return {'ok':True,'report_id':item['id']}

    def register_push(self,player_id:str,token:str,device_id:str|None=None)->dict:
        with self._lock:
            a=self._data['accounts'][player_id];token=(token or '').strip()
            if token and token not in a.setdefault('push_tokens',[]):a['push_tokens'].append(token)
            if device_id and device_id not in a.setdefault('device_ids',[]):a['device_ids'].append(device_id)
            a['push_tokens']=a['push_tokens'][-5:];a['device_ids']=a['device_ids'][-5:]
            self._save();return {'ok':True}

    REPEAT_DEVICE_START_CHIPS=50_000
    def apply_welcome_policy(self,player_id:str,device_id:str|None)->dict|None:
        """Hoş geldin altını cihaz başına bir kez: aynı telefonda silip yeniden
        kurarak ya da yeni misafir hesap açarak tekrar tekrar 1.000.000 alınamaz.
        Yalnızca hiç oynamamış, yeni açılmış hesaba uygulanır."""
        device_id=(device_id or '').strip()[:128]
        if not device_id:return None
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a or a.get('welcome_policy_done'):return None
            a['welcome_policy_done']=True
            granted=self._data.setdefault('welcome_devices',{})
            fresh=int((a.get('stats') or {}).get('games',0) or 0)==0 and _now()-int(a.get('created_at',0) or 0)<600
            owner=granted.get(device_id)
            if owner and owner!=player_id and fresh:
                welcome=int(self.economy()['welcome_chips'])
                if int(a.get('chips',0) or 0)>=welcome:
                    a['chips']=min(int(a['chips']),self.REPEAT_DEVICE_START_CHIPS)
                    a.setdefault('security',{}).setdefault('risk_flags',[])
                    self.add_notification(player_id,'Hoş geldin!','Bu cihazda hoş geldin hediyesi daha önce alındı; hesabın başlangıç altınıyla açıldı.','system')
            elif not owner:
                granted[device_id]=player_id
            self._save()
            return deepcopy(a)

    def track_device(self,player_id:str,device_id:str)->dict:
        device_id=(device_id or '').strip()[:128]
        if not device_id:return {'ok':False,'code':'device_id_required'}
        with self._lock:
            a=self._data['accounts'][player_id]
            ids=a.setdefault('device_ids',[])
            if device_id not in ids:ids.append(device_id)
            a['device_ids']=ids[-5:]
            registry=self._data.setdefault('device_accounts',{})
            linked=registry.setdefault(device_id,[])
            if player_id not in linked:linked.append(player_id)
            registry[device_id]=linked[-12:]
            security=a.setdefault('security',{'risk_flags':[],'device_account_count':1})
            security['device_account_count']=len(registry[device_id])
            flags=set(security.get('risk_flags',[]))
            if len(registry[device_id])>=4:flags.add('multi_account_device')
            security['risk_flags']=sorted(flags)
            self._save();return {'ok':True,'device_account_count':len(registry[device_id]),'risk_flags':security['risk_flags']}

    def referral_info(self,player_id:str)->dict:
        with self._lock:
            a=self._data['accounts'][player_id];r=a.setdefault('referral',{'code':_referral_code(player_id),'redeemed_code':None,'referrals':[]})
            return {'code':r['code'],'redeemed_code':r.get('redeemed_code'),'referrals':len(r.get('referrals',[])),'reward_each':5000}

    def redeem_referral(self,player_id:str,code:str,device_id:str|None=None)->dict:
        code=(code or '').strip().upper()
        with self._lock:
            a=self._data['accounts'][player_id];r=a.setdefault('referral',{'code':_referral_code(player_id),'redeemed_code':None,'referrals':[]})
            if r.get('redeemed_code'):return {'ok':False,'code':'referral_already_redeemed'}
            owner=None
            for pid,b in self._data['accounts'].items():
                br=b.setdefault('referral',{'code':_referral_code(pid),'redeemed_code':None,'referrals':[]})
                if br.get('code')==code:owner=pid;break
            if not owner:return {'ok':False,'code':'referral_not_found'}
            if owner==player_id:return {'ok':False,'code':'cannot_refer_self'}
            if device_id:
                used=self._data.setdefault('referral_devices',{})
                prior=used.get(device_id)
                if prior and prior!=player_id:return {'ok':False,'code':'device_referral_limit'}
                used[device_id]=player_id
            r['redeemed_code']=code
            owner_r=self._data['accounts'][owner].setdefault('referral',{'code':_referral_code(owner),'redeemed_code':None,'referrals':[]})
            if player_id not in owner_r['referrals']:owner_r['referrals'].append(player_id)
            for pid in (player_id,owner):
                self._data['accounts'][pid]['chips']+=5000;self._data['accounts'][pid]['stats']['chips_won']+=5000
                self.add_notification(pid,'Davet ödülü','5.000 chip davet ödülü hesabına eklendi.','referral')
            self._save();return {'ok':True,'reward':5000}

    def set_city(self,player_id:str,city:str)->dict:
        city=' '.join((city or 'Denizli').strip().split())[:40] or 'Denizli'
        with self._lock:
            a=self._data['accounts'][player_id];league=a.setdefault('league',{'week':_week_key(),'points':0,'city':city,'tier':'Bronz'})
            league['city']=city;self._save();return deepcopy(league)

    def leaderboard(self,viewer_id:str,scope:str='global',limit:int=50)->dict:
        with self._lock:
            viewer=self._data['accounts'][viewer_id];self._normalize(viewer)
            friend_ids=set(viewer.get('friends',[]));city=viewer.get('league',{}).get('city','Denizli')
            rows=[]
            for pid,a in self._data['accounts'].items():
                self._normalize(a)
                if scope=='friends' and pid!=viewer_id and pid not in friend_ids:continue
                if scope=='city' and a.get('league',{}).get('city')!=city:continue
                pts=int(a['league'].get('points',0))
                if scope=='monthly':
                    mo=a.get('monthly') or {}
                    pts=int(mo.get('points',0)) if mo.get('month')==_month_key() else 0
                    if pts<=0 and pid!=viewer_id:continue
                eq=a.get('equipped') or {}
                rows.append({'id':pid,'name':a['name'],'avatar_url':a.get('avatar_url'),'level':a['level'],'points':pts,'tier':a['league'].get('tier','Bronz'),'city':a['league'].get('city','Denizli'),
                             'loadout':{k:eq.get(k) for k in ('name_color','badge','title','frame') if eq.get(k)}})
            rows.sort(key=lambda x:(-x['points'],-x['level'],x['name'].lower()))
            for i,row in enumerate(rows,1):row['rank']=i
            return {'scope':scope,'week':_week_key(),'month':_month_key(),'rows':deepcopy(rows[:limit]),'viewer':next((x for x in rows if x['id']==viewer_id),None)}

    def canak_state(self)->dict:
        with self._lock:return deepcopy(self._data.setdefault('canak',{'balance':0,'history':[]}))

    def add_canak(self,amount:int,room_id:str='')->int:
        amount=max(0,int(amount))
        with self._lock:
            c=self._data.setdefault('canak',{'balance':0,'history':[]});c['balance']=int(c.get('balance',0))+amount
            if amount:c['history'].append({'type':'add','amount':amount,'room_id':room_id,'created_at':_now()});c['history']=c['history'][-100:]
            self._save();return c['balance']

    def pop_canak(self,winner_ids:list[str],room_id:str='')->dict:
        with self._lock:
            c=self._data.setdefault('canak',{'balance':0,'history':[]});amount=int(c.get('balance',0))
            valid=[pid for pid in winner_ids if pid in self._data['accounts']]
            if amount<=0 or not valid:return {'ok':False,'amount':0}
            each=amount//len(valid);remainder=amount-(each*len(valid))
            for i,pid in enumerate(valid):
                reward=each+(remainder if i==0 else 0);self._data['accounts'][pid]['chips']+=reward;self._data['accounts'][pid]['stats']['chips_won']+=reward
                self.add_notification(pid,'Çanak patladı!',f'{reward:,} chip çanak ödülü kazandın.','canak',{'room_id':room_id})
            c['balance']=0;c['history'].append({'type':'explode','amount':amount,'room_id':room_id,'winners':valid,'created_at':_now()});c['history']=c['history'][-100:]
            self._save();return {'ok':True,'amount':amount,'each':each,'winners':valid}

    def club_create(self,player_id:str,name:str)->dict:
        name=' '.join((name or '').strip().split())[:28]
        if len(name)<3:return {'ok':False,'code':'club_name_too_short'}
        with self._lock:
            a=self._data['accounts'][player_id]
            if a.get('club_id'):return {'ok':False,'code':'already_in_club'}
            if any(c.get('name','').lower()==name.lower() for c in self._data.setdefault('clubs',{}).values()):return {'ok':False,'code':'club_name_taken'}
            cid=uuid.uuid4().hex[:10];club={'id':cid,'name':name,'owner_id':player_id,'members':[player_id],'chat':[],'created_at':_now(),'season_points':0}
            self._data['clubs'][cid]=club;a['club_id']=cid;self._save();return {'ok':True,'club':deepcopy(club)}

    def club_join(self,player_id:str,club_id:str)->dict:
        with self._lock:
            a=self._data['accounts'][player_id]
            if a.get('club_id'):return {'ok':False,'code':'already_in_club'}
            club=self._data.setdefault('clubs',{}).get(club_id)
            if not club:return {'ok':False,'code':'club_not_found'}
            if len(club['members'])>=50:return {'ok':False,'code':'club_full'}
            club['members'].append(player_id);a['club_id']=club_id;self._save();return {'ok':True,'club':deepcopy(club)}

    def _prune_clubs(self)->bool:
        """Hayalet üyeleri (hesabı yok ya da hesabı başka kulübü gösteriyor) çıkarır,
        gerçek üyesi kalmayan kulübü siler. Kilit altında çağrılır."""
        changed=False;accounts=self._data['accounts'];clubs=self._data.setdefault('clubs',{})
        for cid in list(clubs):
            club=clubs[cid];real=[m for m in club.get('members',[]) if (accounts.get(m) or {}).get('club_id')==cid]
            if real!=club.get('members',[]):club['members']=real;changed=True
            if not real:clubs.pop(cid,None);changed=True;continue
            if club.get('owner_id') not in real:club['owner_id']=real[0];changed=True
        return changed

    def club_leave(self,player_id:str)->dict:
        with self._lock:
            a=self._data['accounts'][player_id];cid=a.get('club_id')
            if not cid:return {'ok':False,'code':'not_in_club'}
            club=self._data.setdefault('clubs',{}).get(cid)
            if club:
                club['members']=[x for x in club['members'] if x!=player_id]
                if club.get('owner_id')==player_id:
                    if club['members']:club['owner_id']=club['members'][0]
                    else:self._data['clubs'].pop(cid,None)
            a['club_id']=None;self._prune_clubs();self._save();return {'ok':True}

    def club_close(self,player_id:str)->dict:
        """Kulübü kuran kişi kulübü herkes için kapatır; üyelere bildirim gider."""
        with self._lock:
            a=self._data['accounts'][player_id];cid=a.get('club_id')
            club=self._data.setdefault('clubs',{}).get(cid) if cid else None
            if not club:return {'ok':False,'code':'not_in_club'}
            if club.get('owner_id')!=player_id:return {'ok':False,'code':'club_owner_only'}
            for m in list(club.get('members',[])):
                acc=self._data['accounts'].get(m)
                if acc and acc.get('club_id')==cid:
                    acc['club_id']=None
                    if m!=player_id:self.add_notification(m,'Kulüp kapatıldı',f"{club.get('name','Kulüp')} kurucusu tarafından kapatıldı.",'club_closed',{'club_id':cid})
            self._data['clubs'].pop(cid,None);self._save();return {'ok':True,'closed':cid}

    def club_view(self,player_id:str)->dict:
        with self._lock:
            if self._prune_clubs():self._save()
            a=self._data['accounts'][player_id];cid=a.get('club_id');clubs=self._data.setdefault('clubs',{})
            if cid and cid not in clubs:a['club_id']=None;cid=None
            mine=deepcopy(clubs.get(cid)) if cid else None
            if mine:
                # Görünüm son mesajlarla sınırlı; eskiler /chat/club ile sayfalı gelir.
                mine['chat']=[({**m,'text':''} if m.get('deleted') else m) for m in (mine.get('chat') or [])[-40:]]
                mine['member_profiles']=[self.public(pid) for pid in mine.get('members',[]) if self.public(pid)]
                mine['tasks']=self._club_tasks(clubs[cid],a)
                wk=self._club_week(clubs[cid])
                mine['week']={'id':wk['week'],'games':int(wk.get('games',0)),'wins':int(wk.get('wins',0)),'points':int(wk.get('points',0)),
                    'top':sorted([{'id':m,'name':(self._data['accounts'].get(m) or {}).get('name','Oyuncu'),'points':int(v)} for m,v in (wk.get('members') or {}).items()],key=lambda x:-x['points'])[:10]}
                mine['weekly_event']={'id':f'{_week_key()}-club-rally','title':'Kulüp Rallisi','week':_week_key(),'reward_chips':sum(t['reward_chips'] for t in mine['tasks']),'complete':all(t['complete'] for t in mine['tasks']),'claimed':all(t['claimed'] for t in mine['tasks'])}
            listing=[{'id':c['id'],'name':c['name'],'members':len(c.get('members',[])),'season_points':int(c.get('season_points',0)),'week_points':int(self._club_week(c).get('points',0))} for c in clubs.values()]
            listing.sort(key=lambda x:(-x['season_points'],-x['members'],x['name'].lower()))
            for rank,row in enumerate(listing,1):row['rank']=rank
            mine_rank=next((row['rank'] for row in listing if row['id']==cid),None) if cid else None
            tournament={
                'id':f'{SEASON_ID}-CLUBS',
                'title':'Sezon Kulüpler Kupası',
                'season_id':SEASON_ID,
                'rows':deepcopy(listing[:20]),
                'my_rank':mine_rank,
            }
            return {'club':mine,'clubs':deepcopy(listing[:50]),'tournament':tournament}


    CLUB_TASKS=[
        ('games_25','Kulüpçe 25 maç oyna','games',25,10_000),
        ('games_60','Kulüpçe 60 maç oyna','games',60,25_000),
        ('wins_15','Kulüpçe 15 galibiyet al','wins',15,15_000),
        ('wins_40','Kulüpçe 40 galibiyet al','wins',40,40_000),
    ]

    def _club_week(self,club:dict)->dict:
        wk=club.setdefault('week_stats',{})
        if wk.get('week')!=_week_key():wk.clear();wk.update({'week':_week_key(),'games':0,'wins':0,'points':0,'members':{}})
        return wk

    def _club_tasks(self,club:dict,a:dict)->list[dict]:
        wk=self._club_week(club)
        claimed=set((a.setdefault('club_rewards',{}).get('claims') or {}).get(_week_key(),[]))
        out=[]
        for tid,title,metric,target,reward in self.CLUB_TASKS:
            prog=int(wk.get(metric,0))
            out.append({'id':tid,'title':title,'progress':min(prog,target),'target':target,'complete':prog>=target,'claimed':tid in claimed,'reward_chips':reward})
        return out

    def club_claim_weekly(self,player_id:str,task_id:str|None=None)->dict:
        """Kulüp haftalık görev sandığı: her üye her görevi haftada bir kez alır.
        task_id verilmezse tamamlanmış ve alınmamış bütün görevler toplanır.
        Görevler yalnız BU HAFTA oynanan kulüp maçlarını sayar."""
        with self._lock:
            a=self._data['accounts'].get(player_id)
            if not a:return {'ok':False,'code':'account_not_found'}
            cid=a.get('club_id');club=self._data.setdefault('clubs',{}).get(cid) if cid else None
            if not club:return {'ok':False,'code':'not_in_club'}
            tasks=self._club_tasks(club,a)
            ready=[t for t in tasks if t['complete'] and not t['claimed'] and (task_id is None or t['id']==task_id)]
            if not ready:
                if any(t['claimed'] for t in tasks if task_id is None or t['id']==task_id) and all(t['claimed'] or not t['complete'] for t in tasks):
                    return {'ok':False,'code':'club_event_already_claimed'}
                return {'ok':False,'code':'club_event_not_complete'}
            week=_week_key();state=a.setdefault('club_rewards',{});claims=state.setdefault('claims',{})
            for k in list(claims):
                if k!=week:claims.pop(k,None)
            got=claims.setdefault(week,[])
            reward=sum(t['reward_chips'] for t in ready);got.extend(t['id'] for t in ready)
            a['chips']=int(a.get('chips',0))+reward;a['stats']['chips_won']=int(a['stats'].get('chips_won',0))+reward
            self.add_notification(player_id,'Kulüp sandığı açıldı!',f'{reward:,} altın kulüp ödülünü aldın.'.replace(',','.'),'club_reward',{'club_id':cid,'week':week})
            self._save();return {'ok':True,'reward':reward,'chips':a['chips'],'week':week,'tasks':[t['id'] for t in ready]}

    def club_chat(self,player_id:str,text:str)->dict:
        text=_sanitize_social_text(text,160)
        if not text:return {'ok':False,'code':'message_rejected'}
        with self._lock:
            a=self._data['accounts'][player_id];cid=a.get('club_id');club=self._data.setdefault('clubs',{}).get(cid) if cid else None
            if not club:return {'ok':False,'code':'not_in_club'}
            item={'id':uuid.uuid4().hex[:10],'player_id':player_id,'name':a['name'],'text':text,'created_at':_now()};club['chat'].append(item);club['chat']=club['chat'][-80:]
            self._save();return {'ok':True,'message':deepcopy(item)}

    def season_state(self,player_id:str)->dict:
        with self._lock:
            a=self._data['accounts'][player_id];self._normalize(a);season=a['season']
            return {'id':SEASON_ID,'points':int(season.get('points',0)),'claimed':list(season.get('claimed',[])),'milestones':deepcopy(SEASON_MILESTONES)}

    def claim_season(self,player_id:str,milestone_id:str)->dict:
        with self._lock:
            a=self._data['accounts'][player_id];self._normalize(a);s=a['season'];m=next((x for x in SEASON_MILESTONES if x['id']==milestone_id),None)
            if not m:return {'ok':False,'code':'milestone_not_found'}
            if milestone_id in s['claimed']:return {'ok':False,'code':'already_claimed'}
            if int(s.get('points',0))<m['points']:return {'ok':False,'code':'not_complete'}
            s['claimed'].append(milestone_id);a['chips']+=m['chips'];a['stats']['chips_won']+=m['chips'];self.add_notification(player_id,'Sezon ödülü',f'{m["chips"]:,} chip sezon ödülü alındı.','season')
            self._save();return {'ok':True,'reward':m['chips']}

STORE=AccountStore()
