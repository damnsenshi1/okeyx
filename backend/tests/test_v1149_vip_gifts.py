"""VIP seviye hediyesi: harcanan tutarla orantılı, bir kez, iadede geri alınır."""
from app.services.account_store import AccountStore
from app.services.phase4_service import DEFAULT_PHASE4_CONFIG, Phase4Service, elite_thresholds, vip_ladder


def _svc(tmp_path):
    store = AccountStore(tmp_path / 'a.json')
    store.ensure('p1', 'p1', None, None, is_guest=False)
    return store, Phase4Service(store)


def test_gift_is_a_fair_share_of_the_step(tmp_path):
    rows = vip_ladder(DEFAULT_PHASE4_CONFIG['elite'])
    assert [r['level'] for r in rows] == list(range(1, len(elite_thresholds(DEFAULT_PHASE4_CONFIG['elite'])) + 1))
    assert (rows[1]['spend_minor'], rows[1]['coins'], rows[1]['diamonds']) == (10_000, 1_000_000, 20)
    share = []
    for prev, row in zip(rows, rows[1:]):
        paid = (row['spend_minor'] - prev['spend_minor']) / 100
        share.append((row['coins'] / 25_000 + row['diamonds'] / 1.92) / paid)
        assert row['coins'] > prev['coins'] and row['diamonds'] > prev['diamonds'] and row['daily_coins'] > prev['daily_coins']
    # Çok yatıran, yatırdığına oranla da daha fazla alır (yuvarlama payı %4).
    for i, value in enumerate(share):
        assert abs(value - (.5, .6, .7, .8, .9, 1.0)[(i + 1) // 5]) < .04


def test_skipped_levels_are_all_paid_once(tmp_path):
    _, svc = _svc(tmp_path)
    a = svc._ensure_account('p1')
    assert svc.claim_vip_gifts('p1')['code'] == 'vip_required'
    assert svc.claim_vip_daily('p1')['code'] == 'vip_required'
    chips, gems = a['chips'], a['diamonds']
    svc.grant_verified_purchase('p1', 'okeyx.gold.3000000', 'r1', 100_000)   # 1000 TL: doğrudan VIP 5
    view = svc.hub('p1')['vip']
    assert view['level'] == 5 and view['gifts_waiting'] == [1, 2, 3, 4, 5] and len(view['ladder']) == 30
    assert view['ladder'][4]['item_name'] == 'Kristal Saray'
    out = svc.claim_vip_gifts('p1')
    assert out['ok'] and out['levels'] == [1, 2, 3, 4, 5] and out['items'] == ['frame_gold', 'rack_walnut', 'cloth_antrasit_izgara', 'avatar_kahveci', 'frame_crystal']
    assert out['coins'] == 10_250_000 and out['diamonds'] == 205
    assert a['chips'] == chips + 50_000_000 + 10_250_000 and a['diamonds'] == gems + 205 and 'frame_crystal' in a['inventory']
    assert svc.claim_vip_gifts('p1')['code'] == 'already_claimed'
    assert svc.claim_vip_daily('p1')['coins'] == 30_000


def test_owned_item_is_replaced_with_its_price(tmp_path):
    _, svc = _svc(tmp_path)
    svc._ensure_account('p1')['inventory'].append('frame_crystal')
    svc.grant_verified_purchase('p1', 'okeyx.gold.3000000', 'r1', 100_000)
    out = svc.claim_vip_gifts('p1')
    assert len(out['items']) == 4 and out['diamonds'] == 205 + 70


def test_every_level_has_its_own_item_and_old_claims_are_completed(tmp_path):
    from app.services.phase4_service import VIP_ITEM_GIFTS
    _, svc = _svc(tmp_path)
    a = svc._ensure_account('p1')
    ladder = svc.hub('p1')['vip']['ladder']
    assert len({r['item'] for r in ladder}) == 30 and all(r['item_name'] for r in ladder)
    a['inventory'].append('rack_walnut')                       # 32.000 altınlık ürün zaten var
    a['vip'].update(lifetime_spend_minor=30_000, gifts={'1': {'coins': 1, 'diamonds': 1}, '2': {'coins': 1, 'diamonds': 1}})
    chips = a['chips']
    svc.hub('p1'); svc.hub('p1')
    assert VIP_ITEM_GIFTS[1] in a['inventory'] and a['chips'] == chips + 32_000
    assert a['vip']['gifts']['1']['item'] == 'frame_gold'


def test_refund_takes_the_gift_back(tmp_path):
    _, svc = _svc(tmp_path)
    a = svc._ensure_account('p1')
    chips, gems = a['chips'], a['diamonds']
    svc.grant_verified_purchase('p1', 'okeyx.gold.50000', 'kucuk', 5_000)
    svc.claim_vip_gifts('p1')
    svc.grant_verified_purchase('p1', 'okeyx.gold.3000000', 'buyuk', 100_000)
    svc.claim_vip_gifts('p1')
    a['equipped']['frame'] = 'frame_crystal'
    out = svc.refund_purchase('test', 'buyuk')
    assert out['vip']['level'] == 1 and out['vip']['gifts_claimed'] == [1]
    assert a['chips'] == chips + 750_000 + 250_000 and a['diamonds'] == gems + 5
    assert 'frame_crystal' not in a['inventory'] and a['equipped']['frame'] == 'frame_none'
    # Harcanmış altın borç olarak yazılır, cüzdan eksiye düşmez.
    svc.grant_verified_purchase('p1', 'okeyx.gold.3000000', 'buyuk2', 100_000)
    svc.claim_vip_gifts('p1')
    a['chips'] = 40_000_000
    svc.refund_purchase('test', 'buyuk2')
    assert a['chips'] == 0 and a['economy_debt_coins'] == 10_000_000
