"""Denetim 14.12: başkasının engel/arkadaş ilişkisi token olmadan sızmaz."""
from fastapi.testclient import TestClient

from app.api import account as A
from app.main import app


def test_relationship_requires_valid_token(monkeypatch):
    accounts = {'hedef': {'id': 'hedef', 'name': 'Hedef'}, 'meraklı': {'blocked': ['hedef'], 'friends': []}}
    monkeypatch.setattr(A.STORE, 'public', lambda pid: dict(accounts[pid]) if pid in accounts else None)
    monkeypatch.setattr(A.STORE, 'get', lambda pid: accounts.get(pid))
    monkeypatch.setattr(A.STORE, 'verify', lambda pid, tok: pid == 'meraklı' and tok == 'dogru')
    c = TestClient(app)
    assert c.get('/api/account/public/hedef', params={'viewer_id': 'meraklı'}).json()['relationship'] == 'none'
    assert c.get('/api/account/public/hedef', params={'viewer_id': 'meraklı'}, headers={'x-account-token': 'yanlis'}).json()['relationship'] == 'none'
    assert c.get('/api/account/public/hedef', params={'viewer_id': 'meraklı'}, headers={'x-account-token': 'dogru'}).json()['relationship'] == 'blocked'
