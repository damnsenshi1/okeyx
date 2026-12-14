"""Sahip kararları 14.12:
• Klasik: herkes eşit puandaysa ücretler iade, en iyi puanda eşitlikte pot paylaşılır.
• Turbo: altını yetmeyenden tahsil edilemeyen kısım kazananlara ödenmez (yoktan altın yok)."""
import uuid

from app.api import game as G
from app.services.account_store import STORE
from app.services.game_runtime import new_room


def _table(variant, fee, rounds, turbo=False, chips=100000):
    r = new_room(variant=variant, entry_fee=fee, max_rounds=rounds, turbo=turbo, room_name='t', waiting=turbo)
    rid = r.state.room_id
    m = G._ensure_meta(rid)
    m['legacy'] = False
    tag = uuid.uuid4().hex[:6]
    pids = [f'{tag}-p{i}' for i in range(4)]
    for s, pid in enumerate(pids):
        STORE.ensure(pid, f'P{s}', None, None, is_guest=False)
        STORE.sync_local_wallet(pid, chips, 0)
        G._bind_human(rid, s, pid, f'P{s}')
    return r, rid, m, pids


def test_klasik_all_zero_is_refund_not_seat_zero_win():
    r, rid, m, pids = _table('duz', 1000, 1)
    before = [STORE.get(p)['chips'] for p in pids]
    r.state.stock = []
    r._finish_stock()
    G._settle_if_finished(rid)
    st = m['settlement']
    assert st['winner_seat'] is None
    assert all(x['delta'] == 0 for x in st['rankings'])
    assert [STORE.get(p)['chips'] for p in pids] == before


def test_klasik_tie_on_top_splits_pot():
    r, rid, m, pids = _table('duz', 1000, 1)
    st = r.state
    st.started = True
    st.phase = 'finished'
    st.match_finished = True
    st.total_scores = {0: 4, 1: 4, 2: 6, 3: 9}
    st.round_breakdown = {s: {'opened': True, 'remaining_points': 0} for s in range(4)}
    G._settle_if_finished(rid)
    rows = {x['seat']: x for x in m['settlement']['rankings']}
    assert rows[0]['gross_delta'] == rows[1]['gross_delta'] == 1000
    assert rows[2]['delta'] == rows[3]['delta'] == -1000


def test_turbo_shortfall_is_not_minted():
    r, rid, m, pids = _table('non_fold', 10000, 3, turbo=True)
    assert G._charge_entries(rid)[0]
    before = sum(STORE.get(p)['chips'] for p in pids)
    st = r.state
    st.started = True
    st.phase = 'finished'
    st.match_finished = True
    st.total_scores = {0: -202, 1: 50, 2: 300, 3: 400}
    st.round_history = [{'round_index': i, 'multiplier': 11, 'cancelled': False, 'breakdown': {}} for i in (1, 2, 3)]
    st.round_breakdown = {s: {'opened': True, 'remaining_points': 0} for s in range(4)}
    G._settle_if_finished(rid)
    after = sum(STORE.get(p)['chips'] for p in pids)
    s = m['settlement']
    assert s['shortfall'] > 0
    # Kazananlara ödenen, kaybedenlerden toplanandan fazla olamaz.
    assert after <= before
    assert after + s['house_fee'] == before
