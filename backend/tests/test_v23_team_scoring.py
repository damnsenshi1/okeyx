"""Eşli 101 puanlama: bitirenin eşi 0 yazar; elde kalan okeyin 101'i katlanmaz."""
from app.domain.models import Color, Tile
from app.services.game_runtime import Room


def _setup(team_mode):
    room = Room(seed=5150, random_starter=False, assisted=True, team_mode=team_mode)
    j = room.state.joker
    safe = next(c for c in Color if c != j.joker_color)
    n = 6 if j.joker_number != 6 else 9
    for seat in range(4):
        room.state.player(seat).hand = [Tile(f's{seat}a', safe, n), Tile(f's{seat}b', safe, n + 1)]
    room.state.player(0).opened = True
    room.state.player(0).opening_mode = 'series'
    return room, safe, n


def test_finishers_partner_scores_zero_in_pairs_mode():
    room, safe, n = _setup('paired')
    room.state.player(2).opened = False       # eş açmamış
    room.state.player(1).opened = False       # rakipler açmamış
    room.state.player(3).opened = False
    room._finish_by_player(0, Tile('fin', safe, 3))
    sc = room.state.round_scores
    assert sc[0] < 0
    assert sc[2] == 0
    assert sc[1] > 0 and sc[3] > 0
    team = room.team_score_map(sc)
    assert team[0] < team[1]


def test_solo_unopened_still_202():
    room, safe, n = _setup('solo')
    room.state.player(2).opened = False
    room._finish_by_player(0, Tile('fin', safe, 3))
    assert room.state.round_breakdown[2]['base'] == 202 * room.state.round_finish_flags['finish_multiplier']


def test_leftover_okey_is_101_and_not_doubled_for_pair_opener():
    room, safe, n = _setup('solo')
    j = room.state.joker
    p = room.state.player(1)
    p.opened = True
    p.opening_mode = 'pairs'
    p.hand = [Tile('j1', j.joker_color, j.joker_number), Tile('x', safe, 5)]
    room._finish_by_player(0, Tile('fin', safe, 3))
    b = room.state.round_breakdown[1]
    assert b['base'] == 5 * 2 + 101


def test_penalties_are_not_multiplied_by_finish():
    room, safe, n = _setup('solo')
    j = room.state.joker
    p = room.state.player(1)
    p.opened = True
    p.penalty = 101
    room._finish_by_player(0, Tile('okey-fin', j.joker_color, j.joker_number))   # okeyle bitiş (x2)
    b = room.state.round_breakdown[1]
    assert b['penalty'] == 101
    assert b['base'] == (n + n + 1)          # seri açan: elde ne kaldıysa (okeyle bitiş katlamaz)


def test_stock_exhaustion_unopened_202_even_if_nobody_opened():
    room, safe, n = _setup('solo')
    room.state.player(0).opened = False
    room.state.player(3).penalty = 101
    room._finish_stock()
    sc = room.state.round_scores
    m = room.state.multiplier
    assert sc[0] == sc[1] == sc[2] == 202 * m
    assert sc[3] == (202 + 101) * m


def test_pair_opener_leftovers_doubled_regardless_of_finish():
    room, safe, n = _setup('solo')
    p = room.state.player(1)
    p.opened = True
    p.opening_mode = 'pairs'
    p.hand = [Tile('a', safe, 7), Tile('b', safe, 9)]     # 16
    room._finish_by_player(0, Tile('fin', safe, 3))
    assert room.state.round_breakdown[1]['base'] == 32        # normal bitiş: x2
    room2, safe2, _ = _setup('solo')
    f = room2.state.player(0)
    f.opening_mode = 'pairs'                                   # bitiren çiftle açmış: çift bitiş
    q = room2.state.player(1)
    q.opened = True
    q.opening_mode = 'pairs'
    q.hand = [Tile('a', safe2, 7), Tile('b', safe2, 9)]
    room2._finish_by_player(0, Tile('fin', safe2, 3))
    assert room2.state.round_breakdown[1]['base'] == 32       # çift açan: x2 (bitiş biçimi katlamaz)


def test_single_hand_finish_is_404():
    room, safe, n = _setup('solo')
    for seat in (1, 2, 3):
        room.state.player(seat).opened = False
    room._finish_by_player(0, Tile('fin', safe, 3), elden_finish=True)
    b = room.state.round_breakdown
    assert room.state.round_scores[0] == -404 * room.state.multiplier
    assert room.state.round_scores[1] == 404 * room.state.multiplier


def test_user_rule_normal_and_okey_finish():
    # Normal bitiş: bitiren −202, açmamış +202, açmış elindeki kadar.
    room, safe, n = _setup('solo')
    room.state.player(1).opened = True
    room.state.player(1).opening_mode = 'series'
    room.state.player(2).opened = False
    room._finish_by_player(0, Tile('fin', safe, 3))
    b = room.state.round_breakdown
    m = room.state.multiplier
    assert room.state.round_scores[0] == -202 * m
    assert b[1]['base'] == n + n + 1
    assert b[2]['base'] == 202
    # Okeyle bitiş: bitiren −404, açmamış +404, açmış yine elindeki kadar.
    room2, safe2, n2 = _setup('solo')
    room2.state.player(1).opened = True
    room2.state.player(1).opening_mode = 'series'
    room2.state.player(2).opened = False
    j = room2.state.joker
    room2._finish_by_player(0, Tile('okey-fin', j.joker_color, j.joker_number))
    b2 = room2.state.round_breakdown
    assert room2.state.round_scores[0] == -404 * room2.state.multiplier
    assert b2[1]['base'] == n2 + n2 + 1
    assert b2[2]['base'] == 404


def test_single_hand_okey_finish_is_808():
    room, safe, n = _setup('solo')
    for seat in (1, 2, 3):
        room.state.player(seat).opened = False
    j = room.state.joker
    room._finish_by_player(0, Tile('okey-fin', j.joker_color, j.joker_number), elden_finish=True)
    m = room.state.multiplier
    assert room.state.round_scores[0] == -808 * m
    assert all(room.state.round_scores[s] == 808 * m for s in (1, 2, 3))


def test_single_hand_finish_opened_rivals_write_their_hand():
    # Kullanıcı kuralı: elden bitişte açmayan 404, açan elinde ne kaldıysa o
    # (seri: kalan, çift: kalan x2); bitiş katsayısı açanı katlamaz.
    room, safe, n = _setup('solo')
    s = room.state.player(1)
    s.opened = True
    s.opening_mode = 'series'
    s.penalty = 0
    s.hand = [Tile('a', safe, 10), Tile('b', safe, 12)]          # 22
    c = room.state.player(2)
    c.opened = True
    c.opening_mode = 'pairs'
    c.penalty = 0
    c.hand = [Tile('c', safe, 7), Tile('d', safe, 8)]            # 15 -> 30
    room.state.player(3).opened = False
    room.state.player(3).penalty = 0
    room._finish_by_player(0, Tile('fin', safe, 3), elden_finish=True)
    m = room.state.multiplier
    sc = room.state.round_scores
    assert sc[0] == -404 * m
    assert sc[1] == 22 * m
    assert sc[2] == 30 * m
    assert sc[3] == 404 * m


def test_turbo_does_not_multiply_points_single_hand_finish_404():
    # Kullanıcı: okeyle bitmeden elden bitişte açmayan 404 yazar; Turbo x2 puanı
    # katlamaz (808 değil), turbo yalnız para hesabındadır.
    room, safe, n = _setup('solo')
    room.state.multiplier = 2
    for seat in (1, 2, 3):
        room.state.player(seat).opened = False
        room.state.player(seat).penalty = 0
    room._finish_by_player(0, Tile('fin', safe, 3), elden_finish=True)
    sc = room.state.round_scores
    assert sc[0] == -404
    assert sc[1] == sc[2] == sc[3] == 404
    assert room.state.round_finish_flags['joker_finish'] is False
