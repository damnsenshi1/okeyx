"""Hızlı eşleşme: aynı anda basan iki arkadaş aynı masaya düşmeli.

23.12.2026 canlı kaydı: A kuyruğa girip çıktı; 30 sn sonra iki oyuncu aynı
saniyede bastı. B, A'nın boşalttığı odaya (sayacı dolmuş) düştü, oyun hemen
botlarla başladı ve A ayrı odaya gitti. Testler gerçek API ve gerçek arka plan
sayacıyla çalışır.
"""
import time

import pytest
from fastapi.testclient import TestClient

from app.api import game as G
from app.main import app
from tests.test_v130_matchmaking import _isolate, _player


@pytest.fixture()
def client(monkeypatch):
    monkeypatch.setattr(G, 'QUICK_BOT_FILL_SECONDS', 2.0)  # gerçekte 15 sn; 1 sn yavaş makinede yetmiyordu
    _isolate()
    with TestClient(app) as c:
        yield c
    _isolate()


def _quick(c, p, **k):
    r = c.post('/api/lobby/quick', json={'player_id': p[0], 'account_token': p[1], 'entry_fee': 5000, 'turbo': False,
                                         'variant': 'non_fold', 'rounds': 1, 'assisted': True, 'team_mode': 'solo', **k})
    assert r.status_code == 200, r.text
    return r.json()


def _leave(c, x):
    assert c.post(f"/api/game/{x['room_id']}/leave", json={'seat': x['seat'], 'reconnect_token': x['reconnect_token']}).json()['ok']


def test_friends_meet_after_one_of_them_left_the_queue(client):
    a, b = _player('ark1'), _player('ark2')
    _leave(client, _quick(client, a))
    time.sleep(2.3)  # eski odanın sayacı doldu
    rb = _quick(client, b)
    time.sleep(.07)  # canlı kayıttaki fark: 71 ms
    ra = _quick(client, a)
    assert ra['room_id'] == rb['room_id'] and ra['seat'] != rb['seat']
    room = G.ROOMS[ra['room_id']]
    assert room.state.phase == 'waiting'
    until = time.time() + 8
    while not room.state.started and time.time() < until:
        time.sleep(.1)
    assert room.state.started
    assert G._human_count(ra['room_id']) == 2 and sum(p.bot for p in room.state.players.values()) == 2


def test_repeated_press_and_leave_never_starts_early(client):
    a, b = _player('ark3'), _player('ark4')
    for _ in range(3):
        ra, rb = _quick(client, a), _quick(client, b)
        assert ra['room_id'] == rb['room_id']
        assert not G.ROOMS[ra['room_id']].state.started
        _leave(client, ra); _leave(client, rb)
        time.sleep(2.1)


def test_joining_an_abandoned_quick_room_restarts_the_window(client):
    a, b = _player('ark5'), _player('ark6')
    ra = _quick(client, a)
    _leave(client, ra)
    m = G.ROOM_META[ra['room_id']]
    m['quick_fill_at'] = G._now() - 30
    m['bot_seats'] = {1, 2, 3}
    r = client.post(f"/api/game/{ra['room_id']}/join", json={'player_id': b[0], 'account_token': b[1]})
    assert r.status_code == 200, r.text
    assert m['quick_fill_at'] > G._now() and not m['bot_seats']
    assert not G.ROOMS[ra['room_id']].state.started


@pytest.mark.parametrize('n', [2, 3, 4])
def test_n_friends_together(client, n):
    rooms = {_quick(client, _player(f'n{n}{i}'))['room_id'] for i in range(n)}
    assert len(rooms) == 1
