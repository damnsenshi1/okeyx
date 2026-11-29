"""v24 uçtan uca: Klasik + 101 tam maçlar, yeniden başlatma ortasında devam,
kopma → bot devri → geri dönüş, masa sahibi yetkileri."""
import asyncio
import random

import pytest
from fastapi.testclient import TestClient

from app.api import game as G
from app.main import app
from app.services.game_runtime import new_room
from app.services.runtime_persistence import load_runtime, save_runtime

client = TestClient(app)


def _all_bots(room):
    for s in range(4):
        room.takeover_by_bot(s, 'medium')
    room.bot_pace_ms = 0


def _step(room):
    st = room.state
    if st.phase == 'finished':
        if st.match_finished:
            return False
        assert room.action(0, 'new_hand', {}).ok
        room.intro_until_ms = 0
        return True
    seat = st.current_seat
    before = (st.turn_no, st.phase, seat, len(st.stock))
    room.bot_turn(seat)
    st = room.state
    assert (st.turn_no, st.phase, st.current_seat, len(st.stock)) != before, 'kilitlendi'
    assert room.audit_state() == []
    return True


def _finish(room, limit=8000):
    for _ in range(limit):
        if not _step(room):
            return room
    raise AssertionError('maç bitmedi')


def _check_round_scores(room):
    st = room.state
    assert set(st.total_scores) == {0, 1, 2, 3}
    for seat, row in (st.round_breakdown or {}).items():
        assert isinstance(row, dict)


@pytest.mark.parametrize('variant', ['non_fold', 'duz'])
@pytest.mark.parametrize('team_mode', ['solo', 'paired'])
def test_full_match_klasik_and_101(variant, team_mode):
    for seed in range(6):
        random.seed(seed)
        room = new_room(seed=seed, variant=variant, max_rounds=2)
        room.state.team_mode = team_mode
        _all_bots(room)
        room.intro_until_ms = 0
        _finish(room)
        assert room.state.match_finished
        _check_round_scores(room)


def test_restart_mid_match_restores_and_finishes(tmp_path):
    for variant in ('non_fold', 'duz'):
        random.seed(11)
        room = new_room(seed=11, variant=variant, max_rounds=2)
        _all_bots(room)
        room.intro_until_ms = 0
        # Elin ortasına kadar oyna (maç bitmeden, el bitmeden).
        for _ in range(400):
            st = room.state
            if st.phase in ('draw', 'discard') and st.turn_no >= 12:
                break
            _step(room)
        assert not room.state.match_finished and room.state.phase in ('draw', 'discard')
        rid = room.state.room_id
        hands = {s: sorted(t.id for t in p.hand) for s, p in room.state.players.items()}
        path = tmp_path / f'{variant}.bin'
        save_runtime(str(path), 's3cret', {rid: room}, {rid: {'player_ids': {}, 'connected': {}}})
        rooms, meta = load_runtime(str(path), 's3cret')
        back = rooms[rid]
        assert back.audit_state() == []
        assert {s: sorted(t.id for t in p.hand) for s, p in back.state.players.items()} == hands
        back.bot_pace_ms = 0
        _finish(back)
        assert back.state.match_finished


def _acct(pid):
    a = G.STORE.ensure(pid, pid.upper(), None, None, is_guest=False)
    G.STORE.sync_local_wallet(pid, 1_000_000, 0)
    return pid, a['session_token']


def _run_watchdog_once(monkeypatch):
    class Stop(Exception):
        pass

    real_sleep = asyncio.sleep

    async def fake_sleep(t):
        if t:
            raise Stop()
        await real_sleep(0)

    monkeypatch.setattr(G.asyncio, 'sleep', fake_sleep)
    try:
        asyncio.run(G.room_watchdog())
    except Stop:
        pass
    finally:
        monkeypatch.setattr(G.asyncio, 'sleep', real_sleep)


def test_disconnect_grace_bot_takeover_and_reconnect(monkeypatch):
    pid, tok = _acct('e2e-dc-1')
    r = client.post('/api/lobby/practice', json={'player_id': pid, 'account_token': tok})
    assert r.status_code == 200, r.text
    rid = r.json()['room_id']
    room = G.ROOMS[rid]
    m = G.ROOM_META[rid]
    seat = next(s for s, p in m['player_ids'].items() if p == pid)
    room.intro_until_ms = 0
    room.bot_pace_ms = 0
    # İnsanın sırası gelene kadar botları oynat.
    for _ in range(50):
        if room.state.current_seat == seat:
            break
        room.run_bots_until_human()
    assert room.state.current_seat == seat
    m['connected'][seat] = False
    # Kısa kopma: süre dolmadan bot devralmaz.
    m['disconnect_at'][seat] = G._now() - 5
    _run_watchdog_once(monkeypatch)
    assert not room.state.player(seat).bot
    # Süre doldu: bot devralır, oyun kilitlenmez.
    m['disconnect_at'][seat] = G._now() - (G.DISCONNECT_GRACE_SECONDS + 1)
    _run_watchdog_once(monkeypatch)
    assert room.state.player(seat).bot
    # Geri dönüş: koltuk insana iade edilir.
    rc = client.post('/api/game/reconnect', json={'player_id': pid, 'account_token': tok}).json()
    assert rc['ok'] and rc['room_id'] == rid and rc['seat'] == seat
    assert not room.state.player(seat).bot


def test_owner_only_manage_and_kick_rules():
    owner, otok = _acct('e2e-own-1')
    guest, gtok = _acct('e2e-own-2')
    r = G.new_room(room_name='Yetki', waiting=True, entry_fee=0)
    rid = r.state.room_id
    m = G._ensure_meta(rid)
    m['player_ids'] = {0: owner, 1: guest}
    m['seat_tokens'] = {0: 'tok-own', 1: 'tok-guest'}
    m['owner_seat'] = 0
    bad = client.post(f'/api/game/{rid}/manage', json={'seat': 1, 'reconnect_token': 'tok-guest', 'action': 'kick', 'target_seat': 0})
    assert bad.status_code == 403
    forged = client.post(f'/api/game/{rid}/manage', json={'seat': 0, 'reconnect_token': 'tok-guest', 'action': 'kick', 'target_seat': 1})
    assert forged.status_code in (401, 403)
    ok = client.post(f'/api/game/{rid}/manage', json={'seat': 0, 'reconnect_token': 'tok-own', 'action': 'kick', 'target_seat': 1})
    assert ok.status_code == 200 and ok.json()['code'] == 'player_kicked'
    assert 1 not in m['player_ids']
    selfkick = client.post(f'/api/game/{rid}/manage', json={'seat': 0, 'reconnect_token': 'tok-own', 'action': 'kick', 'target_seat': 0})
    assert selfkick.status_code == 400
