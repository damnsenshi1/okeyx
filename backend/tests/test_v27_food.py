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
    assert FOOD.on_match(a, False, T0 + 86_400) == {'pet_food': 1}


def test_settle_match_grants_food(env):
    s, fw = env
    s.settle_match([{'id': 'a', 'name': 'A'}, {'id': 'b', 'name': 'B'}], 'a', 0, 1)
    assert s.get('a')['food']['pet_food'] == 1 and s.get('a')['food']['feed'] == 1
    assert s.get('b')['food']['pet_food'] == 1 and s.get('b')['food']['feed'] == 0


def test_slot_drops_big_win_and_cap(env):
    s, fw = env
    a = s._data['accounts']['a']
    rng = random.Random(1)
    assert sum(FOOD.on_slot(a, 12.0, T0, rng).values()) == FOOD.SLOT_BIG_WIN_DROP
    total = FOOD.SLOT_BIG_WIN_DROP
    for _ in range(100):
        total += sum(FOOD.on_slot(a, 50.0, T0, rng).values())
    assert total == FOOD.SLOT_DAILY_CAP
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
    assert s.get('a')['chips'] == 100_000  # gerçek altın değişmez


def test_feed_requires_food_when_enabled(env, monkeypatch):
    s, fw = env
    fw.adopt('a', 'cat', now=T0)
    monkeypatch.setattr(FOOD, 'FOOD_REQUIRED', True)
    r = fw.pet_action('a', 'cat', 'feed', now=T0)
    assert r['code'] == 'no_pet_food'
    fw.claim_free_food('a', now=T0)
    ok = fw.pet_action('a', 'cat', 'feed', now=T0)
    assert ok['ok'] and ok['food']['inventory']['pet_food'] == 2


def test_feed_free_while_flag_off(env):
    s, fw = env
    fw.adopt('a', 'dog', now=T0)
    assert FOOD.FOOD_REQUIRED is False
    assert fw.pet_action('a', 'dog', 'feed', now=T0)['ok']
    assert fw.food('a', now=T0)['inventory']['pet_food'] == 0


def test_summary_badge_counts_free_food(env):
    s, fw = env
    assert fw.summary('a', now=T0)['free_food'] == 1
    fw.claim_free_food('a', now=T0)
    assert fw.summary('a', now=T0)['free_food'] == 0
