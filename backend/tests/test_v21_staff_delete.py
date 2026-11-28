from pathlib import Path
from app.services.account_store import AccountStore
from app.services.phase4_service import Phase4Service


def test_owner_can_delete_player_but_not_self_or_staff(tmp_path: Path):
    store = AccountStore(tmp_path / 'a.json')
    for pid in ('boss', 'mod', 'p1'):
        store.ensure(pid, pid, None, None, is_guest=False)
    svc = Phase4Service(store)
    roles = svc._global().setdefault('staff_roles', {})
    roles['boss'] = 'owner'; roles['mod'] = 'moderator'
    assert svc.staff_delete_account('boss', 'boss')['code'] == 'cannot_delete_self'
    assert svc.staff_delete_account('boss', 'mod')['code'] == 'cannot_delete_staff'
    out = svc.staff_delete_account('boss', 'p1', 'test')
    assert out['ok'] is True and store.get('p1') is None
    assert any(r['action'] == 'account_delete' for r in svc._global()['admin_audit'])
    try:
        svc.staff_delete_account('mod', 'boss')
        assert False
    except PermissionError:
        pass
