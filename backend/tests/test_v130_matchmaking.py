"""Madde 16: hızlı eşleşme senaryoları (gerçek API üzerinden, canlı sunucuya
dokunmadan): aynı kuyruğa düşme, 4 gerçek oyuncuda anında başlama, tekrar
denemede ikinci koltuk açılmaması, ayrılan oyuncunun yerine yeni gerçek oyuncu,
farklı masa ücretlerinin ayrı kuyruklar olması, süre dolunca botların dolması."""
import asyncio
import uuid

from fastapi.testclient import TestClient

from app.api import game as G
from app.main import app
from app.services.account_store import STORE

client = TestClient(app, raise_server_exceptions=False)


def _player(tag):
    pid = f'mm-{tag}-{uuid.uuid4().hex[:6]}'
    STORE.ensure(pid, pid[:20], None, None, is_guest=False)
    STORE.sync_local_wallet(pid, 10_000_000, 0)
    tok = f'tok-{pid}'
    STORE._data['accounts'][pid]['session_token'] = tok
    STORE._data['accounts'][pid]['level'] = 1
    return pid, tok


def _quick(pid, tok, fee=1000):
    r = client.post('/api/lobby/quick', json={'player_id': pid, 'account_token': tok, 'entry_fee': fee, 'turbo': False, 'variant': 'non_fold', 'rounds': 1, 'assisted': True})
    assert r.status_code == 200, r.text
    return r.json()


def _isolate():
    # Önceki testlerden kalan bekleyen hızlı masalar bu testi etkilemesin.
    for rid in list(G.ROOMS):
        m = G.ROOM_META.get(rid) or {}
        if m.get('quick_match') and G.ROOMS[rid].state.phase == 'waiting':
            m['quick_match'] = False


def test_same_queue_and_retry_keeps_seat():
    _isolate()
    a, ta = _player('a')
    b, tb = _player('b')
    ra = _quick(a, ta, fee=25000)
    rb = _quick(b, tb, fee=25000)
    assert ra['room_id'] == rb['room_id'] and ra['seat'] != rb['seat']
    again = _quick(a, ta, fee=25000)
    assert again['room_id'] == ra['room_id'] and again['seat'] == ra['seat']
    assert G._human_count(ra['room_id']) == 2


def test_different_fee_is_different_queue():
    _isolate()
    a, ta = _player('c')
    b, tb = _player('d')
    assert _quick(a, ta, fee=5000)['room_id'] != _quick(b, tb, fee=10000)['room_id']


def test_four_humans_start_immediately_without_bots():
    _isolate()
    rooms = {_quick(*_player(f'f{i}'), fee=100000)['room_id'] for i in range(4)}
    assert len(rooms) == 1
    rid = rooms.pop()
    r = G.ROOMS[rid]
    assert r.state.started and G._human_count(rid) == 4
    assert not any(r.state.player(s).bot for s in range(4))


def test_leaver_seat_goes_to_next_real_player():
    _isolate()
    a, ta = _player('g')
    b, tb = _player('h')
    ra = _quick(a, ta, fee=250000)
    rb = _quick(b, tb, fee=250000)
    out = client.post(f"/api/game/{ra['room_id']}/leave", json={'seat': ra['seat'], 'reconnect_token': ra['reconnect_token']})
    assert out.status_code == 200 and out.json().get('ok')
    c, tc = _player('i')
    rc = _quick(c, tc, fee=250000)
    assert rc['room_id'] == ra['room_id']
    assert G._human_count(ra['room_id']) == 2
    assert G.ROOMS[ra['room_id']].state.phase == 'waiting'


def test_deadline_fills_bots_and_starts(monkeypatch):
    _isolate()
    monkeypatch.setattr(G, 'QUICK_BOT_FILL_SECONDS', 0.05)
    a, ta = _player('j')
    ra = _quick(a, ta, fee=500000)
    rid = ra['room_id']
    G.ROOM_META[rid]['quick_fill_at'] = G._now() - 1
    asyncio.run(G._quick_fill_after_delay(rid))
    r = G.ROOMS[rid]
    assert r.state.started
    assert sum(1 for s in range(4) if r.state.player(s).bot) == 3
