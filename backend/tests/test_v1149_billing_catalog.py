"""Mağazadaki her Google Play ürünü sunucu listesinde olmalı (29.12.2026)."""
from copy import deepcopy
from app.services.account_store import AccountStore
from app.services.phase4_service import DEFAULT_PHASE4_CONFIG, Phase4Service, _billing_products_view


def test_old_live_catalog_gets_missing_products_once(tmp_path):
    svc = Phase4Service(AccountStore(tmp_path / 'a.json'))
    cfg = svc._global()['config']
    cfg.pop('billing_catalog_2026_12')
    cfg['billing_products'] = [deepcopy(x) for x in cfg['billing_products'] if x['sku'] not in ('okeyx.pass.s1',)]
    for x in cfg['billing_products']:
        if x['sku'] == 'okeyx.daily.300k': x['enabled'] = False
        if x['sku'] == 'okeyx.gold.50000': x['title'] = 'Sahibin adı'
    shown = {x['sku']: x for x in _billing_products_view(svc._global()['config'])}
    assert {'okeyx.pass.s1', 'okeyx.daily.300k'} <= set(shown)
    assert shown['okeyx.gold.50000']['title'] == 'Sahibin adı'
    assert not [x for x in shown if x.startswith('okeyx.elite.')]   # ELITE artık satılmıyor
    # Bir kez çalışır: sonradan panelden kapatılan ürün geri açılmaz.
    next(x for x in cfg['billing_products'] if x['sku'] == 'okeyx.pass.s1')['enabled'] = False
    assert 'okeyx.pass.s1' not in {x['sku'] for x in _billing_products_view(svc._global()['config'])}


def test_every_offer_points_to_a_product():
    skus = {x['sku'] for x in DEFAULT_PHASE4_CONFIG['billing_products']}
    assert all(o['sku'] in skus for o in DEFAULT_PHASE4_CONFIG['offers'])


def test_owner_prices_everywhere(tmp_path):
    from app.services.google_play import price_hint_to_minor
    want = {'okeyx.gold.50000': 3990, 'okeyx.gold.180000': 7990, 'okeyx.gold.500000': 17990, 'okeyx.gold.1200000': 44990, 'okeyx.gold.3000000': 99990,
            'okeyx.diamond.80': 4990, 'okeyx.diamond.250': 12990, 'okeyx.starter.1': 999, 'okeyx.daily.300k': 1499, 'okeyx.daily.400k': 2499, 'okeyx.daily.1m': 4999,
            'okeyx.pass.s1': 9990, 'okeyx.ticket.3': 2990, 'okeyx.ticket.10': 7990, 'okeyx.ticket.25': 16990, 'okeyx.cosmetic.obsidian': 7990, 'okeyx.cosmetic.royal': 12990}
    svc = Phase4Service(AccountStore(tmp_path / 'a.json'))
    cfg = svc._global()['config']; cfg.pop('billing_catalog_2026_12')
    for x in cfg['billing_products']: x['price_hint'] = '₺1,00'
    got = {x['sku']: price_hint_to_minor(x['price_hint']) for x in _billing_products_view(svc._global()['config'])}
    assert got == want
