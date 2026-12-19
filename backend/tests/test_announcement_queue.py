from concurrent.futures import ThreadPoolExecutor
import pytest
from app.services import announcements as A
from app.services.account_store import AccountStore, push_allowed
from app.services.phase4_service import Phase4Service


def test_draft_schedule_cancel_dedupe_and_opens(tmp_path, monkeypatch):
    now = 20000 * 86400 + 8 * 3600
    monkeypatch.setattr(A, '_now', lambda: now)
    store = AccountStore(tmp_path/'local.json', local_only=True)
    svc = Phase4Service(store)
    for pid in ('one','two','three'):
        store.ensure(pid, pid, is_guest=pid!='three')
    store._data['accounts']['two']['notification_prefs'] = {'event':False}
    assert not push_allowed(store.get('two'), 'announcement', now)
    payload = dict(action='draft',title='Test',message='Local test',at=now+60,target='guest')
    with pytest.raises(PermissionError):
        A.manage(svc,'one',payload)
    monkeypatch.setattr(svc,'require_staff',lambda actor,role: True)
    assert not A.manage(svc,'owner',dict(payload,at=now+12*3600))['ok']
    first = A.manage(svc,'owner',payload)['notice']
    assert A.deliver(store,now+60) == 0
    second = A.manage(svc,'owner',dict(first,action='draft',title='New'))['notice']
    assert not A.manage(svc,'owner',dict(first,action='schedule'))['ok']
    assert A.manage(svc,'owner',dict(second,action='schedule'))['ok']
    assert A.deliver(store,now) == 0
    with ThreadPoolExecutor(3) as pool:
        assert sum(pool.map(lambda _: A.deliver(store,now+61),range(3))) == 1
    for pid in ('two','three'):
        assert not store.get(pid)['notifications']
    nid = store.get('one')['notifications'][0]['id']
    assert store.mark_notification_read('one',nid)
    assert store.mark_notification_read('one',nid)
    assert A.public_rows(store)[0]['opened'] == 1
    draft = A.manage(svc,'owner',payload)['notice']
    assert A.manage(svc,'owner',dict(draft,action='cancel'))['ok']
    assert A.deliver(store,now+70) == 0
