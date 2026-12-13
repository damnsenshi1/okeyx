"""1.1.16: sunucu yanıtları gzip ile sıkıştırılır (trafik)."""
from fastapi.testclient import TestClient

from app.main import app


def test_large_json_is_gzipped_when_client_accepts():
    c = TestClient(app)
    r = c.get('/openapi.json', headers={'Accept-Encoding': 'gzip'})
    assert r.status_code == 200
    assert r.headers.get('content-encoding') == 'gzip'
    assert r.json()['openapi']


def test_not_gzipped_without_accept_encoding():
    c = TestClient(app)
    r = c.get('/openapi.json', headers={'Accept-Encoding': 'identity'})
    assert r.headers.get('content-encoding') is None
