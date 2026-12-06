import asyncio
from app.api import game as G
from app.api.game import ROOMS, ROOM_META, _settle_if_finished
from app.services.game_runtime import Room


def _room(turbo, mult, scores):
    rid = f'pay-{turbo}-{mult}'
    r = Room(seed=7, random_starter=False)
    r.state.turbo = turbo
    r.state.multiplier = mult
    r.state.entry_fee = 1000
    r.state.match_finished = True
    r.state.total_scores = scores
    r.state.round_breakdown = {s: {'remaining_points': 0} for s in range(4)}
    ROOMS[rid] = r
    m = G._ensure_meta(rid)
    m['player_ids'] = {}
    return rid


def _deltas(rid):
    st = ROOM_META[rid]['settlement']
    return {row['seat']: row['gross_delta'] for row in st['rankings']}, st


def test_turbo_uses_finishing_multiplier():
    for mult in (5, 10, 15):
        rid = _room(True, mult, {0: -101, 1: 20, 2: 10, 3: 80})
        _settle_if_finished(rid)
        d, st = _deltas(rid)
        assert st['multiplier'] == mult
        assert d[0] == int(1000 * (mult + 2.5))
        assert d[2] == 2500   # 10 puan -> 2., sabit telafi
        assert d[1] == -1000 * mult and d[3] == -1000 * mult


def test_pair_opener_with_40_left_ranks_last():
    # 40 kalan çift açan = 80 puan; 10 ve 20 kalanların arkasında.
    rid = _room(False, 1, {0: -101, 1: 20, 2: 10, 3: 80})
    _settle_if_finished(rid)
    order = [row['seat'] for row in ROOM_META[rid]['settlement']['rankings']]
    assert order == [0, 2, 1, 3]
    d, _ = _deltas(rid)
    assert d[0] == 3000 and d[1] == d[2] == d[3] == -1000


def test_turbo_three_hands_sums_each_hand_multiplier():
    rid = _room(True, 6, {0: -101, 1: 20, 2: 10, 3: 80})
    ROOMS[rid].state.round_history = [
        {'round_index': 1, 'multiplier': 7, 'cancelled': False, 'breakdown': {}},
        {'round_index': 2, 'multiplier': 4, 'cancelled': False, 'breakdown': {}},
        {'round_index': 3, 'cancelled': False, 'breakdown': {'0': {'multiplier': 5}}},
        {'round_index': 4, 'multiplier': 9, 'cancelled': True, 'breakdown': {}},
    ]
    _settle_if_finished(rid)
    d, st = _deltas(rid)
    assert st['multiplier'] == 16 and st['hand_multipliers'] == [7, 4, 5]
    assert d[0] == int(1000 * (16 + 2.5))   # 2,5 maç başına bir kez
    assert d[2] == 2500
    assert d[1] == -16000 and d[3] == -16000
