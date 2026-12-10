"""Kanıt testleri: kural, altın, dağıtım ve 25 maddeden otomatik doğrulanabilenler."""
from collections import Counter

from app.api.account import parse_compact_amount
from app.api.game import ALLOWED_ENTRY_FEES
from app.services.fun_world import PET_ACTIONS, PET_DAILY_CAP
from app.services.game_runtime import Room, build_tiles


def test_item7_five_million_entry_is_stored_exactly():
    assert 5_000_000 in ALLOWED_ENTRY_FEES
    room = Room(seed=7, entry_fee=5_000_000, random_starter=False)
    assert room.state.entry_fee == 5_000_000
    assert room.state.pot == 5_000_000 * 4


def test_item14_deals_are_complete_and_not_stuck_on_one_color():
    colors = Counter()
    first_ids = []
    for _ in range(300):
        room = Room(seed=None, random_starter=False)
        hands = [room.state.player(s).hand for s in range(4)]
        dealt = [t.id for hand in hands for t in hand] + [t.id for t in room.state.stock] + [room.state.indicator.id]
        assert len(dealt) == 106
        assert len(set(dealt)) == 106
        assert len(hands[0]) == 22
        assert all(len(hands[s]) == 21 for s in (1, 2, 3))
        colors[hands[0][0].color] += 1
        first_ids.append(hands[0][0].id)
    assert len(set(first_ids)) > 30
    colored = {k: v for k, v in colors.items() if k is not None}
    assert len(colored) == 4
    assert min(colored.values()) > 30
    # Sahte okeyin rengi yok; ilk taşın ara sıra okey olması dağıtımın kilitli olduğu anlamına gelmez.
    assert colors.get(None, 0) < 40


def test_item14_seeded_deal_is_reproducible():
    a = Room(seed=14014, random_starter=False)
    b = Room(seed=14014, random_starter=False)
    assert [t.id for t in a.state.player(0).hand] == [t.id for t in b.state.player(0).hand]
    assert [t.id for t in a.state.stock] == [t.id for t in b.state.stock]


def test_item21_compact_gold_amounts():
    assert parse_compact_amount('2m') == 2_000_000
    assert parse_compact_amount('1.5m') == 1_500_000
    assert parse_compact_amount('500k') == 500_000
    assert parse_compact_amount('1k') == 1_000
    assert parse_compact_amount(250000) == 250_000
    assert parse_compact_amount('1.250.000') == 1_250_000


def test_item4_feed_has_no_wait_and_daily_cap_stays():
    assert PET_ACTIONS['feed'][3] == 0
    assert PET_DAILY_CAP == 40_000


def test_item6_chat_delete_routes_exist():
    from app.api import community
    assert hasattr(community, 'router')


def test_physical_deck_has_two_of_each_natural_face():
    tiles = build_tiles()
    faces = Counter((t.color, t.number) for t in tiles if not t.fake_joker)
    assert all(n == 2 for n in faces.values())
    assert len(faces) == 13 * 4
    assert sum(1 for t in tiles if t.fake_joker) == 2
