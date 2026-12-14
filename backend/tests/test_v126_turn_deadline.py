"""Denetim 14.12: ıstaka sıralamak tur süresini uzatmaz (sıra/aşama değişmeden)."""
import time

from app.services.game_runtime import Room


def test_sort_actions_do_not_extend_turn_deadline():
    r = Room(seed=3, entry_fee=1000, turn_seconds=35)
    r.intro_until_ms = 0
    st = r.state
    st.turn_deadline_ms = int(time.time() * 1000) + 1000
    before = st.turn_deadline_ms
    other = (st.current_seat + 2) % 4
    assert r.action(other, 'sort_series', {}).ok
    assert r.state.turn_deadline_ms == before
    assert r.action(r.state.current_seat, 'sort_pairs', {}).ok
    assert r.state.turn_deadline_ms == before


def test_turn_change_still_resets_deadline():
    r = Room(seed=3, entry_fee=1000, turn_seconds=35)
    r.intro_until_ms = 0
    st = r.state
    seat = st.current_seat
    st.turn_deadline_ms = int(time.time() * 1000) + 1000
    tile = st.player(seat).hand[-1].id
    res = r.action(seat, 'discard', {'tile_id': tile})
    if res.ok:
        assert r.state.turn_deadline_ms > int(time.time() * 1000) + 20_000
