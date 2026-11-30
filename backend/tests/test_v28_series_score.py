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


def test_open_series_with_left_tile_and_loose_tiles_on_rack():
    """Kullanıcı ekranı (20.11.20): ıstakada 138'lik perler + dağınık taş grupları,
    soldan alınan taş seride. İstemci her görsel grubu gönderse bile sunucu dağınık
    taşları elde bırakıp açar (must_keep_finish_tile vermez)."""
    from app.services.game_runtime import Room
    from app.domain.models import Tile
    room = Room(seed=2811, random_starter=False)
    j = room.state.joker
    c0, c1, c2 = [c for c in Color if c != j.joker_color][:3]
    p = room.state.player(0)
    room.state.phase = 'draw'
    room.state.current_seat = 0
    a = [tile(f'a{n}', c0, n) for n in (9, 10, 11, 12)]                     # 42
    okey = Tile('okey', j.joker_color, j.joker_number, False)
    b = [okey, tile('b12', c1, 12), tile('b13', c1, 13)]                    # 36
    c = [tile(f'c{n}', c2, n) for n in (8, 9, 10)]                          # 27
    d = [tile('d10', c1, 10), tile('d11', c1, 11)]                          # + soldan 12 → 33
    junk1 = [tile('j1', c0, 9), tile('j2', c1, 6), tile('j3', c2, 6), tile('j4', c1, 9), tile('j5', c0, 5)]
    junk2 = [tile('k1', c0, 6), tile('k2', c1, 8), tile('k3', c2, 1), tile('k4', c2, 4)]
    p.hand = a + b + c + d + junk1 + junk2
    assert len(p.hand) == 21
    room.state.discard_piles[3] = [tile('left12', c1, 12)]
    assert room.draw(0, 'left').ok
    groups = [[t.id for t in g] for g in (a, b, c)] + [['d10', 'd11', 'left12'], [t.id for t in junk1], [t.id for t in junk2]]
    r = room.service.open_series(0, groups)
    assert r.ok, r.code
    assert p.opened and p.opening_score == 138
    assert len(p.hand) == 9 and p.pending_left_tile_id is None
