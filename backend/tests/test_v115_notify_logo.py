"""Bildirimlerde orijinal OKEYX logosu."""
from fastapi.testclient import TestClient

from app.api import ops_extra
from app.main import app


def test_logo_endpoint_serves_jpeg():
    r = TestClient(app).get('/api/brand/notify-logo.jpg')
    assert r.status_code == 200 and r.headers['content-type'] == 'image/jpeg'
    assert r.content[:2] == b'\xff\xd8' and len(r.content) < 60_000


def test_logo_url_needs_public_https(monkeypatch):
    monkeypatch.delenv('OKEYX_PUBLIC_URL', raising=False)
    monkeypatch.delenv('RENDER_EXTERNAL_URL', raising=False)
    assert ops_extra.notify_logo_url() == ''
    monkeypatch.setenv('RENDER_EXTERNAL_URL', 'https://okeyx-mp-eu.onrender.com/')
    assert ops_extra.notify_logo_url() == 'https://okeyx-mp-eu.onrender.com/api/brand/notify-logo.jpg'
