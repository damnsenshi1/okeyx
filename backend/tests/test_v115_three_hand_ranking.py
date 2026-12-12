"""Madde 41: üç elli maçta sıralama ve ödeme senaryoları (eşitlik, iptal el, eşli, standart)."""
from app.api import game as G
from app.api.game import ROOMS, ROOM_META, _settle_if_finished
from app.services.game_runtime import Room

_seq = [0]


def _room(turbo, scores, *, mult=1, remaining=None, history=None, team='solo'):
    _seq[0] += 1
    rid = f'three-{_seq[0]}'
    r = Room(seed=11, random_starter=False)
    r.state.turbo = turbo
    r.state.multiplier = mult
    r.state.entry_fee = 1000
    r.state.match_finished = True
    r.state.total_scores = scores
    r.state.team_mode = team
    rem = remaining or {s: 0 for s in range(4)}
    r.state.round_breakdown = {s: {'remaining_points': rem[s]} for s in range(4)}
    if history is not None:
        r.state.round_history = history
    ROOMS[rid] = r
    G._ensure_meta(rid)['player_ids'] = {}
    return rid


def _settle(rid):
    _settle_if_finished(rid)
    st = ROOM_META[rid]['settlement']
    return [row['seat'] for row in st['rankings']], {row['seat']: row['gross_delta'] for row in st['rankings']}, st


def test_tied_totals_break_on_fewer_remaining_points():
    # 1 ve 2 aynı toplamda: elinde az puan kalan önde.
    order, d, _ = _settle(_room(False, {0: -50, 1: 120, 2: 120, 3: 300}, remaining={0: 0, 1: 30, 2: 12, 3: 40}))
    assert order == [0, 2, 1, 3]
    assert d == {0: 3000, 1: -1000, 2: -1000, 3: -1000}


def test_full_tie_is_deterministic_by_seat():
    order, _, _ = _settle(_room(False, {0: 60, 1: 60, 2: 60, 3: 60}, remaining={0: 5, 1: 5, 2: 5, 3: 5}))
    assert order == [0, 1, 2, 3]


def test_tie_for_first_in_turbo_pays_exactly_one_winner_and_one_second():
    hist = [
        {'round_index': 1, 'multiplier': 3, 'cancelled': False, 'breakdown': {}},
        {'round_index': 2, 'multiplier': 2, 'cancelled': False, 'breakdown': {}},
        {'round_index': 3, 'multiplier': 4, 'cancelled': False, 'breakdown': {}},
    ]
    order, d, st = _settle(_room(True, {0: 40, 1: 40, 2: 200, 3: 90}, remaining={0: 8, 1: 3, 2: 0, 3: 0}, history=hist))
    assert st['multiplier'] == 9
    assert order[:2] == [1, 0]                 # eşitlikte az kalan birinci
    assert d[1] == int(1000 * (9 + 2.5)) and d[0] == 2500
    assert d[3] == -9000 and d[2] == -9000


def test_cancelled_hand_is_not_counted_and_all_cancelled_falls_back():
    hist = [
        {'round_index': 1, 'multiplier': 5, 'cancelled': True, 'breakdown': {}},
        {'round_index': 2, 'multiplier': 6, 'cancelled': False, 'breakdown': {}},
    ]
    _, _, st = _settle(_room(True, {0: -101, 1: 20, 2: 10, 3: 80}, mult=6, history=hist))
    assert st['hand_multipliers'] == [6] and st['multiplier'] == 6


def test_standard_three_hands_is_zero_sum_and_stake_only():
    _, d, st = _settle(_room(False, {0: 150, 1: -30, 2: 400, 3: 90}))
    assert sum(d.values()) == 0
    assert d[1] == 3000 and all(d[s] == -1000 for s in (0, 2, 3))
    assert st.get('status') != 'blocked'


def test_paired_three_hands_team_with_lower_total_wins():
    # Eşli: 0+2 ve 1+3 takım; toplamı düşük takım kazanır, sıfır toplamlı.
    _, d, _ = _settle(_room(False, {0: 50, 1: 10, 2: 60, 3: 20}, team='paired'))
    assert sum(d.values()) == 0
    assert d[1] > 0 and d[3] > 0 and d[0] < 0 and d[2] < 0
