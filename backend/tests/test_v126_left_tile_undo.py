"""Denetim 14.12 + sahip kuralı: soldan alınan taş ya pere/çifte işlenir ya da
geri bırakılıp desteden çekilir. "İşle + geri al" bu zorunluluğu kaldırmaz."""
from app.domain.models import Color, JokerContext, Meld, MeldType
from app.services.game_runtime import Room
from app.services.game_service import GameService


def _room():
    r = Room(seed=7, variant='non_fold', entry_fee=1000, assisted=True)
    st = r.state
    tiles = list(st.stock)
    for p in st.players.values():
        tiles += p.hand
        p.hand = []
    for k in st.discard_piles:
        tiles += st.discard_piles[k]
        st.discard_piles[k] = []
    pool = {t.id: t for t in tiles}
    pool[st.indicator.id] = st.indicator
    st.indicator = pool.pop('red-1-0')
    st.joker = JokerContext(Color.RED, 1)
    return r, pool


def test_undo_layoff_restores_left_tile_obligation():
    r, pool = _room()
    st = r.state
    take = lambda *ids: [pool.pop(i) for i in ids]
    st.melds = [Meld('0-series-0', 0, MeldType.RUN, take('blue-3-0', 'blue-4-0', 'blue-5-0'))]
    p0 = st.player(0)
    p0.opened = True
    p0.opening_mode = 'series'
    p0.opening_score = 110
    p0.hand = take('black-9-0', 'yellow-12-0', 'black-13-0', 'yellow-7-0')
    for s in (1, 2, 3):
        st.player(s).hand = take(*list(pool)[:10])
    st.discard_piles[3] = take('blue-6-0')
    st.stock = list(pool.values())
    r.service = GameService(st)
    st.current_seat = 0
    st.phase = 'draw'
    st.started = True
    r.intro_until_ms = 0
    assert r.action(0, 'take_left', {}).ok
    assert r.action(0, 'layoff', {'tile_id': 'blue-6-0', 'meld_id': '0-series-0'}).ok
    assert r.action(0, 'undo_layoff', {}).ok
    assert r.state.player(0).pending_left_tile_id == 'blue-6-0'
    # Başka taş atılamaz: önce soldan alınan taş kullanılmalı ya da geri bırakılmalı.
    assert r.action(0, 'discard', {'tile_id': 'black-9-0'}).code == 'must_use_left_tile_first'
    # Geri bırakıp desteden çekmek serbest (sahip kuralı).
    assert r.action(0, 'return_left', {}).ok
    assert r.action(0, 'draw_stock', {}).ok


def test_left_tile_pair_is_added_even_if_another_pair_comes_first_on_rack():
    """Sahip bildirimi 14.12: seriyle açmış oyuncu soldan çift yapan taşı alıp
    ÇİFT EKLE'ye basınca hata alıyordu (ıstakada önce başka bir çift vardı)."""
    r, pool = _room()
    st = r.state
    take = lambda *ids: [pool.pop(i) for i in ids]
    st.melds = [
        Meld('0-series-0', 0, MeldType.RUN, take('blue-3-0', 'blue-4-0', 'blue-5-0')),
        Meld('1-pair-0', 1, MeldType.PAIR, take('yellow-9-0', 'yellow-9-1')),
    ]
    p0 = st.player(0)
    p0.opened = True
    p0.opening_mode = 'series'
    p0.opening_score = 106
    p0.hand = take('red-10-0', 'red-10-1', 'black-5-0', 'yellow-7-0', 'black-8-0', 'yellow-3-0')
    for s in (1, 2, 3):
        st.player(s).hand = take(*list(pool)[:10])
    st.discard_piles[3] = take('black-5-1')
    st.stock = list(pool.values())
    r.service = GameService(st)
    st.current_seat = 0
    st.phase = 'draw'
    st.started = True
    r.intro_until_ms = 0
    assert r.action(0, 'take_left', {}).ok
    res = r.action(0, 'add_pairs', {'pairs': [['red-10-0', 'red-10-1'], ['black-5-0', 'black-5-1']]})
    assert res.ok, res.code
    p0 = r.state.player(0)
    assert p0.pending_left_tile_id is None
    assert not any(t.id in {'black-5-0', 'black-5-1'} for t in p0.hand)
