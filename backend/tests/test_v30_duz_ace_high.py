"""Klasik (Düz) Okey: 1, 13'ün arkasına konabilir (11-12-13-1). 101 değişmez."""
from app.domain.models import Color, Tile, JokerContext
from app.domain.rules import Rules101
from app.services.game_runtime import Room, duz_finish_options, duz_hand_complete

R, K, B, Y = Color.RED, Color.BLACK, Color.BLUE, Color.YELLOW


def tl(i, c, n):
    return Tile(i, c, n, False)


def user_hand():
    # Kullanıcı ekranı (20.11.22): gösterge siyah 8 → okey siyah 9
    return [
        tl('b11', B, 11), tl('b12', B, 12), tl('b13', B, 13), tl('b1', B, 1),
        tl('b3', B, 3), tl('k3', K, 3), tl('y3', Y, 3), tl('r3', R, 3),
        tl('y12', Y, 12), tl('k12', K, 12), tl('r12', R, 12),
        tl('k13', K, 13), tl('r13', R, 13), tl('y13', Y, 13),
        tl('r13b', R, 13),
    ]


def test_user_hand_finishes_by_discarding_red13():
    rules = Rules101(JokerContext(K, 8))
    opts = duz_finish_options(rules, user_hand())
    assert opts.get('r13b') == 'series' or opts.get('r13') == 'series'


def test_duz_finish_in_room():
    room = Room(seed=3001, variant='duz')
    room.state.joker = JokerContext(K, 8)
    room.service.rules = Rules101(room.state.joker)
    room.state.current_seat = 0
    room.state.phase = 'discard'
    room.state.player(0).hand = user_hand()
    r = room.duz_finish(0, 'r13b')
    assert r.ok, r.code
    assert room.state.winner_seat == 0


def test_wrap_and_101_unchanged():
    rules = Rules101(JokerContext(K, 8))
    assert rules.validate_meld_duz([tl('aB12', B, 12), tl('bB13', B, 13), tl('cB1', B, 1)]).valid
    assert not rules.validate_meld_duz([tl('aB13', B, 13), tl('bB1', B, 1), tl('cB2', B, 2)]).valid
    assert not rules.validate_meld_duz([tl('aB12', B, 12), tl('bB1', B, 1), tl('cB2', B, 2)]).valid
    # okey 13'ün yerini tutabilir: 12-okey-1
    assert rules.validate_meld_duz([tl('aB12', B, 12), tl('jK9', K, 9), tl('cB1', B, 1)]).valid
    # 1-2-3 hâlâ geçerli
    assert rules.validate_meld_duz([tl('aB1', B, 1), tl('bB2', B, 2), tl('cB3', B, 3)]).valid
    # 101 kuralı değişmedi
    assert not rules.validate_meld([tl('aB12', B, 12), tl('bB13', B, 13), tl('cB1', B, 1)]).valid
    hand = user_hand()[:-1]
    assert duz_hand_complete(rules, hand) == 'series'
