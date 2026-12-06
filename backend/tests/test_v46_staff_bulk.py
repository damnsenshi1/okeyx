"""v46: yönetim paneli toplu oyuncu işlemleri ve emülatör (test) hesap işareti."""
import time

import pytest
from fastapi.testclient import TestClient

from app.api import account as acc_api
from app.main import app
from app.services.account_store import AccountStore
from app.services.community import Community

client = TestClient(app)


@pytest.fixture()
def env(tmp_path, monkeypatch):
    s = AccountStore(tmp_path / 'b.json')
    for pid in ('own', 'mod', 'p1'):
        s.ensure(pid, pid.upper(), None, None, is_guest=False)
    for pid in ('g1', 'g2', 'g3'):
        s.ensure(pid, 'Oyuncu', None, None, is_guest=True)
    s._data['accounts']['g3']['friends'] = ['p1']  # arkadaşı olan misafir "hareketsiz" sayılmaz
    s.mark_emulator('g1')
    s._save()
    monkeypatch.setattr(acc_api, 'STORE', s)
    s._data.setdefault('phase4', {}).setdefault('staff_roles', {}).update({'own': 'owner', 'mod': 'moderator'})
    Community._rate.clear(); Community._last_text.clear()
    return s


def tok(s, pid):
    return {'x-account-token': s.get(pid)['session_token']}


def test_filters_list_idle_guests_and_emulator(env):
    s = env
    r = client.get('/api/staff2/players', params={'actor_id': 'own', 'filter': 'guest_idle'}, headers=tok(s, 'own')).json()
    assert {p['id'] for p in r['players']} == {'g1', 'g2'}
    r = client.get('/api/staff2/players', params={'actor_id': 'own', 'filter': 'emulator'}, headers=tok(s, 'own')).json()
    assert [p['id'] for p in r['players']] == ['g1']
    r = client.get('/api/staff2/players', params={'actor_id': 'own', 'filter': 'named_oyuncu'}, headers=tok(s, 'own')).json()
    assert r['total'] == 3


def test_owner_bulk_delete_skips_staff_and_self(env):
    s = env
    r = client.post('/api/staff2/bulk', json={'actor_id': 'own', 'op': 'delete', 'targets': ['g1', 'g2', 'mod', 'own']}, headers=tok(s, 'own')).json()
    assert r['done'] == 2 and r['failed'] == 2
    assert s.get('g1') is None and s.get('g2') is None
    assert s.get('mod') is not None and s.get('own') is not None


def test_moderator_cannot_bulk_delete(env):
    s = env
    r = client.post('/api/staff2/bulk', json={'actor_id': 'mod', 'op': 'delete', 'targets': ['g1']}, headers=tok(s, 'mod'))
    assert r.status_code == 403
    assert s.get('g1') is not None


def test_bulk_mute(env):
    s = env
    r = client.post('/api/staff2/bulk', json={'actor_id': 'mod', 'op': 'mute', 'targets': ['p1', 'g2'], 'minutes': 30}, headers=tok(s, 'mod')).json()
    assert r['done'] == 2
    assert Community(s).active_sanctions('p1').get('muted') or Community(s).active_sanctions('p1')


def test_role_target_accepts_ox_prefix(env):
    s = env
    c = Community(s)
    pub = str(s.get('p1')['public_id'])
    assert c.resolve_player(pub) == 'p1'
    assert c.resolve_player(pub.lower()) == 'p1'
