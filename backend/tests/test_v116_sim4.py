"""1.1.16: 4 kişi testi — yalıtılmış süreçte tüm senaryolar geçmeli."""
from app.services import sim4


def test_sim4_all_pass():
    out = sim4.run_isolated(timeout=240)
    report = sim4.format_report(out)
    print(report)
    bad = [r for r in out.get('results', []) if r['status'] != sim4.PASS]
    assert out.get('results'), report
    assert not bad, report


def test_isolated_env_strips_secrets(monkeypatch, tmp_path):
    monkeypatch.setenv('SUPABASE_SERVICE_ROLE_KEY', 'gizli')
    monkeypatch.setenv('FCM_SERVICE_ACCOUNT_JSON', '{}')
    env = sim4._isolated_env(str(tmp_path))
    assert env['SUPABASE_SERVICE_ROLE_KEY'] == '' and env['FCM_SERVICE_ACCOUNT_JSON'] == ''
    assert env['OKEYX_DATA_PATH'].startswith(str(tmp_path))


def test_staff_sim4_requires_staff(tmp_path):
    from fastapi.testclient import TestClient
    from app.main import app
    r = TestClient(app).post('/api/phase4/staff/sim4', json={'actor_id': 'yok'})
    assert r.status_code in (401, 403, 404)
