"""Sahip kararı: süre üst üste 3 kez dolarsa bot devralır. Bağlantının yenilenmesi
(mobil veride sık) sayacı sıfırlamaz ve devralan botu geri çekmez; yalnız
oyuncunun kendi hamlesi / OYUNA DÖN koltuğu geri verir. Kopma devri eskisi gibi
yeniden bağlanınca geri verilir."""
import asyncio

import pytest
from fastapi.testclient import TestClient

from app.api import game as G
from app.main import app

client = TestClient(app)


def _acct(pid):
    a = G.STORE.ensure(pid, pid.upper(), None, None, is_guest=False)
    G.STORE.sync_local_wallet(pid, 1_000_000, 0)
    return pid, a['session_token']


def _wd(monkeypatch):
    class Stop(Exception):
        pass
    real = asyncio.sleep

    async def fake(t):
        if t:
            raise Stop()
        await real(0)
    monkeypatch.setattr(G.asyncio, 'sleep', fake)
    try:
        asyncio.run(G.room_watchdog())
    except Stop:
        pass
    finally:
        monkeypatch.setattr(G.asyncio, 'sleep', real)


def _table(pid, tok, variant):
    r = client.post('/api/lobby/practice', json={'player_id': pid, 'account_token': tok, 'variant': variant}).json()
    room = G.ROOMS[r['room_id']]
    room.intro_until_ms = 0
    room.bot_pace_ms = 0
    G.ROOM_META[r['room_id']]['connected'][r['seat']] = True
    return r, room, G.ROOM_META[r['room_id']]


class _HandOver(Exception):
    """Bot, sıra oyuncuya gelmeden eli bitirdi (rastgele dağıtımda yaklaşık %1)."""


def _fresh_hands(body):
    """El erken biterse yeni elle baştan dener. Sıranın takılması hâlâ hatadır."""
    for n in range(6):
        try:
            return body(n)
        except _HandOver:
            continue
    raise AssertionError('altı el üst üste erken bitti')


def _until_my_turn(room, seat, monkeypatch):
    for _ in range(300):
        if room.state.phase == 'finished':
            raise _HandOver()
        if room.state.current_seat == seat and room.state.phase in ('draw', 'discard'):
            return
        _wd(monkeypatch)
    raise AssertionError('sıra gelmedi')


def _ws(r):
    return client.websocket_connect(f"/api/game/{r['room_id']}/ws?seat={r['seat']}&reconnect_token={r['reconnect_token']}")


@pytest.mark.parametrize('variant', ['non_fold', 'duz'])
def test_three_timeouts_bot_takes_over_and_socket_reconnect_keeps_it(monkeypatch, variant):
    _fresh_hands(lambda n: _three_timeouts(monkeypatch, variant, n))


def _three_timeouts(monkeypatch, variant, n):
    r, room, m = _table(*_acct(f'e2e-afk-a-{variant}-{n}'), variant)
    seat = r['seat']
    for strike in range(1, 3):
        _until_my_turn(room, seat, monkeypatch)
        room.state.turn_deadline_ms = 1
        _wd(monkeypatch)
        assert m['afk_strikes'][seat] == strike
        # Arada bağlantı yenilenir: sayaç sıfırlanmaz.
        with _ws(r) as ws:
            ws.receive_json()
        assert m['afk_strikes'][seat] == strike
    _until_my_turn(room, seat, monkeypatch)
    room.state.turn_deadline_ms = 1
    _wd(monkeypatch)
    assert room.state.player(seat).bot, 'üçüncü süre dolumunda bot devralmalı'
    # Bağlantı yenilenmesi botu geri çekmez.
    with _ws(r) as ws:
        ws.receive_json()
    assert room.state.player(seat).bot
    # OYUNA DÖN: koltuk oyuncuya döner, sayaç sıfırlanır.
    out = client.post(f"/api/game/{r['room_id']}/action", json={'seat': seat, 'reconnect_token': r['reconnect_token'], 'kind': 'return_to_game', 'payload': {}})
    assert out.status_code == 200, out.text
    assert not room.state.player(seat).bot
    assert m['afk_strikes'][seat] == 0
    assert seat not in m.get('afk_takeover', set())


def test_disconnect_takeover_still_returns_on_reconnect(monkeypatch):
    _fresh_hands(lambda n: _disconnect_takeover(monkeypatch, n))


def _disconnect_takeover(monkeypatch, n):
    r, room, m = _table(*_acct(f'e2e-afk-dc-{n}'), 'non_fold')
    seat = r['seat']
    _until_my_turn(room, seat, monkeypatch)
    m['connected'][seat] = False
    m['disconnect_at'][seat] = G._now() - (G.DISCONNECT_GRACE_SECONDS + 1)
    _wd(monkeypatch)
    assert room.state.player(seat).bot
    with _ws(r) as ws:
        ws.receive_json()
    assert not room.state.player(seat).bot
