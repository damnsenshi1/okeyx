"""Sosyal slot salonu: odalar, odadaki oyuncular, oda sohbeti, kazanç şeridi,
günlük sıralama.

Oyun mantığı ve ödemeler değişmez (chance_engine.spin_slot). Burası yalnız
kimin hangi odada olduğunu, sohbeti ve kazançların duyurulmasını tutar.
Odalar bellekte durur (sunucu yeniden başlayınca oyuncular otomatik yeniden
katılır); günlük sıralama phase4 küresel deposunda kalıcıdır.
"""
from __future__ import annotations

import threading
import time
import uuid
from collections import deque
from datetime import datetime, timedelta, timezone

ROOM_CAPACITY = 5
PRESENCE_TIMEOUT_S = 45
CHAT_KEEP = 40
FEED_KEEP = 12
CHAT_MIN_GAP_S = 2.0
BIG_WIN_MULT = 10.0
# Günlük sıralama ödülü (salon jetonu), dünün ilk 3'üne; bir kez alınır.
RANK_PRIZES = (300_000, 150_000, 75_000)

_LOCK = threading.RLock()
_ROOMS: dict[str, dict] = {}
_PLAYER_ROOM: dict[str, str] = {}
_TICKER: deque = deque(maxlen=FEED_KEEP)
_LAST_CHAT: dict[str, float] = {}

_TR = timezone(timedelta(hours=3))


def _day(now: float | None = None) -> str:
    return datetime.fromtimestamp(now or time.time(), _TR).strftime('%Y-%m-%d')


def _new_room() -> dict:
    n = len(_ROOMS) + 1
    rid = uuid.uuid4().hex[:8]
    room = {'id': rid, 'name': f'Salon {n}', 'members': {}, 'chat': deque(maxlen=CHAT_KEEP), 'feed': deque(maxlen=FEED_KEEP), 'created': time.time()}
    _ROOMS[rid] = room
    return room


def _prune(now: float) -> None:
    for rid, room in list(_ROOMS.items()):
        for pid, m in list(room['members'].items()):
            if now - m['seen'] > PRESENCE_TIMEOUT_S:
                room['members'].pop(pid, None)
                if _PLAYER_ROOM.get(pid) == rid:
                    _PLAYER_ROOM.pop(pid, None)
        if not room['members'] and now - room['created'] > 60:
            _ROOMS.pop(rid, None)


def _profile(a: dict) -> dict:
    loadout = a.get('loadout') or {}
    return {
        'name': str(a.get('name') or 'Oyuncu')[:24],
        'avatar_url': a.get('avatar_url'),
        'vip': int(a.get('vip_level', 0) or 0),
        'level': int(a.get('level', 1) or 1),
        'chips': int(a.get('salon_chips', 0) or 0),
        'frame': str(loadout.get('frame') or ''),
    }


def join(player_id: str, account: dict, now: float | None = None) -> dict:
    now = now or time.time()
    with _LOCK:
        _prune(now)
        rid = _PLAYER_ROOM.get(player_id)
        room = _ROOMS.get(rid) if rid else None
        if room is None:
            # Önce dolmaya yakın oda (sosyal his), yoksa yeni oda.
            open_rooms = [r for r in _ROOMS.values() if 0 < len(r['members']) < ROOM_CAPACITY]
            open_rooms.sort(key=lambda r: -len(r['members']))
            room = open_rooms[0] if open_rooms else _new_room()
            _PLAYER_ROOM[player_id] = room['id']
        m = room['members'].setdefault(player_id, {'joined': now, 'last_win': 0})
        m.update(_profile(account))
        m['seen'] = now
        return snapshot(player_id, now=now)


def leave(player_id: str) -> None:
    with _LOCK:
        rid = _PLAYER_ROOM.pop(player_id, None)
        room = _ROOMS.get(rid) if rid else None
        if room:
            room['members'].pop(player_id, None)


def touch(player_id: str, account: dict | None = None, now: float | None = None) -> None:
    now = now or time.time()
    with _LOCK:
        rid = _PLAYER_ROOM.get(player_id)
        room = _ROOMS.get(rid) if rid else None
        if room and player_id in room['members']:
            room['members'][player_id]['seen'] = now
            if account:
                room['members'][player_id].update(_profile(account))


def snapshot(player_id: str, now: float | None = None) -> dict:
    now = now or time.time()
    with _LOCK:
        # Soran oyuncu canlıdır: önce onun varlığı tazelenir, sonra boştakiler düşer.
        rid = _PLAYER_ROOM.get(player_id)
        if rid and rid in _ROOMS and player_id in _ROOMS[rid]['members']:
            _ROOMS[rid]['members'][player_id]['seen'] = now
        _prune(now)
        rid = _PLAYER_ROOM.get(player_id)
        room = _ROOMS.get(rid) if rid else None
        if room is None:
            return {'ok': False, 'code': 'not_in_room'}
        players = [
            {'player_id': pid, 'me': pid == player_id, **{k: v for k, v in m.items() if k not in ('seen', 'joined')}}
            for pid, m in sorted(room['members'].items(), key=lambda kv: kv[1]['joined'])
        ]
        return {
            'ok': True,
            'room': {'id': room['id'], 'name': room['name'], 'capacity': ROOM_CAPACITY},
            'players': players,
            'chat': list(room['chat']),
            'feed': list(room['feed']),
            'ticker': list(_TICKER),
        }


def chat(player_id: str, text: str, now: float | None = None) -> dict:
    now = now or time.time()
    text = ' '.join((text or '').split())[:120]
    if not text:
        return {'ok': False, 'code': 'empty_message'}
    with _LOCK:
        rid = _PLAYER_ROOM.get(player_id)
        room = _ROOMS.get(rid) if rid else None
        if room is None or player_id not in room['members']:
            return {'ok': False, 'code': 'not_in_room'}
        if now - _LAST_CHAT.get(player_id, 0) < CHAT_MIN_GAP_S:
            return {'ok': False, 'code': 'slow_down'}
        _LAST_CHAT[player_id] = now
        m = room['members'][player_id]
        row = {'id': uuid.uuid4().hex[:10], 'player_id': player_id, 'name': m.get('name', 'Oyuncu'), 'text': text, 'at': int(now)}
        room['chat'].append(row)
        m['seen'] = now
        return {'ok': True, 'message': row}


def on_spin(player_id: str, account: dict, out: dict, store_global: dict, now: float | None = None) -> None:
    """Çevirme sonrası: odaya kazanç bildir, büyük kazancı herkese duyur, günlük sıralamayı güncelle."""
    now = now or time.time()
    try:
        payout = int(out.get('payout_coins', 0) or 0)
        mult = float(out.get('multiplier', 0) or 0)
    except Exception:
        return
    jackpot = out.get('jackpot_win') if isinstance(out.get('jackpot_win'), dict) else None
    name = str(account.get('name') or 'Oyuncu')[:24]
    # Daily ranking remains based on gross payouts. Live reactions show net gains.
    cost = 0 if out.get('used_voucher') else int(out.get('wager') or 0)
    net = payout + int(out.get('event_bonus_coins') or 0) - cost
    if payout > 0:
        daily = store_global.setdefault('slot_daily', {})
        today = _day(now)
        if daily.get('day') != today:
            if daily.get('day'):
                store_global['slot_daily_prev'] = {'day': daily['day'], 'won': dict(daily.get('won') or {}), 'names': dict(daily.get('names') or {}), 'claimed': []}
            daily.clear()
            daily.update({'day': today, 'won': {}, 'names': {}})
        daily['won'][player_id] = int(daily['won'].get(player_id, 0)) + payout
        daily['names'][player_id] = name
    with _LOCK:
        rid = _PLAYER_ROOM.get(player_id)
        room = _ROOMS.get(rid) if rid else None
        if room and player_id in room['members']:
            room['members'][player_id]['seen'] = now
            room['members'][player_id].update(_profile(account))
            room['members'][player_id]['last_win'] = max(0, net)
            if net > 0:
                room['feed'].append({'name': name, 'payout': net, 'mult': mult, 'jackpot': (jackpot or {}).get('pool'), 'at': int(now)})
        if net > 0 and (jackpot or mult >= BIG_WIN_MULT):
            _TICKER.append({'name': name, 'payout': net, 'mult': mult, 'jackpot': (jackpot or {}).get('pool'), 'at': int(now)})


def ranking(store_global: dict, player_id: str = '', now: float | None = None) -> dict:
    now = now or time.time()
    daily = store_global.get('slot_daily') or {}
    if daily.get('day') != _day(now):
        daily = {'day': _day(now), 'won': {}, 'names': {}}
    rows = sorted((daily.get('won') or {}).items(), key=lambda kv: -int(kv[1]))[:10]
    today = [{'rank': i + 1, 'player_id': pid, 'name': (daily.get('names') or {}).get(pid, 'Oyuncu'), 'won': int(v)} for i, (pid, v) in enumerate(rows)]
    prev = store_global.get('slot_daily_prev') or {}
    prev_rows = sorted((prev.get('won') or {}).items(), key=lambda kv: -int(kv[1]))[:3]
    claimable = 0
    for i, (pid, _) in enumerate(prev_rows):
        if pid == player_id and pid not in (prev.get('claimed') or []):
            claimable = RANK_PRIZES[i]
    return {'today': today, 'prizes': list(RANK_PRIZES), 'yesterday_day': prev.get('day'), 'claimable': claimable}


def claim_rank_prize(store_global: dict, player_id: str, account: dict) -> dict:
    prev = store_global.get('slot_daily_prev') or {}
    prev_rows = sorted((prev.get('won') or {}).items(), key=lambda kv: -int(kv[1]))[:3]
    for i, (pid, _) in enumerate(prev_rows):
        if pid != player_id:
            continue
        claimed = prev.setdefault('claimed', [])
        if pid in claimed:
            return {'ok': False, 'code': 'already_claimed'}
        claimed.append(pid)
        prize = RANK_PRIZES[i]
        account['salon_chips'] = int(account.get('salon_chips', 0) or 0) + prize
        return {'ok': True, 'prize': prize, 'rank': i + 1, 'salon_chips': int(account['salon_chips'])}
    return {'ok': False, 'code': 'not_ranked'}


def reset_for_tests() -> None:
    with _LOCK:
        _ROOMS.clear()
        _PLAYER_ROOM.clear()
        _TICKER.clear()
        _LAST_CHAT.clear()
