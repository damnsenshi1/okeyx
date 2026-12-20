"""Madde 24F: reklam karşılığı elmas. Sahip onayıyla (20.12.2026) varsayılan 2 elmas,
günde en çok 5; 0 verilince kapanır. Miktar yalnız Google SSV doğrulamasından sonra, bir kez verilir."""
from app.services.account_store import AccountStore
from app.services.phase4_service import Phase4Service


def _store(tmp_path):
    s = AccountStore(tmp_path / 's.json')
    s.ensure('a', 'A', None, None, is_guest=False)
    return s


def test_diamond_ads_default_approved_values(tmp_path):
    svc = Phase4Service(_store(tmp_path))
    assert svc.ad_state('a')['diamond_amount'] == 2
    assert int(svc._global()['config'].get('rewarded_diamond_daily_limit')) == 5
    assert svc.start_ad_session('a', 'diamonds').get('token')


def test_diamond_ads_can_be_disabled(tmp_path):
    svc = Phase4Service(_store(tmp_path))
    svc._global()['config']['rewarded_diamond_amount'] = 0
    assert svc.start_ad_session('a', 'diamonds')['code'] == 'reward_kind_disabled'
    assert svc.ad_state('a')['diamond_amount'] == 0


def test_diamond_ad_reward_after_ssv_once(tmp_path):
    s = _store(tmp_path)
    svc = Phase4Service(s)
    svc._global()['config']['rewarded_diamond_amount'] = 25
    tok = svc.start_ad_session('a', 'diamonds')['token']
    assert svc.claim_ad_reward('a', tok)['code'] == 'ad_not_verified_yet'
    assert svc.mark_ad_ssv(tok, 'tx-elmas-1', user_id='a')['ok']
    before = s.get('a')['diamonds']
    out = svc.claim_ad_reward('a', tok)
    assert out['ok'] and out['kind'] == 'diamonds' and out['reward'] == 25
    assert s.get('a')['diamonds'] == before + 25
    assert svc.claim_ad_reward('a', tok)['code'] == 'ad_session_used'


def test_diamond_ad_disabled_mid_session_pays_nothing(tmp_path):
    s = _store(tmp_path)
    svc = Phase4Service(s)
    svc._global()['config']['rewarded_diamond_amount'] = 25
    tok = svc.start_ad_session('a', 'diamonds')['token']
    svc.mark_ad_ssv(tok, 'tx-elmas-2', user_id='a')
    svc._global()['config']['rewarded_diamond_amount'] = 0
    before = s.get('a')['diamonds']
    assert svc.claim_ad_reward('a', tok)['code'] == 'reward_kind_disabled'
    assert s.get('a')['diamonds'] == before


def test_diamond_ad_daily_limit(tmp_path):
    s = _store(tmp_path)
    svc = Phase4Service(s)
    cfg = svc._global()['config']
    cfg['rewarded_diamond_amount'] = 2
    cfg['rewarded_diamond_daily_limit'] = 2
    cfg['rewarded_cooldown_seconds'] = 0
    got = []
    for i in range(3):
        tok = svc.start_ad_session('a', 'diamonds')['token']
        svc.mark_ad_ssv(tok, f'tx-limit-{i}', user_id='a')
        got.append(svc.claim_ad_reward('a', tok))
    assert [g.get('ok') for g in got] == [True, True, False]
    assert got[2]['code'] == 'ad_rate_limited'
