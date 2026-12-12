"""1.1.15 bildirim sistemi: tek okundu/sil/temizle, gruplama, tercih ve sessiz saat, push sınırı."""
from __future__ import annotations

from pathlib import Path

from app.api import account, ops_extra
from app.services import account_store as acs
from app.services.account_store import AccountStore, push_allowed


def _store(tmp_path: Path) -> AccountStore:
    s = AccountStore(tmp_path / 'accounts.json')
    s.ensure('p1', name='Ali', is_guest=True)
    s.ensure('p2', name='Veli', is_guest=True)
    return s


def _ts(hour: int) -> float:
    # Istanbul saati -> UTC epoch (sabit +3)
    return (hour - 3) % 24 * 3600 + 86400 * 20000


def test_single_read_delete_and_clear(tmp_path):
    s = _store(tmp_path)
    a = s.add_notification('p1', 'A', 'a', 'friend')
    b = s.add_notification('p1', 'B', 'b', 'info')
    assert s.mark_notification_read('p1', a['id'])
    rows = {n['id']: n for n in s.get('p1')['notifications']}
    assert rows[a['id']]['read'] and not rows[b['id']]['read']
    assert s.delete_notification('p1', b['id'])
    assert b['id'] not in {n['id'] for n in s.get('p1')['notifications']}
    assert not s.delete_notification('p1', 'yok')
    s.add_notification('p1', 'C', 'c', 'info')
    assert s.clear_notifications('p1', only_read=True) == 1  # yalnız okunmuş A gider
    assert len(s.get('p1')['notifications']) == 1
    s.clear_notifications('p1')
    assert s.get('p1')['notifications'] == []


def test_clear_keeps_pending_friend_request(tmp_path):
    s = _store(tmp_path)
    s.request_friend('p2', 'p1')
    s.add_notification('p1', 'X', 'x', 'info')
    s.clear_notifications('p1')
    kinds = [n['kind'] for n in s.get('p1')['notifications']]
    assert kinds == ['friend_request']


def test_gifts_from_same_sender_group_into_one_row_and_push_once(tmp_path):
    s = _store(tmp_path)
    pushes = []
    s.push_hook = lambda pid, t, m, d: pushes.append(d)
    for _ in range(3):
        s.add_notification('p1', 'Yeni hediye', 'Veli sana Gül gönderdi.', 'gift_received', {'from_id': 'p2', 'group': 'gift:p2'})
    rows = [n for n in s.get('p1')['notifications'] if n['kind'] == 'gift_received']
    assert len(rows) == 1 and rows[0]['data']['count'] == 3 and 'Toplam 3' in rows[0]['message']
    import time
    time.sleep(0.2)
    assert len(pushes) == 1 and pushes[0]['nid'] == rows[0]['id']


def test_social_transfer_goes_through_core_and_groups(tmp_path):
    s = _store(tmp_path)
    s.credit('p2', 5_000_000)
    s.request_friend('p2', 'p1')
    s.accept_friend('p1', 'p2')
    # cevaplanan istek zilde bekleyen buton olarak kalmaz
    assert all(n['read'] for n in s.get('p1')['notifications'] if n['kind'] == 'friend_request')
    assert s.transfer_coins('p2', 'p1', 1000)['ok']
    assert s.transfer_coins('p2', 'p1', 2500)['ok']
    rows = [n for n in s.get('p1')['notifications'] if n['kind'] == 'social_transfer']
    assert len(rows) == 1 and rows[0]['data']['count'] == 2
    assert rows[0]['message'] == 'Veli sana toplam 3.500 altın gönderdi (2 kez).'


def test_push_policy_prefs_and_quiet_hours():
    acc = {'notification_prefs': {}}
    assert push_allowed(acc, 'invite', _ts(2))          # sosyal: gece de çalar
    assert not push_allowed(acc, 'event', _ts(2))       # tanıtım: gece susar
    assert push_allowed(acc, 'event', _ts(14))
    assert not push_allowed(acc, 'level', _ts(14))      # push türü değil
    acc = {'notification_prefs': {'gift': False}}
    assert not push_allowed(acc, 'gift_received', _ts(14))
    assert not push_allowed(acc, 'social_transfer', _ts(14))
    acc = {'notification_prefs': {'dnd': True}}
    assert not push_allowed(acc, 'invite', _ts(3)) and push_allowed(acc, 'invite', _ts(12))
    assert push_allowed(acc, 'support', _ts(3))         # destek yanıtı hep gelir
    acc = {'notification_prefs': {'quiet': False}}
    assert push_allowed(acc, 'event', _ts(2))
    acc = {'notification_prefs': {'push': False}}
    assert not push_allowed(acc, 'friend_request', _ts(14))


def test_push_rate_limit():
    ops_extra._PUSH_LOG.clear()
    assert ops_extra._push_rate_ok('z', 'invite', 'r1')
    assert not ops_extra._push_rate_ok('z', 'invite', 'r1')   # aynı davet 90 sn içinde ikinci kez çalmaz
    for i in range(11):
        assert ops_extra._push_rate_ok('z', 'friend', f'u{i}')
    assert not ops_extra._push_rate_ok('z', 'friend', 'yeni')  # saatte 12 sınırı
    assert ops_extra._push_rate_ok('z', 'support', 't')        # destek sınırsız


def test_list_endpoint_marks_push_eligibility(tmp_path, monkeypatch):
    s = _store(tmp_path)
    monkeypatch.setattr(account, 'STORE', s)
    s.set_notification_prefs('p1', {'friend': False})
    s.add_notification('p1', 'F', 'f', 'friend')
    s.add_notification('p1', 'I', 'i', 'support')
    tok = s.get('p1')['session_token']
    out = account.notifications('p1', x_account_token=tok)
    by = {n['kind']: n for n in out['notifications']}
    assert by['friend']['push'] is False and by['support']['push'] is True
    assert account.read_notification('p1', by['friend']['id'], x_account_token=tok)['ok']
    assert account.delete_notification('p1', by['support']['id'], x_account_token=tok)['ok']
    assert account.clear_notifications('p1', only_read=False, x_account_token=tok)['ok']
