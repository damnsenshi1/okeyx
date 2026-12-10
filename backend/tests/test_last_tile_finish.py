from app.domain.models import Color, Tile
from app.services.game_runtime import Room
from tests.test_rules_regression import tile


def _safe_colors(room):
    j = room.state.joker
    return [c for c in Color if c != j.joker_color]


def _hand_under_threshold(room):
    c1, c2, c3 = _safe_colors(room)[:3]
    groups = [
        [tile('a11', c1, 11), tile('a12', c1, 12), tile('a13', c1, 13)],  # 36
        [tile('b11', c2, 11), tile('b12', c2, 12), tile('b13', c2, 13)],  # 36
        [tile('c10', c3, 10), tile('c11', c3, 11), tile('c12', c3, 12)],  # 33
        [tile('d8', c1, 8), tile('d9', c1, 9), tile('d10', c1, 10)],      # 27
    ]
    finish = tile('fin', c2, 1)
    return groups, finish  # 132 < 140


def test_last_tile_opens_below_threshold_and_finishes():
    room = Room(seed=12, random_starter=False, assisted=True, max_rounds=1)
    groups, finish = _hand_under_threshold(room)
    score = 36 + 36 + 33 + 27
    assert score == 132
    p = room.state.player(0)
    p.hand = [t for g in groups for t in g] + [finish]
    p.opened = False
    room.state.min_opening_score = 140
    room.state.phase = 'discard'
    room.state.current_seat = 0
    out = room.service.open_series(0, [[t.id for t in g] for g in groups])
    assert out.ok, out
    assert p.opened is True
    assert p.opening_score == 132
    assert [t.id for t in p.hand] == ['fin']
    disc = room.discard(0, 'fin')
    assert disc.ok
    assert not (disc.payload or {}).get('useful_discard')
    assert room.state.phase == 'finished'
    assert room.state.winner_seat == 0
    # Aynı turda açıp bitirmek elden bitiştir: -202 x2.
    assert room.state.round_scores[0] == -404
    for seat in (1, 2, 3):
        assert room.state.round_breakdown[seat]['unopened_penalty'] == 202
        assert room.state.round_scores[seat] == 404
        assert room.state.round_breakdown[seat]['opened'] is False
    assert room.state.round_breakdown[0]['unopened_penalty'] == 0
    assert room.state.round_breakdown[0]['opened'] is True


def test_below_threshold_without_last_tile_is_rejected():
    room = Room(seed=13, random_starter=False, assisted=True)
    groups, finish = _hand_under_threshold(room)
    p = room.state.player(0)
    p.hand = [t for g in groups for t in g] + [finish, tile('extra', _safe_colors(room)[0], 4)]
    p.opened = False
    room.state.min_opening_score = 140
    room.state.phase = 'discard'
    room.state.current_seat = 0
    out = room.service.open_series(0, [[t.id for t in g] for g in groups])
    assert not out.ok
    assert out.code == 'below_opening_threshold'
    assert p.opened is False


def test_auto_open_uses_last_tile_exception():
    room = Room(seed=14, random_starter=False, assisted=True)
    groups, finish = _hand_under_threshold(room)
    p = room.state.player(0)
    p.hand = [t for g in groups for t in g] + [finish]
    p.opened = False
    room.state.min_opening_score = 140
    room.state.phase = 'discard'
    room.state.current_seat = 0
    out = room.auto_open_series(0)
    assert out.ok, out
    assert p.opened is True
    assert len(p.hand) == 1


def test_only_one_opener_writes_202_and_not_on_the_opener():
    room = Room(seed=15, random_starter=False, assisted=False, max_rounds=1)
    safe = _safe_colors(room)[0]
    p = room.state.player(0)
    p.opened = True
    p.opening_mode = 'series'
    p.opening_score = 120
    p.last_open_batch = None
    fin = tile('fin', safe, 3)
    p.hand = [fin]
    room.state.phase = 'discard'
    room.state.current_seat = 0
    out = room.discard(0, fin.id)
    assert out.ok
    assert not (out.payload or {}).get('useful_discard')
    assert room.state.round_scores[0] == -202
    assert room.state.round_breakdown[0]['unopened_penalty'] == 0
    for seat in (1, 2, 3):
        assert room.state.round_scores[seat] == 202
        assert room.state.round_breakdown[seat]['unopened_penalty'] == 202
        assert room.state.round_breakdown[seat]['opened'] is False
