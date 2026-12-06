"""Yönetim: kozmetik listesi, yeni ürün ekleme/düzenleme ve oyuncuya eşya verme."""
from pathlib import Path

import pytest

from app.services.account_store import AccountStore
from app.services.phase4_service import Phase4Service


@pytest.fixture()
def svc(tmp_path: Path, monkeypatch):
    s = AccountStore(tmp_path / 'a.json', local_only=True)
    s.ensure('boss', 'Patron', None, None, is_guest=False)
    s.ensure('pl', 'Oyuncu', None, None, is_guest=False)
    p = Phase4Service(s)
    monkeypatch.setattr(p, 'require_staff', lambda actor, perm: {'enabled': True, 'permissions': [perm]} if actor == 'boss' else (_ for _ in ()).throw(PermissionError()))
    return p


def test_list_includes_new_v102_items(svc):
    ids = {x['id'] for x in svc.staff_cosmetics('boss')['items']}
    assert {'frame_galaxy', 'tiles_jade', 'rack_ocean', 'cloth_wine', 'title_sultan', 'name_coral'} <= ids


def test_create_edit_and_validate(svc):
    assert svc.staff_update_cosmetic('boss', 'Kotu-ID', {'create': True, 'category': 'title', 'name': 'X'})['code'] == 'invalid_item_id'
    assert svc.staff_update_cosmetic('boss', 'title_yeni', {'create': True, 'category': 'uzay', 'name': 'X'})['code'] == 'invalid_category'
    out = svc.staff_update_cosmetic('boss', 'title_yeni', {'create': True, 'category': 'title', 'name': 'Masa Bilgesi', 'price': 12000, 'rarity': 'epic', 'featured': True})
    assert out['ok'] and out['created'] and out['item']['rarity'] == 'epic' and out['item']['featured'] is True
    out = svc.staff_update_cosmetic('boss', 'name_coral', {'color': '#123456', 'discount_percent': 30})
    assert out['item']['color'] == '#123456' and out['item']['discount_percent'] == 30
    assert svc.staff_update_cosmetic('boss', 'name_coral', {'color': 'kırmızı'})['item']['color'] == '#123456'
    assert svc.staff_update_cosmetic('boss', 'yok_boyle', {'price': 5})['code'] == 'item_not_found'


def test_grant_to_player(svc):
    out = svc.staff_grant_cosmetic('boss', 'pl', 'frame_galaxy', 'turnuva ödülü')
    assert out['ok']
    assert 'frame_galaxy' in svc.store._data['accounts']['pl']['inventory']
    assert svc.staff_grant_cosmetic('boss', 'pl', 'frame_galaxy')['code'] == 'already_owned'
    assert svc.staff_grant_cosmetic('boss', 'kimse', 'frame_galaxy')['code'] == 'player_not_found'
    audit = svc._global()['admin_audit']
    assert any(r['action'] == 'cosmetic_grant' and r['item_id'] == 'frame_galaxy' for r in audit)
    with pytest.raises(PermissionError):
        svc.staff_grant_cosmetic('pl', 'pl', 'frame_nazar')
