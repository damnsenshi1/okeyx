"""Madde 20: panelden bildirim: hedef kitle, zamanlama, günlük sınır, iptal,
gönderim/telefon/açılma istatistikleri, yetkisiz yetkili kullanamaz."""
import time

from fastapi.testclient import TestClient

from app.main import app
from app.services import broadcasts as BC
from app.services.account_store import AccountStore, STORE


def _store(tmp_path):
    s = AccountStore(tmp_path / 's.json')
    now = time.time()
    for pid, seen, vip in (('a', now, 0), ('b', now - 10 * 86400, 2), ('c', now, 0)):
        s.ensure(pid, pid, None, None, is_guest=False)
        s._data['accounts'][pid]['last_seen'] = seen
        s._data['accounts'][pid].setdefault('vip', {})['level'] = vip
    return s


def test_schedule_send_stats_and_open(tmp_path):
    s = _store(tmp_path)
    out = BC.create(s, 'yetkili', 'Hafta sonu etkinliği', 'Turbo masalarda çift XP!', 'inactive_7', time.time() + 3600)
    assert out['ok']
    bid = out['broadcast']['id']
    assert BC.process_due(s) == 0  # vakti gelmedi
    pushed = []
    assert BC.process_due(s, push=lambda *a: pushed.append(a) or 1, now=time.time() + 3700) == 1
    b = BC.listing(s)['broadcasts'][0]
    assert b['status'] == 'sent' and b['stats']['targets'] == 1 and b['stats']['in_app'] == 1 and b['stats']['push'] == 1
    n = s.get('b')['notifications'][0]
    assert n['data']['broadcast_id'] == bid and not s.get('a').get('notifications')
    s.mark_notification_read('b', n['id'])
    assert BC.listing(s)['broadcasts'][0]['stats']['opened'] == 1


def test_validation_limit_and_cancel(tmp_path):
    s = _store(tmp_path)
    assert BC.create(s, 'y', '', 'x', 'all')['code'] == 'broadcast_text_required'
    assert BC.create(s, 'y', 'Başlık', 'Metin', 'kimse')['code'] == 'broadcast_audience_invalid'
    assert BC.create(s, 'y', 'Başlık', 'Metin', 'all', time.time() - 3600)['code'] == 'broadcast_time_past'
    ids = [BC.create(s, 'y', f'B{i}', 'Metin', 'all', time.time() + 60)['broadcast']['id'] for i in range(BC.DAILY_LIMIT)]
    assert BC.create(s, 'y', 'Fazla', 'Metin', 'all', time.time() + 60)['code'] == 'broadcast_daily_limit'
    assert BC.cancel(s, ids[0])['ok']
    assert BC.process_due(s, now=time.time() + 120) == BC.DAILY_LIMIT - 1


def test_non_staff_cannot_broadcast():
    client = TestClient(app, raise_server_exceptions=False)
    STORE.ensure('bc-oyuncu', 'O', None, None, is_guest=False)
    STORE._data['accounts']['bc-oyuncu']['session_token'] = 'T'
    r = client.post('/api/phase4/staff/broadcasts', json={'actor_id': 'bc-oyuncu', 'title': 'Selam', 'body': 'Herkese'}, headers={'x-account-token': 'T'})
    assert r.status_code == 403
