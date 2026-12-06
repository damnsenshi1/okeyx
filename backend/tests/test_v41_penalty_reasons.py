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




def test_okey_taken_is_announced_and_kept_with_reason():
    room = Room(seed=4911, random_starter=False, assisted=True)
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
    before = room.state.event_seq
    out = room.service.layoff(0, 'twin', 'pair-okey')
    assert out.ok and out.payload['penalized_seat'] == 1
    owner = room.state.player(1)
    assert owner.penalty == 101
    assert owner.penalty_log[-1]['reason'] == 'okey_taken' and owner.penalty_log[-1]['by'] == 0
    ev = room.state.last_event
    assert ev['seq'] > before and ev['type'] == 'okey_taken' and ev['seat'] == 1
    st = room.public_state(1)
    me = next(x for x in st['players'] if x['seat'] == 1)
    assert me['penalty_log'][0]['label'] == 'Okeyin alındı'


def test_useful_discard_reason_reaches_round_breakdown():
    room = Room(seed=4912, random_starter=False, assisted=True)
    j = room.state.joker
    safe = next(c for c in Color if c != j.joker_color)
    n = 6 if j.joker_number != 6 else 9
    okey = _joker_tile(room, 'okey-real')
    p = room.state.player(0)
    p.hand = [tile('twin', safe, n), tile('keep', safe, 1 if n != 1 else 13), tile('k2', Color.YELLOW, 2)]
    room.state.melds = [Meld('pair-okey', 1, MeldType.PAIR, [tile('first', safe, n), okey])]
    room.state.phase = 'discard'
    room.state.current_seat = 0
    out = room.service.discard(0, 'twin')
    assert out.ok and p.penalty == 101
    room.state.stock = []
    room._finish_stock()
    reasons = room.state.round_breakdown[0]['penalty_reasons']
    assert reasons == [{'reason': 'useful_discard', 'label': 'İşler taş attı', 'amount': 101}]
