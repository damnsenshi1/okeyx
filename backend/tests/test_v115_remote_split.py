"""Madde 0: Supabase senkronunda şans kayıtları saatlik ayrı satırlarda; birleşince kayıp yok."""
from app.services.remote_store import split_state, merge_state, digest
from app.services.phase4_service import _slim_old_rng


def _ev(i, at):
    return {'id': f'e{i}', 'game': 'slot', 'wager_coins': 10, 'payout_coins': 5, 'created_at': at, 'outcome': {'action': 'spin', 'reels': [1, 2, 3]}}


def test_rng_events_split_into_hourly_rows_and_merge_back():
    events = [_ev(i, 1_000_000 + i * 600) for i in range(30)]  # ~5 saat
    data = {'accounts': {'p1': {'id': 'p1'}}, 'phase4': {'config': {'v': 1}, 'rng_events': events}}
    rows = split_state(data)
    assert rows['global:phase4'] == {'_split': 1} and rows['p4:config'] == {'v': 1}
    rng_rows = [k for k in rows if k.startswith('rng:')]
    assert len(rng_rows) >= 5
    back = merge_state(rows, {'accounts': {}})
    assert [e['id'] for e in back['phase4']['rng_events']] == [e['id'] for e in events]
    assert back['phase4']['config'] == {'v': 1}


def test_new_spin_changes_only_current_hour_row():
    events = [_ev(i, 1_000_000 + i * 600) for i in range(30)]
    before = split_state({'accounts': {}, 'phase4': {'config': {}, 'rng_events': events}})
    after = split_state({'accounts': {}, 'phase4': {'config': {}, 'rng_events': events + [_ev(99, 1_000_000 + 29 * 600 + 5)]}})
    changed = [k for k in after if digest(after[k]) != digest(before.get(k))]
    assert len(changed) == 1 and changed[0].startswith('rng:')


def test_old_format_row_still_loads():
    rows = {'global:phase4': {'config': {}, 'rng_events': [_ev(1, 5)]}, 'rng:0': [_ev(2, 10)]}
    back = merge_state(rows, {'accounts': {}})
    assert [e['id'] for e in back['phase4']['rng_events']] == ['e1', 'e2']


def test_old_rng_outcomes_are_slimmed_but_recent_kept():
    events = [_ev(i, i) for i in range(80)]
    _slim_old_rng(events)
    assert events[0]['outcome'] == {'action': 'spin'}
    assert events[-1]['outcome']['reels'] == [1, 2, 3]


def test_spin_does_not_resend_phase4_config():
    base = {'config': {'big': 'x' * 5000}, 'admin_audit': [1, 2], 'slot_daily': {'n': 1}, 'rng_events': []}
    before = split_state({'accounts': {}, 'phase4': base})
    after = split_state({'accounts': {}, 'phase4': {**base, 'slot_daily': {'n': 2}}})
    changed = sorted(k for k in after if digest(after[k]) != digest(before.get(k)))
    assert changed == ['p4:slot_daily']
