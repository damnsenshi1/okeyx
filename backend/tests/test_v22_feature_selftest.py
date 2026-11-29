"""Sistem testi: tüm özellik kontrolleri geçer ve gerçek depoya dokunmaz."""
from app.services.account_store import STORE
from app.services.feature_selftest import run_feature_checks


def test_feature_checks_all_pass_and_leave_no_trace():
    before_accounts = set(STORE._data.get('accounts', {}))
    from app.api import game as G
    rooms_before = set(G.ROOMS)
    checks = run_feature_checks()
    failed = [c for c in checks if not c['ok']]
    assert not failed, failed
    assert len(checks) >= 20
    assert set(STORE._data.get('accounts', {})) == before_accounts      # gerçek depoya hesap eklenmedi
    assert set(G.ROOMS) == rooms_before                                  # geçici masa kaldırıldı
