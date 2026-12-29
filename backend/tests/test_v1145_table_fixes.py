"""1.1.45: sahip bildirimleri 29.12.2026."""
import asyncio
import random

from app.api import game
from app.domain.models import Meld, MeldType
from app.services import bot_social
from app.services.bot_social import BotSocial
from app.services.game_service import GameService
from tests.test_multiplayer_matchmaking import _isolated_store, _join, _reset_runtime
from tests.test_v29_quick_rematch_leave import _act, _finished_quick_table
from tests.test_v126_left_tile_undo import _room


def _table(melds, hand, left):
    """Gösterge kırmızı 1, okey kırmızı 2."""
    r, pool = _room()
    st = r.state
    take = lambda ids: [pool.pop(i) for i in ids]
    st.melds = [Meld(i, owner, kind, take(ids)) for i, owner, kind, ids in melds]
    p0 = st.player(0)
    p0.opened, p0.opening_mode, p0.opening_score = True, 'series', 110
    p0.hand = take(hand)
    st.discard_piles[3] = take([left]) if left else []
    for s in (1, 2, 3):
        st.player(s).hand = take([i for i in pool if not i.startswith('red-2')][:10])
    st.stock = list(pool.values())
    r.service = GameService(st)
    st.current_seat, st.phase, st.started, r.intro_until_ms = 0, 'draw', True, 0
    return r


RUN = [('run', 1, MeldType.RUN, ['yellow-10-0', 'yellow-11-0', 'yellow-12-0'])]


def _ids(r, meld):
    return [t.id for t in next(m for m in r.state.melds if m.id == meld).tiles]


def test_left_eight_reaches_run_through_nine_in_hand():
    """Yerde sarı 10-11-12, elde sarı 9, soldan sarı 8: önce 9 sonra 8."""
    r = _table(RUN, ['yellow-9-0', 'black-13-0', 'blue-3-0'], 'yellow-8-0')
    assert r.action(0, 'take_left', {}).ok
    # İlgisiz taş hâlâ işlenemez, taş atılamaz.
    assert r.action(0, 'discard', {'tile_id': 'black-13-0'}).code == 'must_use_left_tile_first'
    assert r.action(0, 'layoff', {'tile_id': 'yellow-9-0', 'meld_id': 'run', 'side': 'start'}).ok
    assert r.state.player(0).pending_left_tile_id == 'yellow-8-0'
    assert r.available_actions(0)['auto_layoff'] is True
    # Yol açıldıktan sonra taş geri bırakılamaz; işlenmesi gerekir.
    assert r.action(0, 'return_left', {}).code == 'left_tile_must_be_used_after_open'
    assert r.action(0, 'layoff', {'tile_id': 'yellow-8-0', 'meld_id': 'run', 'side': 'start'}).ok
    assert _ids(r, 'run') == ['yellow-8-0', 'yellow-9-0', 'yellow-10-0', 'yellow-11-0', 'yellow-12-0']
    assert r.action(0, 'discard', {'tile_id': 'black-13-0'}).ok


def test_dropping_left_eight_directly_or_auto_lays_both():
    for kind, payload in (('layoff', {'tile_id': 'yellow-8-0', 'meld_id': 'run'}), ('auto_layoff', {})):
        r = _table(RUN, ['yellow-9-0', 'black-13-0', 'blue-3-0'], 'yellow-8-0')
        assert r.action(0, 'take_left', {}).ok
        out = r.action(0, kind, payload)
        assert out.ok, (kind, out.code)
        assert len(_ids(r, 'run')) == 5
        assert r.state.player(0).pending_left_tile_id is None
        assert not r.audit_state()


def test_unrelated_tile_stays_blocked_and_finish_tile_is_kept():
    r = _table(RUN + [('b', 1, MeldType.RUN, ['blue-4-0', 'blue-5-0', 'blue-6-0'])], ['yellow-9-0', 'blue-3-0', 'black-13-0'], 'yellow-8-0')
    assert r.action(0, 'take_left', {}).ok
    assert r.action(0, 'layoff', {'tile_id': 'blue-3-0', 'meld_id': 'b'}).code == 'must_use_left_tile'
    # Elde yalnız 9 varken 9 ve 8 birlikte işlenirse atılacak taş kalmaz.
    r = _table(RUN, ['yellow-9-0'], 'yellow-8-0')
    assert r.action(0, 'take_left', {}).ok
    assert not r.action(0, 'layoff', {'tile_id': 'yellow-8-0', 'meld_id': 'run'}).ok
    assert r.action(0, 'return_left', {}).ok


def test_gap_of_two_and_missing_link():
    r = _table(RUN, ['yellow-9-0', 'yellow-8-0', 'blue-3-0'], 'yellow-7-0')
    assert r.action(0, 'take_left', {}).ok
    assert r.action(0, 'layoff', {'tile_id': 'yellow-7-0', 'meld_id': 'run'}).ok
    assert len(_ids(r, 'run')) == 6
    r = _table(RUN, ['yellow-9-0', 'black-4-0', 'blue-3-0'], 'yellow-7-0')
    assert r.action(0, 'take_left', {}).ok
    assert r.action(0, 'layoff', {'tile_id': 'yellow-7-0', 'meld_id': 'run'}).code == 'illegal_layoff'
    assert r.action(0, 'layoff', {'tile_id': 'yellow-9-0', 'meld_id': 'run'}).code == 'must_use_left_tile'


PAIRS = [('pair', 1, MeldType.PAIR, ['black-7-0', 'black-7-1'])]


def test_okey_pair_partner_is_chosen_by_player():
    r = _table(PAIRS, ['black-13-0', 'yellow-5-0', 'red-2-0', 'blue-9-0'], None)
    assert r.action(0, 'draw_stock', {}).ok
    assert r.state.joker.is_real_joker(next(t for t in r.state.player(0).hand if t.id == 'red-2-0'))
    # Okey tek başına bırakılınca oyun ıstakadaki ilk taşla eşleştirmez.
    assert r.action(0, 'layoff', {'tile_id': 'red-2-0', 'meld_id': 'pair'}).code == 'okey_needs_partner'
    assert r.action(0, 'layoff_pair', {'tile_id': 'red-2-0'}).code == 'okey_needs_partner'
    assert r.action(0, 'add_pairs', {}).code in ('okey_needs_partner', 'pair_processed')
    out = r.action(0, 'layoff_pair', {'tile_id': 'red-2-0', 'mate_id': 'yellow-5-0'})
    assert out.ok, out.code
    assert {t.id for t in r.state.melds[-1].tiles} == {'red-2-0', 'yellow-5-0'}


def test_real_twin_wins_over_okey():
    r = _table(PAIRS, ['red-2-0', 'yellow-5-0', 'yellow-5-1', 'blue-9-0'], None)
    assert r.action(0, 'draw_stock', {}).ok
    assert r.action(0, 'layoff_pair', {'tile_id': 'yellow-5-0'}).ok
    assert {t.id for t in r.state.melds[-1].tiles} == {'yellow-5-0', 'yellow-5-1'}


def test_quick_table_everyone_is_ready_except_undecided(tmp_path, monkeypatch):
    _reset_runtime()
    store = _isolated_store(tmp_path)
    monkeypatch.setattr(game, 'STORE', store)
    monkeypatch.setattr(game, '_persist_runtime', lambda force=False: None)
    rows = [asyncio.run(game.quick_room(_join(store, f'p{i}'))) for i in (1, 2)]
    st = game._state(rows[-1]['room_id'], rows[-1]['seat'])
    assert all(p['ready'] for p in st['players'] if p['player_id'])

    store, rid, m, seat = _finished_quick_table(tmp_path, monkeypatch)
    _act(rid, m, seat['p1'], 'rematch', 'a')
    view = game._state(rid, seat['p2'])
    ready = {p['player_id']: p['ready'] for p in view['players']}
    assert ready['p1'] is True and ready['p2'] is False and view['rematch_waiting_choice'] is True
    _act(rid, m, seat['p2'], 'rematch', 'b')
    view = game._state(rid, seat['p2'])
    assert next(p for p in view['players'] if p['player_id'] == 'p2')['ready'] is True


class _Socket:
    def __init__(self):
        self.sent, self.closed = [], None

    async def send_json(self, x):
        self.sent.append(x)

    async def close(self, code=1000):
        self.closed = code


def test_dropped_player_no_longer_sees_the_bots_hand(tmp_path, monkeypatch):
    """Ekranda ıstaka duruyor ama koltukta bot Kemal oynuyordu."""
    store, rid, m, seat = _finished_quick_table(tmp_path, monkeypatch)
    _act(rid, m, seat['p1'], 'rematch', 'a')
    ws = _Socket()
    game.SOCKETS[rid] = {seat['p4']: [ws]}
    m['quick_fill_at'] = game._now() - 1

    async def run():
        await game._quick_fill_after_delay(rid)
        await asyncio.sleep(.05)

    asyncio.run(run())
    assert game.ROOMS[rid].state.player(seat['p4']).bot
    assert [x['code'] for x in ws.sent if x['type'] == 'kicked'] == ['rematch_not_chosen']
    assert ws.closed == 4409
    assert not any(x['type'] == 'state' for x in ws.sent)
    assert seat['p4'] not in game.SOCKETS[rid]


# ------------------------------------------------------------- Bot sohbeti

def _run(social, seconds, **kw):
    out, base = [], dict(match='m', bots=[1, 2, 3], humans=[0], events=[], talk=[], playing=True, turn_seat=1)
    for i in range(seconds):
        out += [(i, x) for x in social.tick(now=1000.0 + i, **{**base, **{k: (v(i) if callable(v) else v) for k, v in kw.items()}})]
    return out


def test_bots_talk_sometimes_but_never_flood():
    for seed in range(12):
        out = _run(BotSocial(random.Random(seed)), 1800)
        lines = [i for i, x in out if x['kind'] == 'text']
        gifts = [i for i, x in out if x['kind'] == 'gift']
        assert 3 <= len(lines) <= BotSocial.MAX_LINES
        assert len(gifts) <= BotSocial.MAX_GIFTS
        assert all(b - a >= BotSocial.MIN_GAP for a, b in zip(lines, lines[1:]))
        assert all(x['value'] in bot_social.GIFTS and x['to_seat'] == 0 for _, x in out if x['kind'] == 'gift')


def _all(*kinds):
    return {x for k in kinds for pool in bot_social.LINES[k].values() for x in pool}


def test_bots_answer_and_never_claim_to_be_human():
    for seed in range(20):
        ask = {'id': 'q', 'seat': 0, 'kind': 'text', 'value': 'sen bot musun?'}
        out = _run(BotSocial(random.Random(seed)), 12, talk=lambda i: [ask] if i >= 2 else [])
        assert out and out[0][1]['value'] in bot_social.LINES['honest']['calm']
        thanks = _run(BotSocial(random.Random(seed)), 15, talk=lambda i: [{'id': 'g', 'seat': 0, 'kind': 'gift', 'gift_id': 'tea', 'to_seat': 2}] if i >= 2 else [])
        assert all(x['seat'] == 2 and x['value'] in _all('treat') for _, x in thanks)


def test_bots_are_silent_when_chat_and_gifts_are_off_or_no_one_is_there():
    assert not _run(BotSocial(random.Random(1)), 1500, chat_on=False, gifts_on=False)
    assert not _run(BotSocial(random.Random(1)), 1500, humans=[])
    assert not _run(BotSocial(random.Random(1)), 1500, bots=[])


def test_bot_social_changes_no_account_and_skips_takeover_seat(tmp_path, monkeypatch):
    _reset_runtime()
    store = _isolated_store(tmp_path)
    monkeypatch.setattr(game, 'STORE', store)
    monkeypatch.setattr(game, '_persist_runtime', lambda force=False: None)
    rows = [asyncio.run(game.quick_room(_join(store, f'p{i}'))) for i in (1, 2)]
    rid, a, b = rows[0]['room_id'], rows[0]['seat'], rows[1]['seat']
    room, m = game.ROOMS[rid], game.ROOM_META[rid]
    assert game._fill_bots_and_start(rid)
    room.intro_until_ms = 0
    m['connected'].update({a: True, b: True})
    room.state.player(b).bot = True  # p2'nin yerine geçici bot
    before = {p: (store.get(p)['chips'], len(store.get(p).get('gifts_received') or [])) for p in ('p1', 'p2')}
    random.seed(3)
    game.BOT_SOCIAL.clear(); game._BOT_SOCIAL_AT.clear()
    now = game._now()
    for i in range(1500):
        game._bot_social_tick(rid, room, m, now + i * 1.01)
    said = m['chat'] + m.get('reactions', [])
    assert said and all(x['seat'] not in (a, b) and not x['player_id'] for x in said)
    assert before == {p: (store.get(p)['chips'], len(store.get(p).get('gifts_received') or [])) for p in ('p1', 'p2')}


# ------------------------------------------- Şakacı botlar (29.12.2026)

def _gift(i, gift, seat=0, to=2):
    return {'id': i, 'seat': seat, 'kind': 'gift', 'gift_id': gift, 'to_seat': to}


def test_every_gift_has_the_right_kind_of_answer():
    from app.services.account_store import GIFT_CATALOG
    ids = [i for group in bot_social.GIFT_KIND.values() for i in group]
    assert len(ids) == len(set(ids))
    assert set(ids) == set(GIFT_CATALOG), set(GIFT_CATALOG) ^ set(ids)
    for thrown in ('punch', 'rolling_pin', 'pan', 'mud', 'bomb', 'snowball'):
        assert bot_social.gift_reply(thrown) in ('hit', 'mess', 'scare')
    assert set(bot_social.GIFTS) | set(bot_social.PAYBACK) <= set(GIFT_CATALOG)


def test_punch_right_after_tea_is_never_thanked():
    for seed in range(60):
        talk = lambda i: [] if i < 2 else [_gift('a', 'tea')] if i < 3 else [_gift('a', 'tea'), _gift('b', 'punch')]
        said = [x['value'] for _, x in _run(BotSocial(random.Random(seed)), 20, talk=talk) if x['kind'] == 'text']
        assert not set(said) & _all('treat', 'thanks'), said
        assert set(said) <= _all('hit')


def test_payback_is_rare_soft_and_never_first():
    thrown = calm = 0
    for seed in range(300):
        out = [x for _, x in _run(BotSocial(random.Random(seed)), 15, talk=lambda i: [_gift('p', 'punch')] if i >= 2 else [])]
        back = [x for x in out if x['kind'] == 'gift']
        assert len(back) <= 1
        thrown += len(back)
        assert all(x['seat'] == 2 and x['to_seat'] == 0 and x['value'] in bot_social.PAYBACK for x in back)
        calm += sum(x['kind'] == 'gift' for _, x in _run(BotSocial(random.Random(seed)), 15, talk=lambda i: [_gift('p', 'tea')] if i >= 2 else []))
    assert 60 < thrown < 150 and calm == 0
    spam = _run(BotSocial(random.Random(5)), 600, talk=lambda i: [_gift(f'x{i}', 'punch')], turn_seat=1)
    assert sum(x['value'] in bot_social.PAYBACK for _, x in spam) <= BotSocial.MAX_PAYBACK
    assert not any(x['kind'] == 'gift' for _, x in _run(BotSocial(random.Random(5)), 600, talk=lambda i: [_gift(f'x{i}', 'punch')], gifts_on=False))


def test_losing_or_taking_the_okey_and_penalties_get_fitting_lines():
    ev = lambda kind, seat, by=None: (lambda i: [{'seq': 1, 'type': 'draw_stock', 'seat': 1}] + ([{'seq': 5, 'type': kind, 'seat': seat, 'data': {'by': by}}] if i >= 2 else []))
    for seed in range(20):
        lost = _run(BotSocial(random.Random(seed)), 10, events=ev('okey_taken', 3, 0))
        assert [x['seat'] for _, x in lost] == [3] and lost[0][1]['value'] in _all('okey_lost')
        took = _run(BotSocial(random.Random(seed)), 10, events=ev('okey_taken', 0, 1))
        assert [x['seat'] for _, x in took] == [1] and took[0][1]['value'] in _all('okey_stole')
        slip = _run(BotSocial(random.Random(seed)), 10, events=ev('useful_discard', 2))
        assert all(x['seat'] == 2 and x['value'] in _all('slip') for _, x in slip)


def test_tone_is_playful_but_never_rude_or_too_intimate():
    from app.api.game import _moderate_chat_text
    bad = ('aptal', 'salak', 'mal ', 'gerizekalı', 'ezik', 'canım', 'aşkım', 'tatlım', 'bebeğim', 'lan', 'amk', 'defol')
    for kind, moods in bot_social.LINES.items():
        assert set(moods) == set(bot_social.MOODS), kind
        for line in (x for pool in moods.values() for x in pool):
            assert len(line) <= 60 and _moderate_chat_text(line) == line
            assert not any(w in f' {line.lower()} ' for w in bad), line


def test_real_table_punch_reaches_the_bot(tmp_path, monkeypatch):
    _reset_runtime()
    store = _isolated_store(tmp_path)
    monkeypatch.setattr(game, 'STORE', store)
    monkeypatch.setattr(game, '_persist_runtime', lambda force=False: None)
    row = asyncio.run(game.quick_room(_join(store, 'p1')))
    rid, me = row['room_id'], row['seat']
    room, m = game.ROOMS[rid], game.ROOM_META[rid]
    assert game._fill_bots_and_start(rid)
    room.intro_until_ms = 0
    m['connected'][me] = True
    game.BOT_SOCIAL.clear(); game._BOT_SOCIAL_AT.clear()
    now = game._now()
    game._bot_social_tick(rid, room, m, now)
    bot = next(s for s in range(4) if s != me)
    game.BOT_SOCIAL[rid].rng = random.Random(1)
    asyncio.run(game.table_chat(rid, game.ChatIn(seat=me, reconnect_token=m['seat_tokens'][me], kind='gift', value='punch', to_seat=bot)))
    for i in range(1, 12):
        game._bot_social_tick(rid, room, m, now + i * 1.1)
    said = [x['value'] for x in m['chat'] if x['seat'] == bot]
    assert said and set(said) <= _all('hit')
