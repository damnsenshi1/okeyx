from app.domain.models import Color, Meld, MeldType, Tile
from app.services.game_runtime import Room
from tests.test_rules_regression import tile


def _setup(seed):
    room = Room(seed=seed, random_starter=False)
    j = room.state.joker
    safe = next(c for c in Color if c != j.joker_color)
    okey = Tile('okey', j.joker_color, j.joker_number)
    p = room.state.player(0)
    p.opened = True
    p.opening_mode = 'series'
    room.state.phase = 'discard'
    room.state.current_seat = 0
    return room, p, safe, okey


def test_okey_stays_on_the_side_the_player_dropped_it():
    room, p, safe, okey = _setup(61)
    assert room.service.rules._is_joker(okey)
    meld = Meld('run', 0, MeldType.RUN, [tile('5', safe, 5), tile('6', safe, 6), tile('7', safe, 7)])
    room.state.melds = [meld]
    p.hand = [okey, tile('f1', safe, 1), tile('f2', safe, 12)]
    out = room.service.layoff(0, okey.id, meld.id, side='start')
    assert out.ok
    assert meld.tiles[0].id == 'okey'


def test_auto_process_takes_the_table_okey_and_keeps_it_in_hand():
    room, p, safe, okey = _setup(62)
    meld = Meld('run', 1, MeldType.RUN, [tile('5', safe, 5), okey, tile('7', safe, 7)])
    room.state.melds = [meld]
    six = tile('six', safe, 6)
    p.hand = [six, tile('fin', safe, 1), tile('x', safe, 12)]
    room.service.auto_layoff(0)
    assert any(t.id == 'okey' for t in p.hand)
    assert any(t.id == 'six' for t in meld.tiles)


def test_dropping_on_the_okey_reclaims_it():
    room, p, safe, okey = _setup(63)
    meld = Meld('run', 1, MeldType.RUN, [tile('5', safe, 5), okey, tile('7', safe, 7)])
    room.state.melds = [meld]
    six = tile('six', safe, 6)
    p.hand = [six, tile('fin', safe, 1)]
    out = room.service.layoff(0, six.id, meld.id, swap=True)
    assert out.ok and out.code == 'okey_reclaimed'
    assert any(t.id == 'okey' for t in p.hand)


def test_plain_layoff_does_not_steal_okey_when_tile_fits_elsewhere():
    room, p, safe, okey = _setup(64)
    meld = Meld('run', 1, MeldType.RUN, [tile('5', safe, 5), okey, tile('7', safe, 7)])
    room.state.melds = [meld]
    eight = tile('eight', safe, 8)
    p.hand = [eight, tile('fin', safe, 1)]
    out = room.service.layoff(0, eight.id, meld.id)
    assert out.ok and out.code != 'okey_reclaimed'
    assert any(t.id == 'okey' for t in meld.tiles)


def test_player_order_keeps_okey_at_start_of_run():
    room, p, safe, okey = _setup(65)
    rules = room.service.rules
    arr = [okey, tile('5', safe, 5), tile('6', safe, 6)]
    assert [t.id for t in rules.canonical_meld_order(arr, MeldType.RUN)] == ['okey', '5', '6']


def test_okey_then_one_extends_yellow_345_from_the_left():
    # Yerde sarı 3-4-5. Oyuncu okeyi 3'ün soluna koyar (2 yerine), sonra
    # sarı 1'i işler, kalan son taşla bitirir.
    room, p, safe, okey = _setup(66)
    meld = Meld('run', 1, MeldType.RUN, [tile('3', safe, 3), tile('4', safe, 4), tile('5', safe, 5)])
    room.state.melds = [meld]
    one = tile('one', safe, 1)
    p.hand = [okey, one, tile('fin', safe, 12)]
    assert room.service.layoff(0, okey.id, meld.id, side='start').ok
    assert [t.id for t in meld.tiles] == ['okey', '3', '4', '5']
    assert room.service.layoff(0, one.id, meld.id, side='start').ok
    assert [t.id for t in meld.tiles] == ['one', 'okey', '3', '4', '5']
    assert [t.id for t in p.hand] == ['fin']
