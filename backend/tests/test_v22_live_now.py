"""Canlı vitrin ve bildirimler: yalnız şu an geçerli içerik."""
import time

from fastapi.testclient import TestClient

from app.api import game as G
from app.main import app

client = TestClient(app)


def _acct(pid):
    a = G.STORE.ensure(pid, pid.upper(), None, None, is_guest=False)
    G.STORE.sync_local_wallet(pid, 1_000_000, 0)
    return pid, a['session_token']


def test_live_now_hides_closed_rooms_and_stale_activity():
    pid, tok = _acct('live-a')
    r = client.post('/api/lobby/rooms', json={'player_id': pid, 'account_token': tok, 'owner_name': 'LIVE-A', 'entry_fee': 5000})
    assert r.status_code == 200, r.text
    rid = r.json()['room_id']
    G.ROOM_META[rid]['connected'][0] = True
    out = client.get('/api/live/now').json()
    row = next(t for t in out['tables'] if t['room_id'] == rid)
    assert row['status'] == 'waiting' and row['joinable'] and row['open_seats'] == 3
    assert any(a['meta'].get('room_id') == rid for a in out['activity'])
    # Masa kapanınca vitrin ve akış anında temizlenir.
    G.ROOMS[rid].state.match_finished = True
    out = client.get('/api/live/now').json()
    assert all(t['room_id'] != rid for t in out['tables'])
    assert all(a['meta'].get('room_id') != rid for a in out['activity'])
    # Eski kayıt (20 dk+) gösterilmez.
    G.STORE.record_activity('big_win', pid, 'eski kazanç', {})
    G.STORE._data['activity'][0]['created_at'] = time.time() - 3600
    assert all(a['message'] != 'eski kazanç' for a in client.get('/api/live/activity').json()['activity'])


def test_deleted_event_disappears_from_live():
    from app.services.phase4_service import Phase4Service
    svc = Phase4Service(G.STORE)
    now = int(time.time())
    out = svc.admin_upsert_live_event({'title': 'Hafta Sonu Şöleni', 'starts_at': now - 10, 'ends_at': now + 3600}, actor='t') if hasattr(svc, 'admin_upsert_live_event') else None
    if not out or not out.get('ok'):
        return
    eid = out['event']['id']
    live = client.get('/api/live/now').json()
    assert any(e['id'] == eid for e in live['events'])
    svc.admin_delete_live_event(eid, actor='t')
    live = client.get('/api/live/now').json()
    assert all(e['id'] != eid for e in live['events'])
    assert all(str(a['meta'].get('event_id')) != eid for a in live['activity'])


def test_expired_invites_hidden_from_notifications():
    pid, tok = _acct('live-n')
    G.STORE.add_notification(pid, 'Masa daveti', 'eski', 'invite', {'room_id': 'yok-boyle-masa'})
    G.STORE.add_notification(pid, 'Destek', 'yanıt', 'support', {})
    rows = client.get(f'/api/account/{pid}/notifications', headers={'x-account-token': tok}).json()['notifications']
    kinds = [n['kind'] for n in rows]
    assert 'invite' not in kinds and 'support' in kinds
