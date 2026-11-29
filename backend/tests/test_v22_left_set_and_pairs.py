"""§1 soldan alınan taşla per, §2 seri/çift işleme bağımsızlığı."""
from app.domain.models import Color, Meld, MeldType, Tile
from app.services.game_runtime import Room
from tests.test_rules_regression import tile


def _room(seed, opened=False, mode=None):
    room = Room(seed=seed, random_starter=False)
    j = room.state.joker
    cols = [c for c in Color if c != j.joker_color]
    num = 3 if j.joker_number != 3 else 4
    p = room.state.player(0)
    p.opened = opened; p.opening_mode = mode
    room.state.phase = 'draw'; room.state.current_seat = 0
    return room, p, cols, num, j


def _safe_hi(room, j):
    # 101'i dolduracak yüksek seriler (okey olmayan renk/sayılar)
    out = []
    for c in Color:
        if c == j.joker_color: continue
        out.append([tile(f'{c.value}{n}', c, n) for n in (11, 12, 13)])
    return out


def test_left_third_three_opens_with_other_melds_when_score_reaches_101():
    room, p, cols, n, j = _room(101)
    runs = _safe_hi(room, j)  # 3x36 = 108
    a, b = tile('a3', cols[0], n), tile('b3', cols[1], n)
    p.hand = [t for g in runs for t in g] + [a, b, tile('fin', cols[0], 1), tile('fin2', cols[1], 7)]
    room.state.discard_piles[3] = [tile('left3', cols[2], n)]
    assert room.draw(0, 'left').ok
    groups = [[t.id for t in g] for g in runs] + [['a3', 'b3', 'left3']]
    r = room.service.open_series(0, groups)
    assert r.ok, r.code
    assert any({x.id for x in m.tiles} == {'a3', 'b3', 'left3'} for m in room.state.melds)
    assert p.pending_left_tile_id is None


def test_left_set_alone_is_valid_meld_but_reports_score_not_validity():
    room, p, cols, n, j = _room(102)
    p.hand = [tile('a3', cols[0], n), tile('b3', cols[1], n), tile('x', cols[0], 9), tile('y', cols[1], 1)]
    room.state.discard_piles[3] = [tile('left3', cols[2], n)]
    assert room.draw(0, 'left').ok
    assert room.service.rules.validate_meld([tile('a', cols[0], n), tile('b', cols[1], n), tile('c', cols[2], n)]).valid
    r = room.service.open_series(0, [['a3', 'b3', 'left3']])
    assert not r.ok
    assert r.code not in ('invalid_meld', 'invalid_group')
    assert r.payload.get('required') == room.state.min_opening_score


def test_opened_player_opens_new_set_with_left_tile():
    room, p, cols, n, j = _room(103, opened=True, mode='series')
    p.hand = [tile('a3', cols[0], n), tile('b3', cols[1], n), tile('x', cols[0], 9), tile('y', cols[1], 1)]
    room.state.discard_piles[3] = [tile('left3', cols[2], n)]
    assert room.draw(0, 'left').ok
    caps = room.action_capabilities(0) if hasattr(room, 'action_capabilities') else None
    r = room.auto_open_series(0)
    assert r.ok, r.code
    assert p.pending_left_tile_id is None


def test_opened_player_manual_new_set_with_left_tile():
    room, p, cols, n, j = _room(104, opened=True, mode='series')
    p.hand = [tile('a3', cols[0], n), tile('b3', cols[1], n), tile('x', cols[0], 9), tile('y', cols[1], 1)]
    room.state.discard_piles[3] = [tile('left3', cols[2], n)]
    assert room.draw(0, 'left').ok
    r = room.service.open_series(0, [['left3', 'a3', 'b3']])
    assert r.ok, r.code


def test_invalid_set_same_color_rejected():
    room, p, cols, n, j = _room(105, opened=True, mode='series')
    p.hand = [tile('a3', cols[0], n), tile('b3', cols[1], n), tile('x', cols[0], 9)]
    room.state.discard_piles[3] = [tile('left3', cols[0], n)]
    assert room.draw(0, 'left').ok
    r = room.service.open_series(0, [['left3', 'a3', 'b3']])
    assert not r.ok


def test_left_tile_cannot_be_discarded_unused():
    room, p, cols, n, j = _room(106, opened=True, mode='series')
    p.hand = [tile('x', cols[0], 9), tile('y', cols[1], 1)]
    room.state.discard_piles[3] = [tile('left3', cols[2], n)]
    assert room.draw(0, 'left').ok
    r = room.discard(0, 'left3')
    assert not r.ok


# ---- §2 seri/çift bağımsızlığı ----

def test_A_series_opener_adds_pair_to_opponent_pair_area():
    room, p, cols, n, j = _room(107, opened=True, mode='series')
    room.state.melds = [Meld('op', 1, MeldType.PAIR, [tile('p1', cols[0], 9), tile('p2', cols[0], 9)])]
    p.hand = [tile('h5', cols[1], 5), tile('z', cols[2], 1), tile('w', cols[0], 12)]
    room.state.stock.append(tile('d5', cols[1], 5))
    assert room.draw(0, 'stock').ok
    r = room.auto_add_pairs(0)
    assert r.ok, r.code
    assert sum(1 for m in room.state.melds if m.meld_type == MeldType.PAIR) == 2


def test_A_series_opener_adds_pair_with_left_tile():
    room, p, cols, n, j = _room(108, opened=True, mode='series')
    room.state.melds = [Meld('op', 1, MeldType.PAIR, [tile('p1', cols[0], 9), tile('p2', cols[0], 9)])]
    p.hand = [tile('h5', cols[1], 5), tile('z', cols[2], 1), tile('w', cols[0], 12)]
    room.state.discard_piles[3] = [tile('l5', cols[1], 5)]
    assert room.draw(0, 'left').ok
    r = room.auto_add_pairs(0)
    assert r.ok, r.code
    assert p.pending_left_tile_id is None


def test_B_pair_opener_adds_new_pair():
    room, p, cols, n, j = _room(109, opened=True, mode='pairs')
    room.state.melds = [Meld('mine', 0, MeldType.PAIR, [tile('p1', cols[0], 9), tile('p2', cols[0], 9)])]
    p.hand = [tile('h5', cols[1], 5), tile('z', cols[2], 1), tile('w', cols[0], 12)]
    room.state.stock.append(tile('d5', cols[1], 5))
    assert room.draw(0, 'stock').ok
    r = room.auto_add_pairs(0)
    assert r.ok, r.code


def test_B_pair_opener_manual_pair_layoff():
    room, p, cols, n, j = _room(110, opened=True, mode='pairs')
    room.state.melds = [Meld('mine', 0, MeldType.PAIR, [tile('p1', cols[0], 9), tile('p2', cols[0], 9)])]
    p.hand = [tile('h5', cols[1], 5), tile('z', cols[2], 1), tile('w', cols[0], 12)]
    room.state.discard_piles[3] = [tile('l5', cols[1], 5)]
    assert room.draw(0, 'left').ok
    r = room.service.layoff_pair(0, 'l5')
    assert r.ok, r.code


def test_C_series_and_pairs_coexist_and_series_layoff_still_works():
    room, p, cols, n, j = _room(111, opened=True, mode='pairs')
    run = Meld('run', 1, MeldType.RUN, [tile('r5', cols[0], 5), tile('r6', cols[0], 6), tile('r7', cols[0], 7)])
    pair = Meld('pr', 2, MeldType.PAIR, [tile('p1', cols[1], 9), tile('p2', cols[1], 9)])
    room.state.melds = [run, pair]
    p.hand = [tile('r8', cols[0], 8), tile('z', cols[2], 1), tile('w', cols[1], 12)]
    room.state.phase = 'discard'
    r = room.service.layoff(0, 'r8', 'run')
    assert r.ok, r.code
    assert len(room.state.melds) == 2


def test_same_tile_cannot_be_laid_off_twice():
    room, p, cols, n, j = _room(112, opened=True, mode='series')
    run = Meld('run', 1, MeldType.RUN, [tile('r5', cols[0], 5), tile('r6', cols[0], 6), tile('r7', cols[0], 7)])
    room.state.melds = [run]
    p.hand = [tile('r8', cols[0], 8), tile('z', cols[2], 1), tile('w', cols[1], 12)]
    room.state.phase = 'discard'
    assert room.service.layoff(0, 'r8', 'run').ok
    assert not room.service.layoff(0, 'r8', 'run').ok


def test_actions_offer_new_meld_to_opened_player_after_left_three():
    """İstemcideki YENİ PER düğmesi bu bayrağa bağlıdır; bayrak açık olmalı."""
    room, p, cols, n, j = _room(113, opened=True, mode='series')
    room.state.started = True
    p.hand = [tile('a3', cols[0], n), tile('b3', cols[1], n), tile('x', cols[0], 9), tile('y', cols[1], 1)]
    room.state.discard_piles[3] = [tile('left3', cols[2], n)]
    assert room.draw(0, 'left').ok
    acts = room.available_actions(0)
    assert acts['open_series'] is True
    assert acts['return_left'] is True


def test_actions_offer_add_pair_to_series_opener_when_pair_area_open():
    room, p, cols, n, j = _room(114, opened=True, mode='series')
    room.state.started = True
    room.state.melds = [Meld('op', 1, MeldType.PAIR, [tile('p1', cols[0], 9), tile('p2', cols[0], 9)])]
    p.hand = [tile('h5', cols[1], 5), tile('z', cols[2], 1), tile('w', cols[0], 12)]
    room.state.discard_piles[3] = [tile('l5', cols[1], 5)]
    assert room.draw(0, 'left').ok
    assert room.available_actions(0)['add_pairs'] is True
