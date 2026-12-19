"""Yayın sonrası operasyon uçları.

- /api/telemetry/crash   : uygulama çökme/hata raporları (Crashlytics yerine kendi sunucumuz)
- /api/ads/admob-ssv     : AdMob ödüllü reklam sunucu doğrulaması (Google ECDSA imzası)
- /api/phase4/admin/crashes, /api/phase4/admin/refund-sync : yönetici uçları
- /api/push/test         : yönetici için FCM deneme bildirimi
"""
from __future__ import annotations

import base64
import hashlib
import json
from pathlib import Path
import time
from collections import deque
from typing import Any
from urllib.parse import unquote

import httpx
from fastapi import APIRouter, Header, HTTPException, Request
from pydantic import BaseModel, Field

from app.api.phase4 import _admin, _svc, _google_client
from app.core.config import settings
from app.services.account_store import STORE

router = APIRouter(tags=['ops'])

# ---------------------------------------------------------------- crash reports
CRASH_LIMIT = 300
_crash_hits: dict[str, deque] = {}


class CrashIn(BaseModel):
    player_id: str | None = Field(None, max_length=80)
    app_version: str = Field('', max_length=32)
    platform: str = Field('android', max_length=24)
    device: str = Field('', max_length=80)
    error: str = Field('', max_length=600)
    stack: str = Field('', max_length=6000)
    fatal: bool = False
    context: str = Field('', max_length=120)


def _client_ip(request: Request) -> str:
    fwd = request.headers.get('x-forwarded-for')
    return fwd.split(',')[0].strip() if fwd else (request.client.host if request.client else '?')


@router.post('/telemetry/crash')
def report_crash(body: CrashIn, request: Request):
    ip = _client_ip(request)
    q = _crash_hits.setdefault(ip, deque())
    now = time.monotonic()
    while q and now - q[0] > 60:
        q.popleft()
    if len(q) >= 10:  # cihaz başına dakikada 10 rapor
        return {'ok': False, 'code': 'rate_limited'}
    q.append(now)
    sig = hashlib.sha1((body.error[:200] + body.stack[:400]).encode('utf-8', 'ignore')).hexdigest()[:12]
    with STORE._lock:
        tel = STORE._data.setdefault('telemetry', {})
        crashes = tel.setdefault('crashes', [])
        groups = tel.setdefault('crash_groups', {})
        g = groups.setdefault(sig, {'count': 0, 'first_at': int(time.time()), 'error': body.error[:200]})
        g['count'] += 1; g['last_at'] = int(time.time()); g['last_version'] = body.app_version
        crashes.append({'sig': sig, 'at': int(time.time()), **body.model_dump()})
        del crashes[:-CRASH_LIMIT]
        if len(groups) > 400:
            for k in sorted(groups, key=lambda k: groups[k].get('last_at', 0))[:100]:
                groups.pop(k, None)
        STORE._save()
    return {'ok': True, 'sig': sig}


@router.get('/phase4/admin/crashes')
def admin_crashes(limit: int = 50, x_admin_key: str | None = Header(None)):
    _admin(x_admin_key)
    tel = STORE._data.get('telemetry', {})
    groups = sorted(({'sig': k, **v} for k, v in tel.get('crash_groups', {}).items()), key=lambda g: -g['count'])
    return {'groups': groups[:limit], 'recent': list(reversed(tel.get('crashes', [])[-limit:]))}


# ---------------------------------------------------------------- AdMob SSV
ADMOB_KEYS_URL = 'https://www.gstatic.com/admob/reward/verifier-keys.json'
_admob_keys: tuple[float, dict[str, str]] | None = None


def _fetch_admob_keys() -> dict[str, str]:
    global _admob_keys
    if _admob_keys and time.time() - _admob_keys[0] < 6 * 3600:
        return _admob_keys[1]
    r = httpx.get(ADMOB_KEYS_URL, timeout=8.0)
    r.raise_for_status()
    keys = {str(k['keyId']): k['pem'] for k in r.json().get('keys', [])}
    _admob_keys = (time.time(), keys)
    return keys


def verify_admob_signature(raw_query: str, keys: dict[str, str]) -> dict[str, str]:
    """Google'ın belgelediği yöntem: 'signature' parametresinden önceki ham sorgu
    metni, key_id ile seçilen ECDSA (P-256/SHA256) açık anahtarıyla doğrulanır."""
    from cryptography.exceptions import InvalidSignature
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec

    idx = raw_query.find('&signature=')
    if idx < 0:
        raise ValueError('signature_missing')
    message = raw_query[:idx].encode('utf-8')
    tail = raw_query[idx + 1:]
    params_tail = dict(p.split('=', 1) for p in tail.split('&') if '=' in p)
    sig_b64 = unquote(params_tail.get('signature', ''))
    key_id = unquote(params_tail.get('key_id', ''))
    pem = keys.get(key_id)
    if not pem:
        raise ValueError('unknown_key_id')
    sig = base64.urlsafe_b64decode(sig_b64 + '=' * (-len(sig_b64) % 4))
    pub = serialization.load_pem_public_key(pem.encode('utf-8'))
    try:
        pub.verify(sig, message, ec.ECDSA(hashes.SHA256()))  # type: ignore[union-attr]
    except InvalidSignature as exc:
        raise ValueError('bad_signature') from exc
    return {k: unquote(v) for k, v in (p.split('=', 1) for p in raw_query[:idx].split('&') if '=' in p)}


@router.get('/ads/admob-ssv')
def admob_ssv(request: Request):
    raw = request.url.query
    if not raw:
        return {'ok': True, 'probe': True}  # AdMob konsolu URL doğrulaması
    try:
        params = verify_admob_signature(raw, _fetch_admob_keys())
    except ValueError as exc:
        raise HTTPException(400, str(exc))
    except httpx.HTTPError:
        raise HTTPException(503, 'admob_keys_unavailable')
    token = params.get('custom_data', '')
    out = _svc().mark_ad_ssv(token, params.get('transaction_id', ''), params.get('reward_item', ''), params.get('user_id', ''))
    if not out.get('ok'):
        raise HTTPException(404, out.get('code', 'ad_session_invalid'))
    return out


# ---------------------------------------------------------------- refunds
def sync_google_refunds(days: int = 30) -> dict[str, Any]:
    client = _google_client()
    start = int((time.time() - days * 86400) * 1000)
    voided = client.voided_purchases(start)
    reversed_n = 0; unknown = 0
    for v in voided:
        order = str(v.get('orderId') or '')
        if not order:
            continue
        reason = 'chargeback' if int(v.get('voidedReason', 0) or 0) == 7 else 'refund'
        out = _svc().refund_purchase('google_play', order, reason)
        if out.get('ok') and not out.get('already_reversed'):
            reversed_n += 1
        elif not out.get('ok'):
            unknown += 1
    with STORE._lock:
        STORE._data.setdefault('telemetry', {})['last_refund_sync'] = {'at': int(time.time()), 'voided': len(voided), 'reversed': reversed_n}
    return {'ok': True, 'voided': len(voided), 'reversed': reversed_n, 'unknown': unknown}


@router.post('/phase4/admin/refund-sync')
def admin_refund_sync(days: int = 30, x_admin_key: str | None = Header(None)):
    _admin(x_admin_key)
    return sync_google_refunds(max(1, min(60, days)))


class SupportIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    topic: str = Field('purchase', max_length=24)
    order_id: str = Field('', max_length=64)
    message: str = Field(..., min_length=5, max_length=800)


@router.post('/support/ticket')
def support_ticket(body: SupportIn, x_account_token: str | None = Header(None)):
    """Eski uç: yeni destek merkezine yönlendirilir (tek kayıt yeri)."""
    if not STORE.verify(body.player_id, x_account_token):
        raise HTTPException(401, 'invalid_account_token')
    from app.services.community import Community, CommunityError
    cat = {'purchase': 'payment', 'refund': 'payment', 'account': 'account', 'bug': 'bug'}.get(body.topic, 'other')
    try:
        out = Community(STORE).open_ticket(body.player_id, cat, '', body.message, body.order_id)
        return {'ok': True, 'ticket_id': out['ticket_id']}
    except CommunityError as e:
        return {'ok': False, 'code': e.code}
    # (eski kayıt yolu aşağıda; artık kullanılmıyor)
    from app.core.textfilter import mask
    with STORE._lock:
        tickets = STORE._data.setdefault('support_tickets', [])
        mine_today = [t for t in tickets if t['player_id'] == body.player_id and time.time() - t['at'] < 86400]
        if len(mine_today) >= 5:
            return {'ok': False, 'code': 'ticket_limit'}
        tid = hashlib.sha1(f'{body.player_id}{time.time()}'.encode()).hexdigest()[:10].upper()
        tickets.append({'id': tid, 'player_id': body.player_id, 'topic': body.topic, 'order_id': body.order_id, 'message': mask(body.message), 'at': int(time.time()), 'status': 'open'})
        del tickets[:-1000]
        STORE._save()
    STORE.add_notification(body.player_id, 'Destek talebin alındı', f'Talep no: {tid}. En kısa sürede dönüş yapılacak.', 'support')
    return {'ok': True, 'ticket_id': tid}


@router.get('/phase4/admin/support')
def admin_support(x_admin_key: str | None = Header(None)):
    _admin(x_admin_key)
    return {'tickets': list(reversed(STORE._data.get('support_tickets', [])[-200:]))}


class TicketUpdateIn(BaseModel):
    ticket_id: str
    status: str = Field(..., pattern='^(open|resolved|refunded|rejected)$')
    note: str = Field('', max_length=400)


@router.post('/phase4/admin/support/update')
def admin_support_update(body: TicketUpdateIn, x_admin_key: str | None = Header(None)):
    _admin(x_admin_key)
    with STORE._lock:
        t = next((t for t in STORE._data.get('support_tickets', []) if t['id'] == body.ticket_id), None)
        if not t:
            raise HTTPException(404, 'ticket_not_found')
        t['status'] = body.status; t['note'] = body.note; t['updated_at'] = int(time.time())
        STORE._save()
    STORE.add_notification(t['player_id'], 'Destek talebin güncellendi', f'{t["id"]}: {body.status}. {body.note}'.strip(), 'support')
    return {'ok': True}


# ---------------------------------------------------------------- push (FCM v1)
_NOTIFY_LOGO = Path(__file__).resolve().parent.parent / 'assets' / 'notify_logo.jpg'


def notify_logo_url() -> str:
    """Bildirim logosunun herkese açık adresi (Render dış adresi biliniyorsa)."""
    import os
    base = (os.environ.get('OKEYX_PUBLIC_URL') or os.environ.get('RENDER_EXTERNAL_URL') or '').strip().rstrip('/')
    if not base.startswith('https://') or not _NOTIFY_LOGO.exists():
        return ''
    return f'{base}/api/brand/notify-logo.jpg'


@router.get('/brand/notify-logo.jpg', include_in_schema=False)
def brand_notify_logo():
    from fastapi.responses import Response
    if not _NOTIFY_LOGO.exists():
        raise HTTPException(404, 'not_found')
    return Response(_NOTIFY_LOGO.read_bytes(), media_type='image/jpeg', headers={'Cache-Control': 'public, max-age=86400'})


class FcmSender:
    SCOPE = 'https://www.googleapis.com/auth/firebase.messaging'

    def __init__(self, sa_json: str, project_id: str = '', transport: httpx.BaseTransport | None = None):
        self.sa = json.loads(sa_json)
        self.project = project_id or self.sa.get('project_id', '')
        self._http = httpx.Client(timeout=10.0, transport=transport)
        self._token: tuple[str, float] | None = None
        self.last_error = ''

    def _access(self) -> str:
        from jose import jwt
        now = time.time()
        if self._token and self._token[1] > now + 60:
            return self._token[0]
        aud = self.sa.get('token_uri', 'https://oauth2.googleapis.com/token')
        assertion = jwt.encode({'iss': self.sa['client_email'], 'scope': self.SCOPE, 'aud': aud, 'iat': int(now), 'exp': int(now) + 3300}, self.sa['private_key'], algorithm='RS256')
        r = self._http.post(aud, data={'grant_type': 'urn:ietf:params:oauth:grant-type:jwt-bearer', 'assertion': assertion})
        r.raise_for_status()
        self._token = (r.json()['access_token'], now + 3300)
        return self._token[0]

    def send(self, token: str, title: str, body: str, data: dict[str, str] | None = None) -> bool:
        android_n = {'icon': 'ic_stat_okeyx', 'color': '#FFC845', 'channel_id': 'okeyx_genel', 'sound': 'default'}
        logo = notify_logo_url()
        if logo:
            # Bildirimin sağında orijinal OKEYX logosu görünür (oyunculardan gelenler dahil).
            android_n['image'] = logo
        msg = {'message': {'token': token, 'notification': {'title': title[:80], 'body': body[:200]},
                           'data': {k: str(v) for k, v in (data or {}).items()},
                           'android': {'priority': 'high', 'notification': android_n}}}
        r = self._http.post(f'https://fcm.googleapis.com/v1/projects/{self.project}/messages:send', json=msg,
                            headers={'Authorization': f'Bearer {self._access()}'})
        if r.status_code != 200:
            # Son hata (test raporunda gösterilir; anahtar içermez).
            self.last_error = f'{r.status_code} {r.text[:160]}'
        return r.status_code == 200


_FCM: FcmSender | None = None
FCM_ERROR = ''


def _fcm_raw() -> str:
    import os
    raw = settings.fcm_service_account_json or os.environ.get('FCM_SERVICE_ACCOUNT_JSON', '') or os.environ.get('FIREBASE_SERVICE_ACCOUNT', '')
    raw = raw.strip()
    # Render'a yapıştırırken başa/sona tırnak eklenmiş olabilir.
    if len(raw) > 1 and raw[0] == raw[-1] and raw[0] in '\'"' and raw[1] == '{':
        raw = raw[1:-1]
    return raw


def fcm() -> FcmSender | None:
    global _FCM, FCM_ERROR
    if _FCM is None:
        raw = _fcm_raw()
        if not raw:
            FCM_ERROR = 'env_missing'
            return None
        try:
            _FCM = FcmSender(raw, settings.fcm_project_id)
            FCM_ERROR = ''
        except Exception as exc:
            FCM_ERROR = f'{type(exc).__name__}: {str(exc)[:80]}'
            return None
    return _FCM


_PUSH_LOG: dict[str, list[tuple[float, str]]] = {}


def _push_rate_ok(player_id: str, kind: str, key: str = '') -> bool:
    """Telefon çalma sınırı: saatte en fazla 12, aynı tür+kişi için 90 sn'de bir."""
    if kind in ('support', 'moderation', 'admin'):
        return True
    now = time.time()
    rows = [r for r in _PUSH_LOG.get(player_id, []) if now - r[0] < 3600]
    sig = f'{kind}:{key}'
    if len(rows) >= 12 or any(r[1] == sig and now - r[0] < 90 for r in rows):
        _PUSH_LOG[player_id] = rows
        return False
    rows.append((now, sig))
    _PUSH_LOG[player_id] = rows[-30:]
    return True


def push_to_player(player_id: str, title: str, body: str, data: dict[str, str] | None = None, force: bool = False) -> int:
    """Oyuncunun kayıtlı cihazlarına push gönderir; push kapalıysa 0 döner.

    force=True yalnız yönetici test bildirimi içindir: oyuncu o an uygulamadaysa da,
    sessiz saat/sınır kuralları olsa da gönderir (testi yapan zaten uygulamada)."""
    sender = fcm()
    if not sender:
        return 0
    acc = STORE.get(player_id) or {}
    if force:
        sent = 0
        for tok in list(acc.get('push_tokens') or [])[-3:]:
            try:
                sent += 1 if sender.send(tok, title, body, data) else 0
            except Exception:
                pass
        return sent
    # Oyuncu şu an oyundaysa (lobi canlı bağlantısı ya da masa soketi açık) telefonuna
    # push gönderme: bildirim zaten oyun içinde görünür. Oyun oynarken gelen davet
    # bildirimi rahatsız ediyordu.
    if player_online(player_id):
        return 0
    kind = (data or {}).get('kind', '')
    # Masada oyun sürerken (soket anlık kopsa bile) destek/yönetim dışında telefon çalmaz.
    if kind not in ('support', 'moderation', 'admin'):
        try:
            from app.api.game import _seated_in_active_game
            if _seated_in_active_game(player_id):
                return 0
        except Exception:
            pass
    from app.services.account_store import push_allowed
    if not push_allowed(acc, kind):
        return 0
    if not _push_rate_ok(player_id, kind, (data or {}).get('from_id', '') or (data or {}).get('room_id', '')):
        return 0
    sent = 0
    for tok in list(acc.get('push_tokens') or [])[-3:]:
        try:
            sent += 1 if sender.send(tok, title, body, data) else 0
        except Exception:
            pass
    return sent


class PushTestIn(BaseModel):
    player_id: str
    title: str = 'OKEYX'
    body: str = 'Deneme bildirimi'


@router.post('/phase4/admin/push-test')
def admin_push_test(body: PushTestIn, x_admin_key: str | None = Header(None)):
    _admin(x_admin_key)
    if not fcm():
        raise HTTPException(503, 'push_not_configured')
    return {'sent': push_to_player(body.player_id, body.title, body.body, {'kind': 'admin'}, force=True)}


class PrefsIn(BaseModel):
    push: bool | None = None
    friend: bool | None = None
    invite: bool | None = None
    daily: bool | None = None
    event: bool | None = None
    gift_shield: str | None = None  # all | friends | off
    gifts_on: bool | None = None
    gift_friends_only: bool | None = None
    friend_table: bool | None = None
    gift: bool | None = None
    reward: bool | None = None
    quiet: bool | None = None
    dnd: bool | None = None


@router.post('/account/{player_id}/notification-prefs')
def notification_prefs(player_id: str, body: PrefsIn, x_account_token: str | None = Header(None)):
    if not STORE.verify(player_id, x_account_token):
        raise HTTPException(401, 'invalid_account_token')
    return {'ok': True, 'prefs': STORE.set_notification_prefs(player_id, {k: v for k, v in body.model_dump().items() if v is not None}), 'push_available': fcm() is not None}


def player_online(player_id: str) -> bool:
    try:
        from app.services import live_hub
        if live_hub.is_online(player_id):
            return True
    except Exception:
        pass
    try:
        from app.api import game as game_api
        for rid, seats in list(game_api.SOCKETS.items()):
            pids = (game_api.ROOM_META.get(rid) or {}).get('player_ids') or {}
            for seat, sockets in list(seats.items()):
                if sockets and pids.get(seat) == player_id:
                    return True
    except Exception:
        pass
    return False


# Günlük "oyuna çağır" bildirimleri: oyuncu başına günde en fazla bir tane,
# sabah penceresinde; son 4 saatte oynamış olana gönderilmez. Akşam gönderilmez.
ENGAGE_WINDOWS = ((9, 11),)  # Türkiye saati [başlangıç, bitiş)


def morning_push_window(now: float | None = None) -> bool:
    now = time.time() if now is None else now
    tr_hour = int(((now + 3 * 3600) % 86400) // 3600)
    return any(w[0] <= tr_hour < w[1] for w in ENGAGE_WINDOWS)
ENGAGE_LINES = [
    ('Taşlar seni özledi', 'Masa kuruldu, çay demlendi. Bir el atmaya ne dersin?'),
    ('Çark dönmeye hazır!', 'Bugünkü şans çarkın seni bekliyor, belki büyük ödül senindir.'),
    ('Şans sandığın dolu', 'Anahtarların hazır, sandıkta ne çıkacağını merak etmiyor musun?'),
    ('Rakipler ısınıyor', 'Masalarda yer kalmadan gel, 101 seni çağırıyor!'),
    ('Okey senin elinde', 'Bugün eli okeyle bitirme günü olabilir. Hadi şansını dene!'),
    ('Kahvehane açık', 'Arkadaşların masada, bir kişilik yer var. Katıl!'),
    ('Elden bitir, gönlünü yap', 'Kısa bir el, büyük keyif. OKEYX seni bekliyor.'),
]


def _engage_message(pid: str, a: dict, today: str, yesterday: str, online: set[str], day_index: int) -> tuple[str, str, str]:
    daily = a.get('daily') or {}
    streak = int(daily.get('streak', 0) or 0)
    if daily.get('last_claim_day') == yesterday and streak >= 2:
        return (f'🔥 {streak + 1}. gün serin yanmasın!', 'Bugünkü günlük ödülünü al, serin devam etsin.', 'daily_ready')
    friends_on = [f for f in (a.get('friends') or []) if f in online]
    if friends_on:
        f = STORE.get(friends_on[0]) or {}
        name = str(f.get('name') or 'Arkadaşın')[:18]
        more = f' ve {len(friends_on) - 1} arkadaşın daha' if len(friends_on) > 1 else ''
        return (f'{name}{more} şu an oyunda', 'Masaya katıl ya da kendi masanı kurup davet et!', 'friend_online')
    if daily.get('last_claim_day') != today:
        return ('Günlük ödülün hazır! 🎁', 'Bugünün altını seni bekliyor, gir ve al.', 'daily_ready')
    title, body = ENGAGE_LINES[(day_index + hash(pid)) % len(ENGAGE_LINES)]
    return (title, body, 'daily_ready')


def send_engagement_pushes(now: float | None = None, limit: int = 5000) -> int:
    from app.services.account_store import _day_key
    now = time.time() if now is None else now
    tr_hour = int(((now + 3 * 3600) % 86400) // 3600)
    window = next((w for w in ENGAGE_WINDOWS if w[0] <= tr_hour < w[1]), None)
    if not window or not fcm():
        return 0
    today = _day_key(int(now))
    yesterday = _day_key(int(now) - 86400)
    day_index = int((now + 3 * 3600) // 86400)
    try:
        from app.services import live_hub
        online = live_hub.online_ids()
    except Exception:
        online = set()
    sent = 0
    for pid, a in list(STORE._data.get('accounts', {}).items())[:limit]:
        if not a.get('push_tokens') or pid in online:
            continue
        meta = a.setdefault('notif_meta', {})
        if meta.get('engage_day') == today:
            continue
        last = float(a.get('last_seen', 0) or 0)
        if now - last < 4 * 3600:
            continue
        # Uzun süredir gelmeyene her gün değil, haftada bir hatırlat.
        if now - last > 30 * 86400 and day_index % 7:
            continue
        title, body, kind = _engage_message(pid, a, today, yesterday, online, day_index)
        meta['engage_day'] = today
        sent += push_to_player(pid, title, body, {'kind': kind})
    return sent


def send_daily_reminders(now: float | None = None) -> int:
    """Eski tek tip hatırlatma yerine akıllı günlük çağrı (geriye uyumlu ad)."""
    return send_engagement_pushes(now)


def _legacy_daily_reminders(now: float | None = None) -> int:
    """Türkiye saatiyle 12:00'den sonra, günün ödülünü almamış ve push açık
    oyunculara günde bir kez hatırlatma gönderir."""
    from app.services.account_store import _day_key
    now = time.time() if now is None else now
    tr_hour = int(((now + 3 * 3600) % 86400) // 3600)
    if tr_hour < 12 or not fcm():
        return 0
    today = _day_key(int(now))
    tel = STORE._data.setdefault('telemetry', {})
    if tel.get('daily_reminder_day') == today:
        return 0
    tel['daily_reminder_day'] = today
    targets = [pid for pid, a in list(STORE._data.get('accounts', {}).items())
               if a.get('push_tokens') and (a.get('daily') or {}).get('last_claim_day') != today]
    sent = 0
    for pid in targets[:5000]:
        sent += push_to_player(pid, 'Günlük ödülün hazır!', 'OKEYX\'e gir, bugünün altınını al.', {'kind': 'daily_ready'})
    return sent


def quiet_hours(now: float | None = None) -> bool:
    """Türkiye saatiyle 21:00–09:00. Gereksiz telefon bildirimi bu aralıkta gitmez."""
    now = time.time() if now is None else now
    tr_hour = int(((now + 3 * 3600) % 86400) // 3600)
    return tr_hour >= 21 or tr_hour < 9


def notify_started_events(now: float | None = None) -> int:
    """Başlamış ama henüz duyurulmamış canlı etkinlikleri push ile duyurur (bir kez).
    Akşam 21:00 ile sabah 09:00 arasında telefon duyurusu yok."""
    if not fcm():
        return 0
    now_s = time.time() if now is None else float(now)
    if quiet_hours(now_s):
        return 0
    # Etkinlik saatleri saniye cinsindendir ve kök phase4 altında durur
    # (eski kod 'global' alt anahtarında ve milisaniye arıyordu; hiç duyurmuyordu).
    now_ms = int(time.time() if now is None else now)
    events = (STORE._data.get('phase4', {}) or {}).get('live_events', []) or []
    tel = STORE._data.setdefault('telemetry', {})
    done = set(tel.get('announced_events', []))
    sent = 0
    for ev in events:
        eid = str(ev.get('id', ''))
        if not eid or eid in done or not ev.get('enabled', True):
            continue
        if int(ev.get('starts_at', 0) or 0) <= now_ms <= int(ev.get('ends_at', 0) or 0):
            done.add(eid)
            for pid, a in list(STORE._data.get('accounts', {}).items())[:5000]:
                if a.get('push_tokens'):
                    sent += push_to_player(pid, 'Etkinlik başladı: ' + str(ev.get('title', ''))[:40], str(ev.get('subtitle', '') or 'Hemen katıl!')[:120], {'kind': 'event', 'event_id': eid})
    tel['announced_events'] = sorted(done)[-200:]
    return sent


async def broadcast_loop():
    """Panelden zamanlanan bildirimleri dakikada bir gönderir (madde 20)."""
    import asyncio
    from app.services import broadcasts as BC
    await asyncio.sleep(60)
    while True:
        try:
            await asyncio.to_thread(BC.process_due, STORE, push_to_player)
        except Exception as exc:
            print(f'OKEYX_BROADCAST_FAIL {exc}', flush=True)
        await asyncio.sleep(60)


async def background_ops_loop():
    """Bakım döngüsü (30 dk): günlük çağrı bildirimleri, etkinlik duyurusu; 6 saatte bir Google iade senkronu."""
    import asyncio
    await asyncio.sleep(120)
    tick = 0
    while True:
        for job in (send_daily_reminders, notify_started_events):
            try:
                await asyncio.to_thread(job)
            except Exception:
                pass
        if settings.google_play_service_account_json and tick % 12 == 0:
            try:
                await asyncio.to_thread(sync_google_refunds, 7)
            except Exception:
                pass
        tick += 1
        await asyncio.sleep(1800)


# ---------------------------------------------------------------- performance diagnostics
@router.get('/ops/performance')
def ops_performance(x_admin_key: str | None = Header(None)):
    """Admin-only live diagnostics for slow API requests and game runtime load."""
    _admin(x_admin_key)
    from app.core.observability import snapshot as observability_snapshot
    from app.api import game as game_api
    room_count = len(game_api.ROOMS)
    waiting_count = sum(1 for room in game_api.ROOMS.values() if room.state.phase == 'waiting')
    active_count = sum(1 for room in game_api.ROOMS.values() if room.state.started and room.state.phase != 'finished')
    socket_count = sum(len(sockets) for seats in game_api.SOCKETS.values() for sockets in seats.values())
    remote = STORE.remote_status()
    return {
        'ok': True,
        'process': observability_snapshot(),
        'game': {
            'rooms': room_count,
            'waiting_rooms': waiting_count,
            'active_rooms': active_count,
            'websocket_connections': socket_count,
            'quick_fill_tasks': sum(1 for task in game_api.QUICK_FILL_TASKS.values() if not task.done()),
            'runtime_dirty': bool(game_api._RUNTIME_DIRTY),
            'last_runtime_persist_age_seconds': round(max(0.0, time.monotonic() - game_api._LAST_PERSIST_AT), 2) if game_api._LAST_PERSIST_AT else None,
        },
        'storage': remote,
    }
