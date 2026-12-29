"""Aylık Okey Pass: takvim sezonu, iki sıra ödül, yeniden satın alma, iade."""
from calendar import timegm
import pytest
from app.services import phase4_service as mod
from app.services.account_store import AccountStore
from app.services.phase4_service import DEFAULT_PHASE4_CONFIG, Phase4Service, pass_season


def at(y, m, d, h=12):
    return timegm((y, m, d, h, 0, 0))


@pytest.fixture
def env(tmp_path, monkeypatch):
    clock = {'now': at(2027, 1, 10)}
    monkeypatch.setattr(mod, '_now', lambda: clock['now'])
    store = AccountStore(tmp_path / 'a.json')
    store.ensure('p1', 'p1', None, None, is_guest=False)
    return store, Phase4Service(store), clock


def play(a, games):
    a['stats']['games'] = int(a['stats'].get('games', 0)) + games


def test_season_is_the_turkish_calendar_month():
    first = pass_season(at(2026, 12, 29))
    assert first['season_id'] == '2027-01' and first['title'] == 'Ocak Sezonu'
    assert pass_season(at(2027, 1, 31, 20))['season_id'] == '2027-01'      # 23:00 TSİ
    assert pass_season(at(2027, 1, 31, 21))['season_id'] == '2027-02'      # 00:00 TSİ
    assert first['ends_at'] == at(2027, 1, 31, 21)
    assert pass_season(at(2027, 12, 5))['ends_at'] == at(2027, 12, 31, 21)


def test_every_month_has_real_rewards_at_every_level(env):
    _, svc, clock = env
    known = {x['id']: x for x in DEFAULT_PHASE4_CONFIG['cosmetics']}
    seen = set()
    for month in range(1, 13):
        free, premium = svc._pass_rewards(f'2027-{month:02d}')
        assert set(free) == set(premium) == {str(n) for n in range(1, 31)}
        for lane, coins, gems, items, tickets in ((free, 1_280_000, 30, 2, 3), (premium, 10_000_000, 200, 6, 10)):
            assert all(any(r.get(k) for k in ('coins', 'diamonds', 'item', 'cup_tickets')) for r in lane.values())
            assert sum(r.get('coins', 0) for r in lane.values()) == coins
            assert sum(r.get('diamonds', 0) for r in lane.values()) == gems
            assert sum(r.get('cup_tickets', 0) for r in lane.values()) == tickets
            got = [r['item'] for r in lane.values() if r.get('item')]
            assert len(got) == items and all(i in known and not known[i].get('default') and not known[i].get('store_hidden') for i in got)
        kit = tuple(premium[n]['item'] for n in ('7', '14', '21', '30'))
        assert [known[i]['category'] for i in kit] == ['frame', 'cloth', 'tiles', 'rack']
        assert not set(kit) & set(mod.VIP_ITEM_GIFTS.values())
        seen.add(kit)
    assert len(seen) == 12


def test_pass_bought_late_opens_passed_levels(env):
    _, svc, _ = env
    a = svc._ensure_account('p1')
    play(a, 40)                                   # 3200 puan: 7. seviye
    view = svc.hub('p1')['pass']
    assert view['level'] == 7 and view['waiting'] == 7 and not view['premium']
    assert svc.claim_pass_level('p1', 7, True)['code'] == 'premium_required'
    svc.grant_verified_purchase('p1', 'okeyx.pass.s1', 'r1', 9_990)
    assert svc.hub('p1')['pass']['waiting'] == 14
    assert a['elite_member']['until'] == pass_season(at(2027, 1, 10))['ends_at']
    out = svc.claim_pass_all('p1')
    assert out['ok'] and out['count'] == 14 and out['items'] == ['victory_kupa', 'frame_buz']
    assert out['coins'] == 125_000 + 550_000 and out['diamonds'] == 3 + 25 and out['cup_tickets'] == 3 == a['cup_tickets']
    assert svc.claim_pass_all('p1')['code'] == 'already_claimed'
    assert svc.claim_pass_level('p1', 1, True)['code'] == 'already_claimed'


def test_new_month_pays_forgotten_rewards_and_pass_is_sold_again(env):
    store, svc, clock = env
    a = svc._ensure_account('p1')
    svc.grant_verified_purchase('p1', 'okeyx.pass.s1', 'ocak', 9_990)
    play(a, 40)
    chips = a['chips']
    clock['now'] = at(2027, 2, 3)
    view = svc.hub('p1')['pass']
    assert view['season_id'] == '2027-02' and view['level'] == 1 and not view['premium'] and view['points'] == 0
    assert a['chips'] == chips + 125_000 + 550_000 and 'frame_buz' in a['inventory']
    assert any(n['title'] == 'Okey Pass sezonu bitti' for n in a.get('notifications', []))
    assert svc.grant_verified_purchase('p1', 'okeyx.pass.s1', 'subat', 9_990)['ok']
    assert svc.hub('p1')['pass']['premium'] and a['vip']['lifetime_spend_minor'] == 19_980


def test_second_payment_in_a_season_counts_for_the_next(env):
    _, svc, clock = env
    a = svc._ensure_account('p1')
    svc.grant_verified_purchase('p1', 'okeyx.pass.s1', 'r1', 9_990)
    svc.grant_verified_purchase('p1', 'okeyx.pass.s1', 'r2', 9_990)
    assert svc.hub('p1')['pass']['next_season_paid']
    clock['now'] = at(2027, 3, 3)                 # Şubat'ta hiç girmedi: hakkı yanmaz
    view = svc.hub('p1')['pass']
    assert view['season_id'] == '2027-03' and view['premium'] and not view['next_season_paid']
    clock['now'] = at(2027, 4, 3)
    assert not svc.hub('p1')['pass']['premium']


def test_refund_takes_back_pass_rewards(env):
    _, svc, clock = env
    a = svc._ensure_account('p1')
    svc.claim_pass_all('p1')
    chips, gems = a['chips'], a['diamonds']
    svc.grant_verified_purchase('p1', 'okeyx.pass.s1', 'r1', 9_990)
    play(a, 40)
    svc.claim_pass_all('p1')
    svc.refund_purchase('test', 'r1')
    view = svc.hub('p1')['pass']
    assert not view['premium'] and view['claimed_premium'] == [] and 'frame_buz' not in a['inventory']
    assert a['chips'] == chips + 105_000 and a['diamonds'] == gems + 3 and a['elite_member']['until'] <= clock['now']
    # Ay değiştikten sonra gelen iade de o ayın ödüllerini geri alır.
    svc.grant_verified_purchase('p1', 'okeyx.pass.s1', 'r2', 9_990)
    svc.claim_pass_all('p1')
    clock['now'] = at(2027, 2, 2)
    svc.hub('p1')
    before = a['chips']
    svc.refund_purchase('test', 'r2')
    assert a['chips'] == before - 550_000


def test_opening_season_progress_is_not_lost(env):
    _, svc, _ = env
    a = svc._ensure_account('p1')
    a['okey_pass'] = {'season_id': '2026-S1', 'points': 0, 'premium': False, 'claimed_free': [1], 'claimed_premium': [], 'task_claims': [], 'baseline': {'games': 0, 'wins': 0, 'rounds': 0}}
    a['stats']['games'] = 30                      # 2400 puan: 5. seviye
    chips = a['chips']
    assert svc.hub('p1')['pass']['season_id'] == '2027-01'
    assert a['chips'] == chips + 26_000


def test_players_of_1149_get_what_replaced_the_ticket(env):
    store, svc, _ = env
    a = svc._ensure_account('p1')
    svc.grant_verified_purchase('p1', 'okeyx.pass.s1', 'r1', 9_990)
    p = a['okey_pass']
    p.pop('rewards_v')
    p.update(points=1500, claimed_free=[1, 2, 3], claimed_premium=[1, 2, 3, 4], premium_paid={'4': {'coins': 200_000}})
    chips = a['chips']
    svc.hub('p1'); svc.hub('p1')
    assert a['chips'] == chips and a['cup_tickets'] == 1 and a['inventory'].count('victory_kupa') == 1
    assert p['premium_paid']['4'] == {'coins': 200_000, 'diamonds': 0, 'item': 'victory_kupa'}
