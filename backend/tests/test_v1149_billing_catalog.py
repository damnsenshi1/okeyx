"""Mağazadaki her Google Play ürünü sunucu listesinde olmalı (29.12.2026)."""
from copy import deepcopy
from app.services.account_store import AccountStore
from app.services.phase4_service import DEFAULT_PHASE4_CONFIG, Phase4Service, _billing_products_view


def test_old_live_catalog_gets_missing_products_once(tmp_path):
    svc = Phase4Service(AccountStore(tmp_path / 'a.json'))
    cfg = svc._global()['config']
    cfg.pop('billing_catalog_2026_12')
    cfg['billing_products'] = [deepcopy(x) for x in cfg['billing_products'] if x['sku'] not in ('okeyx.pass.s1', 'okeyx.elite.monthly')]
    for x in cfg['billing_products']:
        if x['sku'] == 'okeyx.daily.300k': x['enabled'] = False
        if x['sku'] == 'okeyx.gold.50000': x['title'] = 'Sahibin adı'
    shown = {x['sku']: x for x in _billing_products_view(svc._global()['config'])}
    assert {'okeyx.pass.s1', 'okeyx.daily.300k', 'okeyx.elite.monthly'} <= set(shown)
    assert shown['okeyx.gold.50000']['title'] == 'Sahibin adı'
    assert 'okeyx.elite.month' not in shown
    # Bir kez çalışır: sonradan panelden kapatılan ürün geri açılmaz.
    next(x for x in cfg['billing_products'] if x['sku'] == 'okeyx.pass.s1')['enabled'] = False
    assert 'okeyx.pass.s1' not in {x['sku'] for x in _billing_products_view(svc._global()['config'])}


def test_every_offer_points_to_a_product():
    skus = {x['sku'] for x in DEFAULT_PHASE4_CONFIG['billing_products']}
    assert all(o['sku'] in skus for o in DEFAULT_PHASE4_CONFIG['offers'])
