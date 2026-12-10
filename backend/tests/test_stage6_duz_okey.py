"""Düz Okey modu: 14/15 dağıtım, bitirme kontrolü, botlu tam oyun, 106 taş korunumu."""
from app.domain.models import Color, Tile
from app.services.game_runtime import Room, duz_hand_complete, duz_finish_options


def _t(c, n, k=0):
    return Tile(f'{c.value}-{n}-{k}', c, n, False)


def test_duz_deal_is_14_and_15():
    r = Room(seed=7, variant='duz')
    counts = sorted(len(p.hand) for p in r.state.players.values())
    assert counts == [14, 14, 14, 15]
    assert r.state.variant == 'duz'
    assert r.audit_state() == []


def test_duz_complete_series_and_pairs():
    r = Room(seed=1, variant='duz')
    rules = r.service.rules
    jn = r.state.joker.joker_number
    # Okey sayısından uzak, okey/sahte okey olmayan taşlarla temiz el kur.
    def safe(n):
        return n != jn
    nums = [n for n in range(1, 14) if safe(n)]
    hand = []
    # 4+4+3+3 = 14 taş: renk serileri
    for color, start, size in ((Color.RED, 0, 4), (Color.BLUE, 0, 4), (Color.BLACK, 0, 3), (Color.YELLOW, 0, 3)):
        run = None
        for i in range(0, 13):
            cand = list(range(i + 1, i + 1 + size))
            if all(1 <= x <= 13 and safe(x) for x in cand):
                run = cand; break
        hand += [_t(color, x) for x in run]
    assert duz_hand_complete(rules, hand) == 'series'
    # Bir taşı boz -> tamamlanmamış
    broken = hand[:-1] + [_t(Color.RED, nums[-1], 1) if nums[-1] not in (1,2,3,4) else _t(Color.RED, 12, 1)]
    assert duz_hand_complete(rules, broken) is None
    # 7 çift
    pairs = []
    for n in nums[:7]:
        pairs += [_t(Color.RED, n, 0), _t(Color.RED, n, 1)]
    assert duz_hand_complete(rules, pairs) == 'pairs'
    opts = duz_finish_options(rules, pairs + [_t(Color.BLUE, nums[0], 0)])
    assert f'blue-{nums[0]}-0' in opts


def test_duz_blocks_101_actions_and_left_tile_not_mandatory():
    r = Room(seed=3, variant='duz')
    seat = r.state.current_seat
    assert r.action(seat, 'open_series', {}).code == 'not_in_duz'
    p = r.state.player(seat)
    first = p.hand[0].id
    assert r.action(seat, 'discard', {'tile_id': first}).ok
    nxt = r.state.current_seat
    assert r.action(nxt, 'take_left', {}).ok
    assert r.state.player(nxt).pending_left_tile_id is None
    # Soldan aldığı taşı hemen geri atabilir (zorunlu kullanım yok).
    assert r.action(nxt, 'discard', {'tile_id': first}).ok


def test_duz_bad_finish_rejected():
    r = Room(seed=11, variant='duz')
    seat = r.state.current_seat
    tid = r.state.player(seat).hand[0].id
    if tid not in r.duz_options(seat):
        res = r.action(seat, 'finish', {'tile_id': tid})
        assert not res.ok and res.code == 'hand_not_complete'
        assert len(r.state.player(seat).hand) == 15


def test_duz_full_bot_games_end_and_score():
    finished_by_player = 0
    for seed in range(40):
        r = Room(seed=seed, variant='duz', max_rounds=1)
        for s in range(4):
            r.state.player(s).bot = True
        guard = 0
        while r.state.phase != 'finished' and guard < 400:
            r.bot_turn(r.state.current_seat); guard += 1
            assert r.audit_state() == []
        assert r.state.phase == 'finished'
        if r.state.round_end_reason == 'finish':
            finished_by_player += 1
            w = r.state.winner_seat
            assert r.state.round_scores[w] == int(r.state.player(w).penalty or 0)
            assert all(v >= 2 for s, v in r.state.round_scores.items() if s != w)
        else:
            assert all(r.state.round_scores[s] == int(r.state.player(s).penalty or 0) for s in range(4))
        assert r.state.match_finished
    assert finished_by_player > 0


def test_duz_live_bot_steps_one_tile_at_a_time():
    r = Room(seed=4, variant='duz')
    for s in range(4):
        r.state.player(s).bot = True
    r.bot_pace_ms = 0
    seat = r.state.current_seat
    assert r.state.phase == 'discard'
    assert r.run_bots_until_human()
    # Açılışta elde 15 taş vardır: ilk vuruş yalnız atıştır, çekmek aynı karede olmaz.
    assert r.state.current_seat != seat
    nxt = r.state.current_seat
    assert r.state.phase == 'draw'
    assert r.run_bots_until_human()
    assert r.state.current_seat == nxt and r.state.phase == 'discard'
    assert r.run_bots_until_human()
    assert r.state.current_seat != nxt


def test_duz_public_state_shape():
    r = Room(seed=5, variant='duz')
    st = r.public_state(r.state.current_seat)
    assert st['game_type'] == 'duz'
    assert 'finish' in st['available_actions']
    assert st['opening_preview_score'] == 0


def _pull(room, pred):
    pools = [room.state.stock]
    pools.extend(p.hand for p in room.state.players.values())
    pools.extend(room.state.discard_piles.values())
    for pool in pools:
        for i, tile in enumerate(pool):
            if pred(tile):
                return pool.pop(i)
    raise AssertionError('tile not found')


def test_duz_discarding_okey_costs_two():
    r = Room(seed=9, variant='duz')
    seat = r.state.current_seat
    rules = r.service.rules
    okey = next((t for t in r.state.player(seat).hand if rules._is_joker(t)), None)
    if okey is None:
        okey = _pull(r, rules._is_joker)
        r.state.player(seat).hand.append(okey)
    res = r.discard(seat, okey.id)
    assert res.ok and res.payload['penalty'] == 2 and res.payload['okey_discard'] is True
    assert r.state.player(seat).penalty == 2
    assert r.state.player(seat).penalty_log[-1]['reason'] == 'okey_discard'
    assert r.state.player(seat).penalty_log[-1]['amount'] == 2
    assert r.state.last_event['type'] == 'duz_okey'
    assert r.state.last_event['data']['penalty'] == 2
    # Normal taş atmak ceza yazmaz.
    nxt = r.state.current_seat
    if r.state.phase == 'draw':
        assert r.draw(nxt, 'stock').ok
    plain = next(t for t in r.state.player(nxt).hand if not rules._is_joker(t))
    assert r.discard(nxt, plain.id).ok
    assert r.state.player(nxt).penalty == 0
    # Deste biterse okey cezası durur.
    r._finish_stock()
    assert r.state.round_scores[seat] == 2
    assert r.state.round_breakdown[seat]['penalty'] == 2
    assert r.state.round_breakdown[seat]['penalty_reasons'][0]['label'] == 'Okey attı'
    assert all(r.state.round_scores[s] == 0 for s in range(4) if s != seat)


def test_duz_finishing_with_okey_is_not_a_discard_penalty():
    r = Room(seed=2, variant='duz')
    rules = r.service.rules
    seat = r.state.current_seat
    jn = r.state.joker.joker_number
    nums = [n for n in range(1, 14) if n != jn]
    hand = []
    for n in nums[:7]:
        hand.append(_pull(r, lambda t, n=n: (not t.fake_joker and t.color == Color.RED and t.number == n and t.id.endswith('-0'))))
        hand.append(_pull(r, lambda t, n=n: (not t.fake_joker and t.color == Color.RED and t.number == n and t.id.endswith('-1'))))
    okey = _pull(r, rules._is_joker)
    p = r.state.player(seat)
    r.state.stock.extend(p.hand)
    p.hand = hand + [okey]
    assert r.duz_options(seat).get(okey.id) == 'pairs'
    res = r.duz_finish(seat, okey.id)
    assert res.ok
    assert r.state.player(seat).penalty == 0
    assert r.state.round_scores[seat] == 0
    assert all(r.state.round_scores[s] == 8 for s in range(4) if s != seat)


def _take_pair_hand(room, rules, count=7):
    """Gösterge bir kopyayı oyundan aldığı için yalnız eldeki iki kopyalı taşlardan çift kur."""
    from collections import defaultdict
    buckets = defaultdict(list)
    pools = [room.state.stock, *[p.hand for p in room.state.players.values()], *room.state.discard_piles.values()]
    for pool in pools:
        for tile in pool:
            if tile.fake_joker or rules._is_joker(tile) or tile.color is None or tile.number is None:
                continue
            buckets[(tile.color, tile.number)].append(tile)
    groups = [tiles[:2] for tiles in buckets.values() if len(tiles) >= 2]
    assert len(groups) >= count
    wanted = {tile.id for group in groups[:count] for tile in group}
    hand = []
    for pool in pools:
        keep = []
        for tile in pool:
            if tile.id in wanted:
                hand.append(tile)
            else:
                keep.append(tile)
        pool[:] = keep
    return hand


def test_duz_okey_penalty_survives_another_players_finish():
    r = Room(seed=6, variant='duz')
    rules = r.service.rules
    seat = r.state.current_seat
    okey = next((t for t in r.state.player(seat).hand if rules._is_joker(t)), None)
    if okey is None:
        okey = _pull(r, rules._is_joker)
        r.state.player(seat).hand.append(okey)
    assert r.discard(seat, okey.id).ok
    assert r.state.player(seat).penalty == 2
    fin = (seat + 1) % 4
    hand = _take_pair_hand(r, rules)
    extra = _pull(r, lambda t: not t.fake_joker and not rules._is_joker(t))
    fp = r.state.player(fin)
    r.state.stock.extend(fp.hand)
    fp.hand = hand + [extra]
    r.state.current_seat = fin
    r.state.phase = 'discard'
    assert r.duz_finish(fin, extra.id).ok
    assert r.state.round_scores[fin] == 0
    row = r.state.round_breakdown[seat]
    assert row['penalty'] == 2
    assert row['base'] >= 2
    assert r.state.round_scores[seat] == row['base'] + 2

