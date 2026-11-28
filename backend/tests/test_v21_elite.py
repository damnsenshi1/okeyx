from pathlib import Path
from app.services.account_store import AccountStore
from app.services.phase4_service import Phase4Service


def _svc(tmp_path: Path):
    store = AccountStore(tmp_path / 'a.json')
    store.ensure('p1', 'p1', None, None, is_guest=False)
    return store, Phase4Service(store)


def test_elite_level_follows_paid_amount_only(tmp_path):
    store, svc = _svc(tmp_path)
    with store._lock:
        a = svc._ensure_account('p1')
        assert svc._vip_view(a)['level'] == 0          # hiç alışveriş yok
        a['vip']['lifetime_spend_minor'] = 10_000       # 100 TL -> 1000 puan
        v = svc._vip_view(a)
        assert v['elite_points'] == 1000 and v['level'] == 2 and v['tier'] == 'Bronze'
        a['vip']['lifetime_spend_minor'] = 600_000      # 6000 TL -> 60000 puan
        v = svc._vip_view(a)
        assert v['level'] == 9 and v['tier'] == 'Silver' and v['no_rule_advantage'] is True
