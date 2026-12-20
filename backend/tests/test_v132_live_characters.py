"""Canlı karakterler mağazaya eklenir; mevcut mağazaya dokunmadan göç eder."""
from app.services.account_store import AccountStore
from app.services.phase4_service import Phase4Service, LIVE_CHARACTERS_2026_12

IDS = {x['id'] for x in LIVE_CHARACTERS_2026_12}


def test_live_characters_in_catalog(tmp_path):
    s = AccountStore(tmp_path / 's.json')
    svc = Phase4Service(s)
    ids = {str(c.get('id')) for c in svc._global()['config']['cosmetics']}
    assert IDS <= ids
    for c in svc._global()['config']['cosmetics']:
        if c['id'] in IDS:
            assert c['category'] == 'avatar' and int(c['price']) > 0


def test_migration_keeps_existing_prices(tmp_path):
    s = AccountStore(tmp_path / 's.json')
    svc = Phase4Service(s)
    cfg = svc._global()['config']
    cfg['cosmetics'] = [c for c in cfg['cosmetics'] if c['id'] not in IDS]
    first = cfg['cosmetics'][0]
    first['price'] = 12345
    cfg['live_characters_2026_12'] = 0
    svc2 = Phase4Service(s)
    cfg2 = svc2._global()['config']
    assert IDS <= {c['id'] for c in cfg2['cosmetics']}
    assert next(c for c in cfg2['cosmetics'] if c['id'] == first['id'])['price'] == 12345
