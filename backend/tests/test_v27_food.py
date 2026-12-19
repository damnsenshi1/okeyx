"""v27: mama ve yem ekonomisi (günlük ücretsiz, maç, slot, mağaza, besleme)."""
import random

import pytest

from app.services import food as FOOD
from app.services.account_store import AccountStore
from app.services.fun_world import FunWorld
from app.services.phase4_service import Phase4Service

T0 = 1_800_000_000


@pytest.fixture()
def env(tmp_path):
    s = AccountStore(tmp_path / 's.json')
    for pid in ('a', 'b'):
        s.ensure(pid, pid.upper(), None, None, is_guest=False)
        s._data['accounts'][pid]['chips'] = 100_000
    s._save()
    return s, FunWorld(s)


def test_free_food_once_per_day(env):
    s, fw = env
    v = fw.food('a', now=T0)
    assert v['inventory'] == {'pet_food': 0, 'feed': 0} and not v['free_claimed']
    out = fw.claim_free_food('a', now=T0)
    assert out['ok'] and out['food']['inventory'] == {'pet_food': 3, 'feed': 3}
    assert fw.claim_free_food('a', now=T0 + 60)['code'] == 'already_claimed'
    assert fw.claim_free_food('a', now=T0 + 86_400)['ok']
    assert fw.food('a', now=T0 + 86_400)['inventory'] == {'pet_food': 6, 'feed': 6}


def test_buy_food_spends_coins(env):
    s, fw = env
    out = fw.buy_food('a', 'pet_food_20', now=T0)
    assert out['ok'] and out['food']['inventory']['pet_food'] == 20
    assert s.get('a')['chips'] == 100_000 - 8_000
    assert fw.buy_food('a', 'nope', now=T0)['code'] == 'food_pack_invalid'
    s._data['accounts']['a']['chips'] = 100
    r = fw.buy_food('a', 'feed_5', now=T0)
    assert r['code'] == 'insufficient_coins' and s.get('a')['chips'] == 100
    assert r['food']['inventory']['feed'] == 0


def test_match_rewards_capped_per_day(env):
    s, fw = env
    a = s._data['accounts']['a']
    got = {'pet_food': 0, 'feed': 0}
    for _ in range(20):
        for k, v in FOOD.on_match(a, True, T0).items():
            got[k] += v
    assert sum(got.values()) == FOOD.MATCH_DAILY_CAP
    assert got == {'pet_food': 2, 'feed': 2}  # kazanana sırayla mama/yem
    assert FOOD.take_match_unseen(a) == {'pet_food': 2, 'feed': 2}
    assert FOOD.take_match_unseen(a) == {}
    # Kaybeden: düşük şans
    b = s._data['accounts']['b']
    rng = random.Random(3)
    hits = sum(1 for d in range(200) if FOOD.on_match(b, False, T0 + 86_400 * (d + 2), rng))
    assert 30 <= hits <= 90


def test_settle_match_grants_food(env):
    s, fw = env
    s.settle_match([{'id': 'a', 'name': 'A'}, {'id': 'b', 'name': 'B'}], 'a', 0, 1)
    assert s.get('a')['food']['pet_food'] == 1
    assert s.get('b')['food']['feed'] == 0


def test_slot_drops_big_win_and_cap(env):
    s, fw = env
    a = s._data['accounts']['a']
    rng = random.Random(1)
    assert FOOD.on_slot(a, 12.0, T0, random.Random(5)) in ({}, {'pet_food': 1}, {'feed': 1})
    FOOD._inv(a)['earned'] = {}
    total = 0
    for _ in range(100):
        total += sum(FOOD.on_slot(a, 50.0, T0, rng).values())
    assert total == FOOD.SLOT_DAILY_CAP
    # Sandığa düşer, envantere değil; dokununca geçer.
    assert a['food']['pet_food'] == 0 and a['food']['feed'] == 0
    assert sum(FOOD.chest(a).values()) == FOOD.SLOT_DAILY_CAP
    out = fw.claim_food_chest('a', now=T0)
    assert out['ok'] and sum(out['got'].values()) == FOOD.SLOT_DAILY_CAP
    assert sum(out['food']['chest'].values()) == 0
    assert fw.claim_food_chest('a', now=T0)['code'] == 'chest_empty'
    # Normal çevirmede düşme seyrek.
    b = s._data['accounts']['b']
    drops = sum(1 for _ in range(1000) if FOOD.on_slot(b, 0.0, T0 + 86_400 * 2, rng))
    assert drops <= FOOD.SLOT_DAILY_CAP


def test_slot_spin_through_service_never_breaks(env, tmp_path):
    s, fw = env
    svc = Phase4Service(s)
    s._data['accounts']['a']['salon_chips'] = 1_000_000
    for _ in range(30):
        out = svc.play_side_game('a', 'slot', wager=100)
        assert out.get('ok', True) is not False
        if out.get('food_drop'):
            assert set(out['food_drop']) <= {'pet_food', 'feed'}
        assert set(out.get('food_chest', {})) <= {'pet_food', 'feed'}
    assert s.get('a')['chips'] == 100_000  # gerçek altın değişmez

def test_slot_uses_salon_balance_without_spending_or_blocking_table_wallet(env):
    s, _ = env
    svc = Phase4Service(s)
    account = s._data['accounts']['a']
    account['salon_chips'] = 1_000
    account['match_locks'] = {'active_table': {'amount': 90_000, 'until': 4_000_000_000}}
    original_locks = {'active_table': {'amount': 90_000, 'until': 4_000_000_000}}

    out = svc.play_side_game('a', 'slot', wager=100, active_lines=[1])

    assert out.get('ok') is True
    saved = s.get('a')
    assert saved['chips'] == 100_000  # masa/normal altın bakiyesi değişmez
    assert saved['match_locks'] == original_locks  # masa giriş kilidi aynen korunur
    assert saved['salon_chips'] == out['wallet']['salon_chips']
    payout = int(out.get('payout_coins', 0))
    bonus = round(payout * int(out.get('event_bonus_percent', 0)) / 100)
    assert int(out.get('event_bonus_coins', 0)) == bonus
    assert saved['salon_chips'] == 1_000 - 100 + payout + bonus


def test_feed_uses_food_and_auto_free(env):
    s, fw = env
    fw.adopt('a', 'cat', now=T0)
    assert FOOD.FOOD_REQUIRED is True
    # Envanter boş: bugünkü ücretsiz pay otomatik gelir, 1 mama harcanır.
    ok = fw.pet_action('a', 'cat', 'feed', now=T0)
    assert ok['ok'] and ok['food']['inventory']['pet_food'] == 2 and ok['food']['free_claimed']
    s._data['accounts']['a']['food']['pet_food'] = 0
    r = fw.pet_action('a', 'cat', 'feed', now=T0 + 3600)
    assert r['code'] == 'no_pet_food'
    # Ertesi gün yeni ücretsiz pay
    assert fw.pet_action('a', 'cat', 'feed', now=T0 + 86_400)['ok']


def test_other_pet_actions_free(env):
    s, fw = env
    fw.adopt('a', 'dog', now=T0)
    s._data['accounts']['a'].setdefault('food', {})['free_day'] = '9999-12-31'
    assert fw.pet_action('a', 'dog', 'pet', now=T0)['ok']
    assert fw.pet_action('a', 'dog', 'play', now=T0)['ok']


def test_animal_needs_feed_cycle(env):
    s, fw = env
    assert fw.buy_animal('a', 'chicken', now=T0)['ok']
    v = fw.farm_view('a', now=T0)['animals'][0]
    assert not v['hungry'] and v['stored'] == 0 and v['seconds_to_next'] == 3600
    # 5 saat sonra 3 yumurta (kota 3), daha fazlası yok
    v = fw.farm_view('a', now=T0 + 5 * 3600)['animals'][0]
    assert v['stored'] == 3
    out = fw.collect_animals('a', now=T0 + 5 * 3600)
    assert out['ok'] and out['items']['egg'] == 3 and out['salon_chips_gained'] == 3 * 400
    v = fw.farm_view('a', now=T0 + 6 * 3600)['animals'][0]
    assert v['hungry'] and v['stored'] == 0
    assert fw.collect_animals('a', now=T0 + 9 * 3600)['code'] == 'nothing_ready'
    # yemle besle (ücretsiz pay otomatik)
    fed = fw.feed_animals('a', now=T0 + 9 * 3600)
    assert fed['ok'] and fed['food']['inventory']['feed'] == 2
    assert fw.feed_animals('a', now=T0 + 9 * 3600)['code'] == 'animal_not_hungry'
    v = fw.farm_view('a', now=T0 + 10 * 3600)['animals'][0]
    assert v['stored'] == 1 and not v['hungry']


def test_animal_partial_collect_keeps_remaining(env):
    s, fw = env
    fw.buy_animal('a', 'chicken', now=T0)
    assert fw.collect_animals('a', now=T0 + 3600)['items']['egg'] == 1
    v = fw.farm_view('a', now=T0 + 3600)['animals'][0]
    assert not v['hungry'] and v['left_in_feed'] == 2
    assert fw.collect_animals('a', now=T0 + 3 * 3600)['items']['egg'] == 2
    assert fw.farm_view('a', now=T0 + 3 * 3600)['animals'][0]['hungry']


def test_old_animal_record_migrates_fed(env):
    s, fw = env
    f = s._data['accounts']['a'].setdefault('farm', {})
    fw.farm_view('a', now=T0)
    f['animals'].append({'id': 'cow-1-old', 'kind': 'cow', 'since': T0})
    v = fw.farm_view('a', now=T0 + 8 * 3600)['animals'][0]
    assert not v['hungry'] and v['stored'] == 2


def test_no_feed_when_empty(env):
    s, fw = env
    s._data['accounts']['a']['chips'] = 1_000_000
    assert fw.buy_animal('a', 'cow', now=T0)['ok']
    fw.collect_animals('a', now=T0 + 9 * 3600)
    food = s._data['accounts']['a'].setdefault('food', {})
    food['free_day'] = '2027-01-15'
    food['feed'] = 0
    r = fw.feed_animals('a', now=T0 + 9 * 3600)
    assert r['code'] == 'no_feed'


def test_harvest_gives_feed(env):
    s, fw = env
    fw.plant('a', 0, 'corn', now=T0)
    fw.plant('a', 1, 'wheat', now=T0)
    out = fw.harvest('a', now=T0 + 3 * 3600)
    assert out['ok'] and out['feed_gained'] == 4
    assert out['food']['inventory']['feed'] == 4


def test_table_pet_only_when_fed(env):
    s, fw = env
    assert s.table_view('a')['pet'] is None
    fw.adopt('a', 'cat', 'Pamuk')
    tv = s.table_view('a')['pet']
    assert tv['kind'] == 'cat' and tv['name'] == 'Pamuk'
    s._data['accounts']['a']['pets']['cat']['hunger'] = 5.0
    assert s.table_view('a')['pet'] is None


def test_summary_badge_counts_free_food(env):
    s, fw = env
    assert fw.summary('a', now=T0)['free_food'] == 1
    fw.claim_free_food('a', now=T0)
    assert fw.summary('a', now=T0)['free_food'] == 0


def test_harvest_feed_capped(env):
    s, fw = env
    a = s._data['accounts']['a']
    assert sum(FOOD.on_harvest(a, 4, T0) for _ in range(5)) == FOOD.HARVEST_FEED_CAP
