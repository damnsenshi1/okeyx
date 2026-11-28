from pathlib import Path
from app.services.account_store import AccountStore


def test_klasik_and_101_leagues_are_separate_and_only_ranked(tmp_path: Path):
    s = AccountStore(tmp_path / 'a.json')
    for pid in ('p1', 'p2'):
        s.ensure(pid, pid, None, None, is_guest=False)
    parts = [{'id': 'p1', 'name': 'p1'}, {'id': 'p2', 'name': 'p2'}]
    s.settle_match(parts, 'p1', 0, 1, {'game_type': 'okey101', 'ranked': True, 'winner_ids': ['p1']})
    s.settle_match(parts, 'p1', 0, 1, {'game_type': 'duz', 'ranked': True, 'winner_ids': ['p1']})
    s.settle_match(parts, 'p1', 0, 1, {'game_type': 'duz', 'ranked': False, 'winner_ids': ['p1']})
    ml = s.get('p1')['mode_leagues']
    assert ml['okey101']['points'] == 30 and ml['okey101']['games'] == 1
    assert ml['duz']['points'] == 30 and ml['duz']['games'] == 1
    assert s.get('p2')['mode_leagues']['duz']['wins'] == 0
