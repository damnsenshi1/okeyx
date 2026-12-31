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
            'okeyx.diamond.80': 4990, 'okeyx.diamond.250': 12990, 'okeyx.diamond.600': 27990, 'okeyx.starter.1': 999, 'okeyx.daily.300k': 1999, 'okeyx.daily.400k': 3999, 'okeyx.daily.1m': 7999,
            'okeyx.pass.s1': 9990, 'okeyx.ticket.3': 2990, 'okeyx.ticket.10': 7990, 'okeyx.ticket.25': 16990, 'okeyx.cosmetic.obsidian': 7990, 'okeyx.cosmetic.royal': 12990}
    svc = Phase4Service(AccountStore(tmp_path / 'a.json'))
    cfg = svc._global()['config']; cfg.pop('billing_catalog_2026_12')
    for x in cfg['billing_products']: x['price_hint'] = '₺1,00'
    got = {x['sku']: price_hint_to_minor(x['price_hint']) for x in _billing_products_view(svc._global()['config'])}
    assert got == want


def test_daily_offer_is_bought_once_a_day(tmp_path, monkeypatch):
    from app.services import phase4_service as mod
    clock = {'now': 20_000 * 86_400 + 5_000}
    monkeypatch.setattr(mod, '_now', lambda: clock['now'])
    store = AccountStore(tmp_path / 'a.json')
    for pid in ('p1', 'p2'): store.ensure(pid, pid)
    svc = Phase4Service(store)
    bought = lambda pid: {o['id']: o['bought_today'] for o in svc.hub(pid)['offers'] if o.get('daily')}
    assert not any(bought('p1').values())
    assert svc.grant_verified_purchase('p1', 'okeyx.daily.300k', 'r1', 1499)['ok']
    assert bought('p1') == {'daily_mini': True, 'daily_plus': False, 'daily_mega': False}
    assert not any(bought('p2').values())
    # Ödemesi alınmış ikinci alım (eski uygulama) yutulmaz, teslim edilir.
    assert svc.grant_verified_purchase('p1', 'okeyx.daily.300k', 'r2', 1499)['ok']
    clock['now'] += 86_400
    assert not any(bought('p1').values())
    svc.grant_verified_purchase('p1', 'okeyx.daily.1m', 'r3', 4999)
    svc.refund_purchase('test', 'r3')
    assert not bought('p1')['daily_mega']                              # iade edilen hak geri açılır


def test_live_daily_offers_grow_once(tmp_path):
    store = AccountStore(tmp_path / 'a.json'); store.ensure('p1', 'p1')
    svc = Phase4Service(store)
    cfg = svc._global()['config']; cfg.pop('daily_offers_version')
    rows = {x['sku']: x for x in cfg['billing_products']}
    rows['okeyx.daily.300k'].update(title='Günlük Mini • 300K', coins=300000)
    rows['okeyx.daily.1m'].update(coins=1000000, diamonds=20)
    shown = {x['sku']: (x['title'], x['coins'], x['diamonds']) for x in svc.hub('p1')['billing_products'] if x.get('daily_offer')}
    assert shown == {'okeyx.daily.300k': ('Günlük Mini', 500000, 0), 'okeyx.daily.400k': ('Günlük Plus', 1000000, 15), 'okeyx.daily.1m': ('Günlük Mega', 2250000, 40)}
    before = store.get('p1')['chips']
    out = svc.grant_verified_purchase('p1', 'okeyx.daily.1m', 'r1', 7999)
    assert out['receipt']['grant']['coins'] == 2250000 and store.get('p1')['chips'] == before + 2250000
    # Günlük paket normal paketlerden kötü olamaz: 1 TL'ye en az 2 milyonluk paket kadar altın.
    assert all(c / t >= 2000000 / 79.9 * .99 for c, t in ((500000, 19.99), (1000000, 39.99), (2250000, 79.99)))
    # Bir kez çalışır: panelden sonradan yapılan değişiklik ezilmez.
    next(x for x in svc._global()['config']['billing_products'] if x['sku'] == 'okeyx.daily.1m')['coins'] = 5
    assert next(x for x in svc.hub('p1')['billing_products'] if x['sku'] == 'okeyx.daily.1m')['coins'] == 5


def test_live_store_value_update_once(tmp_path):
    store = AccountStore(tmp_path / 'a.json'); store.ensure('p1', 'p1')
    svc = Phase4Service(store)
    cfg = svc._global()['config']; cfg.pop('store_value_version')
    cfg['billing_products'] = [x for x in cfg['billing_products'] if x['sku'] != 'okeyx.diamond.600']
    rows = {x['sku']: x for x in cfg['billing_products']}
    rows['okeyx.gold.3000000'].update(coins=40_000_000, title='40.000.000 Altın')
    rows['okeyx.gold.180000']['value_label'] = 'POPÜLER'
    rows['okeyx.ticket.10']['value_label'] = 'Sahibin yazısı'
    next(o for o in cfg['offers'] if o['id'] == 'daily_plus')['badge'] = 'EN ÇOK TERCİH'
    hub = svc.hub('p1')
    shown = {x['sku']: x for x in hub['billing_products']}
    assert (shown['okeyx.gold.3000000']['coins'], shown['okeyx.gold.3000000']['title']) == (50_000_000, '50.000.000 Altın')
    assert shown['okeyx.gold.180000']['value_label'] == 'DAHA ÇOK ALTIN' and shown['okeyx.ticket.10']['value_label'] == 'Sahibin yazısı'
    assert [x['sku'] for x in hub['billing_products'] if x['sku'].startswith('okeyx.diamond.')] == ['okeyx.diamond.80', 'okeyx.diamond.250', 'okeyx.diamond.600']
    assert next(o for o in hub['offers'] if o['id'] == 'daily_plus')['badge'] == 'GÜNÜN FIRSATI'
    a = store.get('p1'); chips, gems = a['chips'], a['diamonds']
    out = svc.grant_verified_purchase('p1', 'okeyx.diamond.600', 'r1', 27990)
    assert out['receipt']['grant']['diamonds'] == 600 and store.get('p1')['diamonds'] >= gems + 600
    svc.grant_verified_purchase('p1', 'okeyx.diamond.600', 'r1', 27990)      # aynı sipariş iki kez işlenmez
    assert store.get('p1')['diamonds'] < gems + 1200
    chips = store.get('p1')['chips']
    assert svc.grant_verified_purchase('p1', 'okeyx.gold.3000000', 'r2', 99990)['receipt']['grant']['coins'] == 50_000_000
    assert store.get('p1')['chips'] >= chips + 50_000_000
    # Bir kez çalışır: panelden sonradan yapılan değişiklik ezilmez.
    next(x for x in svc._global()['config']['billing_products'] if x['sku'] == 'okeyx.gold.3000000')['coins'] = 40_000_000
    assert next(x for x in svc.hub('p1')['billing_products'] if x['sku'] == 'okeyx.gold.3000000')['coins'] == 40_000_000
