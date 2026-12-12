from app.services.account_store import AccountStore
from app.services.phase4_service import Phase4Service


def _service(tmp_path):
    store = AccountStore(tmp_path / 'accounts.json')
    store.ensure('buyer', 'Buyer', None, None, is_guest=False)
    service = Phase4Service(store)
    service.hub('buyer')  # initialize versioned account defaults first
    return service, store


def test_google_play_cosmetic_sets_are_permanent_products_with_valid_items(tmp_path):
    service, _ = _service(tmp_path)
    products = {row['sku']: row for row in service.hub('buyer')['billing_products']}
    cosmetics = {row['id'] for row in service._global()['config']['cosmetics']}

    assert products['okeyx.cosmetic.obsidian']['kind'] == 'non_consumable'
    assert products['okeyx.cosmetic.royal']['kind'] == 'non_consumable'
    assert products['okeyx.cosmetic.obsidian']['inventory'] == [
        'rack_obsidian', 'tiles_obsidian', 'cloth_obsidian',
    ]
    assert set(products['okeyx.cosmetic.royal']['inventory']) <= cosmetics


def test_existing_persisted_billing_catalog_gets_cosmetic_skus_additively(tmp_path):
    service, _ = _service(tmp_path)
    cfg = service._global()['config']
    cfg['billing_products'] = [
        product for product in cfg['billing_products']
        if not str(product.get('sku', '')).startswith('okeyx.cosmetic.')
    ]
    cfg['billing_cosmetics_version'] = 0
    cfg['staff_product_note'] = 'keep existing admin data'

    upgraded = service._global()['config']

    assert {x['sku'] for x in upgraded['billing_products'] if x['sku'].startswith('okeyx.cosmetic.')} == {
        'okeyx.cosmetic.obsidian', 'okeyx.cosmetic.royal',
    }
    assert upgraded['staff_product_note'] == 'keep existing admin data'
    assert upgraded['billing_cosmetics_version'] == 1


def test_cosmetic_refund_revokes_only_new_entitlement_and_resets_equipped_item(tmp_path):
    service, store = _service(tmp_path)
    account = store._data['accounts']['buyer']
    # This item predates the billing receipt and must remain owned after refund.
    account['inventory'].append('rack_obsidian')
    product = 'okeyx.cosmetic.obsidian'
    grant = service.grant_verified_purchase('buyer', product, 'order-1', 0, provider='google_play')
    assert grant['ok'] is True
    assert service.equip('buyer', 'tiles_obsidian')['ok'] is True
    assert service.equip('buyer', 'cloth_obsidian')['ok'] is True

    refund = service.refund_purchase('google_play', 'order-1')

    assert refund['ok'] is True
    assert 'rack_obsidian' in account['inventory']
    assert 'tiles_obsidian' not in account['inventory']
    assert 'cloth_obsidian' not in account['inventory']
    assert account['equipped']['tiles'] == 'tiles_classic'
    assert account['equipped']['cloth'] == 'cloth_green'
    assert service.refund_purchase('google_play', 'order-1')['already_reversed'] is True


def test_refunding_one_cosmetic_receipt_preserves_shared_active_entitlement(tmp_path):
    service, store = _service(tmp_path)
    cfg = service._global()['config']
    cfg['billing_products'].append({
        'sku': 'okeyx.cosmetic.obsidian.extra',
        'kind': 'non_consumable',
        'title': 'Obsidyen Yedek Lisans',
        'inventory': ['rack_obsidian'],
    })
    first = service.grant_verified_purchase('buyer', 'okeyx.cosmetic.obsidian', 'order-a', 0, provider='google_play')
    second = service.grant_verified_purchase('buyer', 'okeyx.cosmetic.obsidian.extra', 'order-b', 0, provider='google_play')
    assert first['ok'] and second['ok']

    service.refund_purchase('google_play', 'order-a')

    assert 'rack_obsidian' in store.get('buyer')['inventory']


def test_verified_coin_purchase_waits_at_wallet_cap_without_partial_grant(tmp_path):
    service, store = _service(tmp_path)
    from app.services.account_store import CHIPS_CAP

    account = store._data['accounts']['buyer']
    account['chips'] = CHIPS_CAP - 1
    receipt_key = 'google_play:cap-order'
    before_vip_spend = account['vip']['lifetime_spend_minor']

    blocked = service.grant_verified_purchase(
        'buyer', 'okeyx.gold.50000', 'cap-order', 3990, provider='google_play',
    )

    assert blocked == {'ok': False, 'code': 'wallet_capacity_reached'}
    assert account['chips'] == CHIPS_CAP - 1
    assert account['vip']['lifetime_spend_minor'] == before_vip_spend
    assert receipt_key not in service._global()['receipts']

    account['chips'] = 0
    retry = service.grant_verified_purchase(
        'buyer', 'okeyx.gold.50000', 'cap-order', 3990, provider='google_play',
    )
    assert retry['ok'] is True
    assert account['chips'] == 750_000
