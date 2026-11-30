"""/healthz çalışan commit SHA, servis adı, sürüm ve durum döner."""
from fastapi.testclient import TestClient

from app.main import app


def test_healthz_reports_render_commit(monkeypatch):
    monkeypatch.setenv('RENDER_GIT_COMMIT', '47e1c861c0766e280d89660c22dbf731c18df142')
    monkeypatch.setenv('RENDER_SERVICE_NAME', 'okeyx-mp-eu')
    monkeypatch.setenv('RENDER_EXTERNAL_HOSTNAME', 'okeyx-mp-eu.onrender.com')
    monkeypatch.setenv('RENDER_GIT_BRANCH', 'main')
    r = TestClient(app).get('/healthz')
    assert r.status_code == 200
    j = r.json()
    assert j['ok'] is True and j['status'] in ('ok', 'degraded')
    assert j['commit'] == '47e1c861c0766e280d89660c22dbf731c18df142'
    assert j['commit_short'] == '47e1c86'
    assert j['service_name'] == 'okeyx-mp-eu'
    assert j['build']['host'] == 'okeyx-mp-eu.onrender.com' and j['build']['branch'] == 'main'
    assert j['app_version']
    assert 'runtime' in j and 'storage' in j  # eski alanlar korunur


def test_healthz_without_render_env(monkeypatch):
    for k in ('RENDER_GIT_COMMIT', 'GIT_COMMIT', 'RENDER_SERVICE_NAME'):
        monkeypatch.delenv(k, raising=False)
    j = TestClient(app).get('/healthz').json()
    assert j['commit'] == 'unknown' and j['service_name'] == 'local'
