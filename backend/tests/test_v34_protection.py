"""Rahatsız edenlere karşı koruma: atılan 15 dk dönemez, engelli takip edemez,
hediye kalkanı ve hediye spam sınırı; lobi listesi bitmiş/botlu masaları göstermez."""
import uuid
from fastapi.testclient import TestClient

from app.api import game as G
from app.main import app

client = TestClient(app)


def _acc(pid, name):
    a = G.STORE.ensure(pid, name, None, None, is_guest=False)
    G.STORE.sync_local_wallet(pid, 1_000_000, 0)
    return a


def _room(owner):
    a = _acc(owner, 'Sahip')
    r = client.post('/api/lobby/rooms', json={'player_id': owner, 'account_token': a['session_token'], 'entry_fee': 5000})
    assert r.status_code == 200, r.text
    rid = r.json()['room_id']
    G.ROOM_META[rid]['connected'][0] = True
    return rid, r.json()


def test_kicked_player_cannot_rejoin_for_15_min():
    u = uuid.uuid4().hex[:6]
    owner, guest = 'own-' + u, 'gst-' + u
    rid, out = _room(owner)
    g = _acc(guest, 'Misafir')
    j = client.post(f'/api/game/{rid}/join', json={'player_id': guest, 'account_token': g['session_token']})
    assert j.status_code == 200, j.text
    seat = j.json()['seat']
    k = client.post(f'/api/game/{rid}/manage', json={'seat': out['seat'], 'reconnect_token': out['reconnect_token'], 'action': 'kick', 'target_seat': seat})
    assert k.status_code == 200, k.text
    again = client.post(f'/api/game/{rid}/join', json={'player_id': guest, 'account_token': g['session_token']})
    assert again.status_code == 403 and 'kicked_recently' in again.text
    rows = client.get('/api/lobby/rooms', params={'player_id': guest}).json()['rooms']
    assert all(x['room_id'] != rid for x in rows)


def test_blocked_player_cannot_join_or_see_room():
    u = uuid.uuid4().hex[:6]
    owner, stalker = 'own2-' + u, 'stk-' + u
    rid, out = _room(owner)
    s = _acc(stalker, 'Takipci')
    tok = G.STORE.get(owner)['session_token']
    r = client.post('/api/social/block', json={'player_id': owner, 'target_id': stalker, 'enabled': True}, headers={'x-account-token': tok})
    assert r.status_code == 200, r.text
    rows = client.get('/api/lobby/rooms', params={'player_id': stalker}).json()['rooms']
    assert all(x['room_id'] != rid for x in rows)
    j = client.post(f'/api/game/{rid}/join', json={'player_id': stalker, 'account_token': s['session_token']})
    assert j.status_code == 403 and 'blocked_player_at_table' in j.text


def test_gift_shield_and_spam(tmp_path, monkeypatch):
    import asyncio
    import pytest
    from fastapi import HTTPException
    from app.services.account_store import AccountStore
    G.ROOMS.clear(); G.ROOM_META.clear(); G.SOCKETS.clear()
    store = AccountStore(tmp_path / 'accounts.json')
    for pid, name in [('p1', 'Bir'), ('p2', 'Iki')]:
        store.ensure(pid, name, None, None, is_guest=False)
    monkeypatch.setattr(G, 'STORE', store)
    monkeypatch.setattr(G, '_persist_runtime', lambda force=False: None)
    clock = [1000.0]
    monkeypatch.setattr(G, '_now', lambda: clock[0])
    a = store.get('p1')
    c = G.create_room(G.CreateRoomIn(player_id='p1', account_token=a['session_token'], owner_name='Bir'))
    b = store.get('p2')
    j = asyncio.run(G.join_room(c['room_id'], G.JoinRoomIn(name='Iki', player_id='p2', account_token=b['session_token'])))

    def send(value):
        return asyncio.run(G.table_chat(c['room_id'], G.ChatIn(seat=c['seat'], reconnect_token=c['reconnect_token'], kind='gift', value=value, to_seat=j['seat'])))

    store.set_notification_prefs('p2', {'gifts_on': False})
    with pytest.raises(HTTPException) as err:
        send('tea')
    assert err.value.detail == 'gifts_off'
    clock[0] += 2
    store.set_notification_prefs('p2', {'gifts_on': True, 'gift_friends_only': False})
    gifts = ['tea', 'coffee', 'simit', 'lokum', 'doner', 'ayran', 'rose', 'heart']
    for g in gifts:
        assert send(g)['ok'] is True
        clock[0] += 6.5
    with pytest.raises(HTTPException) as err:
        send('kiss')
    assert err.value.detail == 'gift_too_fast'
    G.ROOMS.clear(); G.ROOM_META.clear(); G.SOCKETS.clear()
