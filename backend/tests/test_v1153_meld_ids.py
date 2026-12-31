"""Yeni açılan perler önceki elin yerine gitmemeli (31.12.2026): kimlik tekrar etmez."""
from app.domain.models import Color, Tile
from app.services.game_runtime import Room


def _open(room, tag):
    st = room.state
    j = st.joker
    cols = [c for c in Color if c != j.joker_color]
    run = lambda c, a: [Tile(f'{tag}-{c.value}-{n}', c, n) for n in range(a, a + 3)]
    groups = [run(cols[0], 11), run(cols[1], 11), run(cols[2], 11)]
    p = st.player(0)
    p.hand = [t for g in groups for t in g] + [Tile(f'{tag}-x{i}', cols[0], i) for i in (1, 3, 5)]
    p.opened, p.opening_mode, p.pending_left_tile_id = False, None, None
    st.melds, st.phase, st.current_seat = [], 'discard', 0
    out = room.service.open_series(0, [[t.id for t in g] for g in groups])
    assert out.ok, out.code
    return [m.id for m in st.melds]


def test_new_hand_and_reopen_get_fresh_meld_ids():
    room = Room(seed=77, random_starter=False, assisted=True)
    first = _open(room, 'a')
    assert len(set(first)) == 3 and all(x.startswith('0-series-') for x in first)
    undone = room.service.undo_last_opening(0)
    assert undone.ok and room.state.melds == []
    again = _open(room, 'a')
    other = _open(Room(seed=78, random_starter=False, assisted=True), 'b')
    assert not set(first) & set(again) and not set(again) & set(other) and not set(first) & set(other)


def test_layoff_keeps_the_meld_id():
    room = Room(seed=77, random_starter=False, assisted=True)
    ids = _open(room, 'a')
    m = room.state.melds[0]
    t = Tile('islenen', m.tiles[0].color, 10)
    room.state.player(0).hand.append(t)
    assert room.service.layoff(0, 'islenen', m.id).ok
    assert [x.id for x in room.state.melds] == ids and len(room.state.melds[0].tiles) == 4
