"""Sahip bildirimi 23.12.2026: soldan taş alıp aynı turda açan oyuncunun taşı
geri bırakılıp desteden çektiriliyordu. Aynı turda açan taşı işlemek zorunda;
önceden açmış oyuncu için 14.12 kuralı (işle ya da geri bırak) değişmez."""
from app.services.game_service import GameService
from tests.test_v126_left_tile_undo import _room


def _setup(opened_before: bool):
    r, pool = _room()
    st = r.state
    take = lambda *ids: [pool.pop(i) for i in ids]
    p0 = st.player(0)
    p0.hand = take('black-10-0', 'black-11-0', 'black-12-0', 'black-13-0',
                   'yellow-10-0', 'yellow-11-0', 'yellow-12-0', 'yellow-13-0',
                   'blue-9-0', 'blue-10-0', 'blue-11-0', 'red-5-0', 'red-9-0')
    st.discard_piles[3] = take('blue-12-0')
    for s in (1, 2, 3):
        st.player(s).hand = take(*list(pool)[:10])
    st.stock = list(pool.values())
    r.service = GameService(st)
    st.current_seat = 0; st.phase = 'draw'; st.started = True; r.intro_until_ms = 0
    if opened_before:
        p0.opened = True; p0.opening_mode = 'series'; p0.opening_score = 122
    return r


GROUPS = [['black-10-0', 'black-11-0', 'black-12-0', 'black-13-0'],
          ['yellow-10-0', 'yellow-11-0', 'yellow-12-0', 'yellow-13-0'],
          ['blue-9-0', 'blue-10-0', 'blue-11-0']]


def test_same_turn_open_locks_left_tile_until_used():
    r = _setup(opened_before=False)
    assert r.action(0, 'take_left', {}).ok
    out = r.action(0, 'open_series', {'groups': GROUPS})
    assert out.ok, out.code
    p0 = r.state.player(0)
    assert p0.pending_left_tile_id == 'blue-12-0'
    assert r.available_actions(0)['return_left'] is False
    assert r.action(0, 'return_left', {}).code == 'left_tile_must_be_used_after_open'
    # Süre dolunca taş geri bırakılmaz, pere işlenir.
    res = r.timeout_turn(0)
    assert res.ok or r.state.phase in ('draw', 'discard')
    assert all(t.id != 'blue-12-0' for t in r.state.player(0).hand)
    assert all(t.id != 'blue-12-0' for t in r.state.discard_piles[3])


def test_opened_earlier_may_still_return_left_tile():
    r = _setup(opened_before=True)
    assert r.action(0, 'take_left', {}).ok
    assert r.action(0, 'return_left', {}).ok
    assert r.action(0, 'draw_stock', {}).ok
