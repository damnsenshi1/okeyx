"""§5-9: mağaza CRUD, arşiv, envanter, çıkar, satın alma geçmişi, etkinlik koşulları."""
import time

import pytest

from app.services.account_store import AccountStore
from app.services.phase4_service import Phase4Service


@pytest.fixture()
def env(tmp_path):
    s = AccountStore(tmp_path / 's.json')
    for pid in ('own', 'mod', 'p1', 'p2'):
        s.ensure(pid, pid, None, None, is_guest=False)
        s._data['accounts'][pid]['chips'] = 1_000_000
        s._data['accounts'][pid]['diamonds'] = 500
    s._data.setdefault('phase4', {}).setdefault('staff_roles', {}).update({'own': 'owner', 'mod': 'moderator'})
    s._save()
    return s, Phase4Service(s)


def test_store_create_requires_permission_and_validates(env):
    s, svc = env
    with pytest.raises(PermissionError):
        svc.staff_store_upsert('mod', {'category': 'rack', 'name': 'X'})
    assert svc.staff_store_upsert('own', {'category': 'nope', 'name': 'X'})['code'] == 'invalid_category'
    assert svc.staff_store_upsert('own', {'category': 'rack', 'name': 'Xx', 'image_url': 'http://x'})['code'] == 'image_url_must_be_https'
    out = svc.staff_store_upsert('own', {'category': 'rack', 'name': 'Zümrüt Istaka', 'price': 1000, 'currency': 'coins', 'featured': True, 'sort_order': 1, 'description': 'yeni'})
    assert out['ok'] and out['created']
    iid = out['item']['id']
    hub_ids = [c['id'] for c in svc.hub('p1')['cosmetics']]
    assert iid in hub_ids


def test_buy_once_history_stats_and_no_rebuy_charge(env):
    s, svc = env
    iid = svc.staff_store_upsert('own', {'category': 'tiles', 'name': 'Altın Taş', 'price': 5000})['item']['id']
    before = s.get('p1')['chips']
    assert svc.buy_cosmetic('p1', iid)['ok']
    again = svc.buy_cosmetic('p1', iid)
    assert again['already_owned'] and s.get('p1')['chips'] == before - 5000
    inv = svc.inventory_view('p1')
    assert inv['history'][0]['item_id'] == iid and inv['history'][0]['price'] == 5000
    row = next(i for i in svc.staff_store_list('own')['items'] if i['id'] == iid)
    assert row['sales']['count'] == 1 and row['sales']['coins'] == 5000 and row['owners'] == 1


def test_archive_keeps_ownership_and_blocks_new_sales(env):
    s, svc = env
    iid = svc.staff_store_upsert('own', {'category': 'cloth', 'name': 'Kadife Masa', 'price': 100})['item']['id']
    svc.buy_cosmetic('p1', iid)
    svc.staff_store_archive('own', iid, True)
    assert svc.buy_cosmetic('p2', iid)['code'] == 'item_not_on_sale'
    assert iid in s.get('p1')['inventory']
    assert svc.equip('p1', iid)['ok']
    assert iid in [c['id'] for c in svc.hub('p1')['cosmetics']]       # sahibi görür
    assert iid not in [c['id'] for c in svc.hub('p2')['cosmetics']]   # diğerleri görmez


def test_sale_window(env):
    s, svc = env
    now = int(time.time())
    iid = svc.staff_store_upsert('own', {'category': 'rack', 'name': 'Bayram', 'price': 1, 'sale_starts_at': now + 3600, 'sale_ends_at': now + 7200})['item']['id']
    assert svc.buy_cosmetic('p1', iid)['code'] == 'item_not_on_sale'
    assert svc.staff_store_upsert('own', {'id': iid, 'sale_starts_at': now + 10, 'sale_ends_at': now + 5})['code'] == 'invalid_sale_window'


def test_music_unequip_returns_to_default(env):
    s, svc = env
    kit = next(c for c in svc.hub('p1')['cosmetics'] if c['category'] == 'music_kit' and not c.get('default') and c['currency'] == 'coins')
    svc.buy_cosmetic('p1', kit['id'])
    svc.equip('p1', kit['id'])
    assert s.get('p1')['equipped']['music_kit'] == kit['id']
    out = svc.unequip('p1', 'music_kit')
    default = next(c['id'] for c in svc.hub('p1')['cosmetics'] if c['category'] == 'music_kit' and c.get('default'))
    assert out['equipped']['music_kit'] == default
    # Seçim kişiseldir: başka oyuncunun kuşanımı değişmez.
    assert (s.get('p2').get('equipped') or {}).get('music_kit') != kit['id']


def test_event_requirements_limits_and_archive(env):
    s, svc = env
    now = int(time.time())
    ev = svc.admin_upsert_live_event({'title': 'VIP Gecesi', 'starts_at': now - 5, 'ends_at': now + 600, 'requirements': {'min_level': 5}, 'max_claims': 1, 'featured': True}, 'own')['event']
    s._data['accounts']['p1']['level'] = 2
    assert svc.claim_live_event('p1', ev['id'])['code'] == 'event_level_required'
    s._data['accounts']['p1']['level'] = 9
    s._data['accounts']['p2']['level'] = 9
    assert svc.claim_live_event('p1', ev['id'])['ok']
    assert svc.claim_live_event('p2', ev['id'])['code'] == 'event_claims_full'
    svc.admin_delete_live_event(ev['id'], 'own')
    arch = svc._global()['event_archive'][-1]
    assert arch['id'] == ev['id'] and arch['stats']['claims'] == 1
    assert svc.claim_live_event('p2', ev['id'])['code'] == 'event_not_active'
