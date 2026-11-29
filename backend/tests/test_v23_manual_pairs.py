"""Okeyli çift: oyuncunun ıstakada eşlediği taş korunur."""
from app.domain.models import Color, Meld, MeldType
from app.services.game_runtime import Room
from tests.test_rules_regression import tile


def _joker_tile(room, tid):
    j = room.state.joker
    return tile(tid, j.joker_color, j.joker_number)


def test_manual_add_pairs_keeps_players_joker_mate():
    room = Room(seed=77, random_starter=False, assisted=True)
    p = room.state.player(0)
    safe = next(c for c in Color if c != room.state.joker.joker_color)
    okey = _joker_tile(room, 'okey-x')
    eight = tile('eight', safe, 8 if room.state.joker.joker_number != 8 else 9)
    three = tile('three', safe, 3 if room.state.joker.joker_number != 3 else 4)
    filler = [tile(f'f{i}', safe, 11) for i in range(2)] + [tile('keep', Color.YELLOW, 1)]
    p.hand = [three, okey, eight] + filler
    p.opened = True
    p.opening_mode = 'pairs'
    room.state.melds = [Meld('pair-a', 1, MeldType.PAIR, [tile('pa', Color.BLUE, 5), tile('pb', Color.BLUE, 5)])]
    room.state.phase = 'discard'
    room.state.current_seat = 0
    out = room.manual_add_pairs(0, [['okey-x', 'eight']])
    assert out.ok, out.code
    added = [m for m in room.state.melds if {t.id for t in m.tiles} == {'okey-x', 'eight'}]
    assert added, [[t.id for t in m.tiles] for m in room.state.melds]
    assert any(t.id == 'three' for t in p.hand)
