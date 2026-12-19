from copy import deepcopy
import pytest
from app.services.economy_preview import economy_preview, return_cohort
from app.services.account_store import AccountStore
from app.services.phase4_service import Phase4Service


def test_cohorts_and_exclusions():
    now = 1800000000
    assert [return_cohort(now - days * 86400, now) for days in (9,10,14,15,90)] == [None,10,10,15,15]
    data = [{'last_seen': now - 15 * 86400, 'ledger': [
        {'at': now, 'coins': 10000, 'source': 'POST /api/staff2/op'},
        {'at': now, 'coins': -500, 'source': 'transfer:a'},
        {'at': now, 'coins': 10, 'diamonds': -2},
        {'at': now - 8 * 86400, 'coins': 9999}]}]
    before = deepcopy(data)
    sessions = [{'player_id': 'private-id', 'used': True, 'ssv_verified': True, 'used_at': now}]*2
    preview = economy_preview(data, sessions, now)
    assert preview['daily'][0] == dict(day=preview['daily'][0]['day'], coins_in=10, coins_out=0,
        diamonds_in=0, diamonds_out=2, staff_net=10000, transfer_net=-500)
    assert preview['draft']['enabled'] is False
    assert preview['draft']['diamonds_per_ad'] is None
    assert [row['candidates'] for row in preview['draft']['return_cohorts']] == [0,1]
    assert preview['viewers_today'] == 1 and preview['verified_claims_today'] == 2
    assert data == before and 'private-id' not in str(preview)


def test_disabled_ads_and_preview_permissions(tmp_path):
    store = AccountStore(tmp_path / 'local.json', local_only=True)
    store.ensure('p','P',is_guest=True)
    svc = Phase4Service(store)
    with pytest.raises(PermissionError):
        svc.preview_economy('p')
    token = svc.start_ad_session('p','coins')['token']
    assert svc.mark_ad_ssv(token,'test-receipt',user_id='p')['ok']
    original = store.get('p')['chips']
    svc._global()['config']['ads_enabled'] = False
    assert not svc.start_ad_session('p','coins')['ok']
    assert not svc.claim_ad_reward('p',token)['ok']
    assert not svc.start_ad_session('p','diamonds')['ok']
    assert store.get('p')['chips'] == original


def test_invalid_media_and_dates_do_not_mutate_store(tmp_path, monkeypatch):
    store = AccountStore(tmp_path / 'local.json', local_only=True)
    svc = Phase4Service(store)
    monkeypatch.setattr(svc, '_require_store', lambda actor: None)
    row = svc._global()['config']['cosmetics'][0]
    original = deepcopy(row)
    for bad in ({'image_url':'http://example.org/item'}, {'sale_starts_at':999,'sale_ends_at':20}):
        result = svc.staff_store_upsert('owner',dict(id=row['id'],name='Test',**bad))
        assert result['ok'] is False
        assert row == original
    assert svc.staff_store_upsert('owner',dict(id=row['id'],name='Updated'))['ok']
    assert svc._global()['config']['cosmetics'][0]['name'] == 'Updated'
