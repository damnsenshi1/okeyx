"""X/101 göstergesi: istemci (mobile/lib/features/table/series_score.dart) ile
sunucu (Rules101.validate_meld / opening_score) aynı perlere aynı puanı verir.
Örnekler mobile/test/series_score_test.dart ile birebir aynıdır."""
from app.domain.models import Color
from app.domain.rules import Rules101
from tests.test_rules_regression import rules, tile

R, K, B, Y = Color.RED, Color.BLACK, Color.BLUE, Color.YELLOW


def joker():
    # rules(): kırmızı 5 gösterge → gerçek okey kırmızı 6
    return tile('j', R, 6)


def score(g):
    r = rules().validate_meld(g)
    return r.score if r.valid else None


def test_full_rack_120_and_breaking_drops():
    r: Rules101 = rules()
    set13 = [tile('r13', R, 13), tile('k13', K, 13), tile('b13', B, 13), tile('y13', Y, 13)]
    red = [tile(f'r{n}', R, n) for n in (9, 10, 11, 12)]
    black = [tile(f'k{n}', K, n) for n in (5, 6, 7, 8)]
    assert r.opening_score([set13, red, black]) == 120
    # per bozuldu: siyah 6 çıktı → 5 | 7-8 per değil, yalnız geçerli perler sayılır
    assert r.opening_score([set13, red]) == 94
    assert score([black[0]]) is None and score(black[2:]) is None
    # kırmızı 12 ve siyah 8 çıktı → 52 + 30 + 18 = 100
    assert r.opening_score([set13, red[:3], black[:3]]) == 100
    # taş eklendi: siyah 5-9
    assert r.opening_score([set13, red, black + [tile('k9', K, 9)]]) == 129


def test_invalid_melds_score_nothing():
    assert score([tile('a', R, 9), tile('b', K, 6), tile('c', B, 13)]) is None
    assert score([tile('a', R, 10), tile('b', R, 12), tile('c', R, 11), tile('d', Y, 2)]) is None
    assert score([tile('a', R, 5), tile('b', R, 5), tile('c', B, 5)]) is None
    assert score([tile('a', R, 12), tile('b', R, 13), tile('c', R, 1)]) is None


def test_joker_takes_highest_value_like_client():
    assert score([tile('a', R, 9), joker(), tile('c', R, 11)]) == 30
    assert score([tile('a', B, 5), tile('b', B, 6), joker()]) == 18
    assert score([tile('a', K, 12), tile('b', K, 13), joker()]) == 36
    assert score([tile('a', R, 7), tile('b', B, 7), joker()]) == 21
