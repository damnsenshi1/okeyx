"""Denetim 14.12 (kritik): kimliksiz /api/account/bootstrap canlıda kapalı."""
import uuid

from fastapi.testclient import TestClient

from app.api import account as A
from app.main import app


def test_guest_bootstrap_closed_in_production(monkeypatch):
    monkeypatch.delenv('OKEYX_GUEST_BOOTSTRAP', raising=False)
    monkeypatch.delenv('OKEYX_SIM', raising=False)
    monkeypatch.setattr(A.settings, 'local_dev_mode', False)
    r = TestClient(app).post('/api/account/bootstrap', json={'player_id': 'saldiri-' + uuid.uuid4().hex[:8], 'name': 'x'})
    assert r.status_code == 404
    assert 'session_token' not in r.text


def test_guest_bootstrap_open_for_isolated_sim(monkeypatch):
    monkeypatch.delenv('OKEYX_GUEST_BOOTSTRAP', raising=False)
    monkeypatch.setenv('OKEYX_SIM', '1')
    assert A._guest_bootstrap_allowed() is True
