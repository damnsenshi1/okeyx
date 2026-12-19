"""Panelden bildirim (madde 20): yetkili başlık/metin yazar, hedef kitleyi ve
gönderim saatini seçer. Zamanı gelince hem oyun içi bildirim kutusuna düşer hem
izin veren oyuncuların telefonuna gider (sessiz saat ve tercihler geçerli).
Gönderilen/telefona ulaşan/açılan sayıları tutulur. Günde en fazla
DAILY_LIMIT duyuru (oyuncuyu bıktırmamak için)."""
from __future__ import annotations

import time
import uuid
from copy import deepcopy

AUDIENCES = {
    'all': 'Herkes',
    'vip': 'VIP oyuncular',
    'inactive_7': '7+ gündür girmeyenler',
    'new_7': 'Son 7 günde katılanlar',
    'guests': 'Misafir hesaplar',
}
DAILY_LIMIT = 3


def _now() -> float:
    return time.time()


def _box(store) -> list:
    return store._data.setdefault('broadcasts', [])


def audience_ids(store, audience: str, now: float | None = None) -> list[str]:
    now = now or _now()
    out = []
    for pid, a in store._data.get('accounts', {}).items():
        last = float(a.get('last_seen') or 0)
        created = float(a.get('created_at') or 0)
        vip = int((a.get('vip') or {}).get('level', 0) or 0)
        if audience == 'vip' and vip <= 0:
            continue
        if audience == 'inactive_7' and not (last and now - last >= 7 * 86400):
            continue
        if audience == 'new_7' and not (created and now - created <= 7 * 86400):
            continue
        if audience == 'guests' and not a.get('is_guest'):
            continue
        out.append(pid)
    return out


def create(store, actor: str, title: str, body: str, audience: str = 'all', send_at: float | None = None) -> dict:
    title = ' '.join((title or '').split())[:60]
    body = ' '.join((body or '').split())[:240]
    if len(title) < 2 or len(body) < 2:
        return {'ok': False, 'code': 'broadcast_text_required'}
    if audience not in AUDIENCES:
        return {'ok': False, 'code': 'broadcast_audience_invalid'}
    now = _now()
    at = float(send_at or now)
    if at < now - 60:
        return {'ok': False, 'code': 'broadcast_time_past'}
    day = int(at // 86400)
    with store._lock:
        same_day = [b for b in _box(store) if b.get('status') != 'cancelled' and int(float(b.get('send_at', 0)) // 86400) == day]
        if len(same_day) >= DAILY_LIMIT:
            return {'ok': False, 'code': 'broadcast_daily_limit', 'limit': DAILY_LIMIT}
        b = {'id': uuid.uuid4().hex[:10], 'title': title, 'body': body, 'audience': audience, 'send_at': at,
             'status': 'scheduled', 'created_by': actor, 'created_at': now,
             'stats': {'targets': 0, 'in_app': 0, 'push': 0, 'opened': 0}}
        _box(store).insert(0, b)
        del _box(store)[100:]
        store._save()
        return {'ok': True, 'broadcast': deepcopy(b)}


def cancel(store, bid: str) -> dict:
    with store._lock:
        for b in _box(store):
            if b.get('id') == bid:
                if b.get('status') != 'scheduled':
                    return {'ok': False, 'code': 'broadcast_not_scheduled'}
                b['status'] = 'cancelled'
                store._save()
                return {'ok': True}
    return {'ok': False, 'code': 'broadcast_not_found'}


def listing(store) -> dict:
    with store._lock:
        return {'ok': True, 'broadcasts': deepcopy(_box(store)[:50]), 'audiences': AUDIENCES, 'daily_limit': DAILY_LIMIT}


def mark_opened(store, data: dict | None) -> None:
    bid = str((data or {}).get('broadcast_id') or '')
    if not bid:
        return
    for b in _box(store):
        if b.get('id') == bid:
            b.setdefault('stats', {})['opened'] = int(b['stats'].get('opened', 0) or 0) + 1
            return


def process_due(store, push=None, now: float | None = None) -> int:
    """Zamanı gelen duyuruları gönderir. push(pid,title,body,data)->int (telefona giden)."""
    now = now or _now()
    with store._lock:
        due = [b for b in _box(store) if b.get('status') == 'scheduled' and float(b.get('send_at', 0)) <= now]
        for b in due:
            b['status'] = 'sending'
    sent = 0
    for b in due:
        ids = audience_ids(store, b['audience'], now)
        in_app = pushed = 0
        for pid in ids:
            n = store.add_notification(pid, b['title'], b['body'], 'event', {'broadcast_id': b['id'], 'dedupe': f"broadcast:{b['id']}"})
            if n:
                in_app += 1
            if push:
                try:
                    pushed += int(push(pid, b['title'], b['body'], {'kind': 'event', 'broadcast_id': b['id']}) or 0)
                except Exception:
                    pass
        with store._lock:
            b['status'] = 'sent'
            b['sent_at'] = _now()
            b['stats'].update({'targets': len(ids), 'in_app': in_app, 'push': pushed})
            store._save()
        sent += 1
    return sent
