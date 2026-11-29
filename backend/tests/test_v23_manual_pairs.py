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


def test_tile_replacing_okey_in_open_pair_is_isler_and_reclaims_okey():
    room = Room(seed=4901, random_starter=False, assisted=True)
    j = room.state.joker
    safe = next(c for c in Color if c != j.joker_color)
    n = 6 if j.joker_number != 6 else 9
    okey = _joker_tile(room, 'okey-real')
    p = room.state.player(0)
    twin = tile('twin', safe, n)
    p.hand = [twin, tile('keep', safe, 1 if n != 1 else 13), tile('k2', Color.YELLOW, 2)]
    room.state.melds = [Meld('pair-okey', 1, MeldType.PAIR, [tile('first', safe, n), okey])]
    room.state.phase = 'discard'
    room.state.current_seat = 0
    st = room.public_state(0)
    assert 'twin' in st['penalty_tile_ids']                  # işler uyarısı
    out = room.service.discard(0, 'twin')
    assert out.ok and out.payload['useful_discard'] is True and out.payload['penalty'] == 101


def test_opened_player_can_put_twin_on_okey_pair_and_take_okey():
    room = Room(seed=4902, random_starter=False, assisted=True)
    j = room.state.joker
    safe = next(c for c in Color if c != j.joker_color)
    n = 6 if j.joker_number != 6 else 9
    okey = _joker_tile(room, 'okey-real')
    p = room.state.player(0)
    p.opened = True
    p.opening_mode = 'pairs'
    p.hand = [tile('twin', safe, n), tile('keep', safe, 1 if n != 1 else 13), tile('k2', Color.YELLOW, 2)]
    room.state.melds = [Meld('pair-okey', 1, MeldType.PAIR, [tile('first', safe, n), okey])]
    room.state.phase = 'discard'
    room.state.current_seat = 0
    out = room.service.layoff(0, 'twin', 'pair-okey')
    assert out.ok and out.code == 'okey_reclaimed', out.code
    assert any(t.id == 'okey-real' for t in p.hand)
    assert {t.id for t in room.state.melds[0].tiles} == {'first', 'twin'}
    assert room.state.player(1).penalty >= 101               # okeyi yere koyan rakip ceza yer
