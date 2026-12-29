"""v47: 101'de kimse açmazsa masa ücreti iadesi; yüksek masa ücretleri."""
import pytest

from app.api import game as G
from app.api.game import ROOMS, _settle_if_finished
from app.services.account_store import AccountStore
from app.services.game_runtime import Room


@pytest.fixture()
def store(tmp_path, monkeypatch):
    s = AccountStore(tmp_path / 'r.json')
    for pid in ('a', 'b', 'c', 'd'):
        s.ensure(pid, pid, None, None, is_guest=False)
        s._data['accounts'][pid]['chips'] = 100_000_000
    s._save()
    monkeypatch.setattr(G, 'STORE', s)
    return s


def _room(rid, *, opened_seat=None, turbo=False, fee=1_000_000):
    r = Room(seed=5, random_starter=False)
    r.state.entry_fee = fee
    r.state.turbo = turbo
    r.state.total_scores = {0: 202, 1: 202, 2: 202, 3: 202} if opened_seat is None else {0: 202, 1: 40, 2: 202, 3: 202}
    r.state.round_breakdown = {s: {'remaining_points': 0} for s in range(4)}
    r.state.round_history = [{
        'round_index': 1, 'reason': 'stock_empty', 'winner_seat': None, 'cancelled': False,
        'breakdown': {str(s): {'opened': s == opened_seat} for s in range(4)},
    }]
    r.state.match_finished = True
    ROOMS[rid] = r
    m = G._ensure_meta(rid)
    m['player_ids'] = {0: 'a', 1: 'b', 2: 'c', 3: 'd'}
    for seat in range(4):
        r.state.players[seat].bot = False
    return r, m


@pytest.mark.parametrize('turbo', [False, True])
def test_nobody_opened_everyone_keeps_entry_fee(store, turbo):
    rid = f'refund-{turbo}'
    r, m = _room(rid, turbo=turbo)
    assert G._charge_entries(rid)[0]
    _settle_if_finished(rid)
    st = m['settlement']
    assert st['result_kind'] == 'refund_nobody_opened'
    assert st['winner_seat'] is None and st['winner_seats'] == []
    for pid in 'abcd':
        assert store.get(pid)['chips'] == 100_000_000
        assert not (store.get(pid).get('match_locks') or {})


def test_someone_opened_pays_normally(store):
    rid = 'refund-no'
    r, m = _room(rid, opened_seat=1)
    _settle_if_finished(rid)
    assert m['settlement']['result_kind'] == 'solo'
    assert store.get('b')['chips'] > 100_000_000


def test_high_table_fees_allowed():
    for fee in (250_000, 500_000, 1_000_000, 5_000_000):
        assert fee in G.ALLOWED_ENTRY_FEES
    assert G._required_balance(5_000_000, True) == 50_000_000


def test_balance_cap_one_quadrillion(store):
    from app.services.account_store import CHIPS_CAP
    store._data['accounts']['a']['chips'] = CHIPS_CAP - 10
    store.credit('a', 1_000_000)
    assert store.get('a')['chips'] == CHIPS_CAP


def test_staff_history_includes_admin_panel_actions(store):
    from app.services.community import Community
    c = Community(store)
    store._data.setdefault('phase4', {}).setdefault('staff_roles', {})['a'] = 'owner'
    store._data['phase4'].setdefault('admin_audit', []).append({'actor': 'b', 'action': 'wallet_adjust', 'player_id': 'c', 'amount': 5, 'created_at': 1})
    rows = c.staff_history('a', 'b')
    assert rows and rows[0]['action'] == 'wallet_adjust' and rows[0]['target_name'] == store.get('c')['name']
