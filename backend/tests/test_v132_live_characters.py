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


def test_ad_coin_reward_25k_migrates_live_config(tmp_path):
    s = AccountStore(tmp_path / 's.json')
    svc = Phase4Service(s)
    cfg = svc._global()['config']
    assert int(cfg['rewarded_coin_amount']) == 25_000
    cfg['rewarded_coin_amount'] = 3_500
    cfg['ad_coin_25k_2026_12'] = 0
    assert int(Phase4Service(s)._global()['config']['rewarded_coin_amount']) == 25_000


def test_dec_tile_skins_in_catalog_with_bodies(tmp_path):
    from pathlib import Path
    from app.services.phase4_service import TILES_2026_12
    s = AccountStore(tmp_path / 's.json')
    ids = {c['id'] for c in Phase4Service(s)._global()['config']['cosmetics']}
    tiles = Path(__file__).resolve().parents[2] / 'mobile' / 'assets' / 'tiles'
    for t in TILES_2026_12:
        assert t['id'] in ids
        assert (tiles / f"blank_{t['id'][6:]}.webp").exists(), t['id']


def test_sticker_packs_match_client():
    import re
    from pathlib import Path
    from app.api.game import STICKER_PACKS
    art = (Path(__file__).resolve().parents[2] / 'mobile' / 'lib' / 'design' / 'store_art.dart').read_text(encoding='utf-8')
    for pack, codes in STICKER_PACKS.items():
        m = re.search(r"'%s': \[([^\]]*)\]" % pack, art)
        assert m, pack
        assert tuple(re.findall(r"'(:okx_[a-z_]+:)'", m.group(1))) == codes, pack
        for c in codes:
            path = re.search(r"'%s': '([^']+)'" % re.escape(c), art).group(1)
            assert (Path(__file__).resolve().parents[2] / 'mobile' / path).exists(), c
