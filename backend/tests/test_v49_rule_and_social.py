"""v49: eşik altı bitiş açılışı, son taş uyarısı, tek açan ödülü, 5 Mn masa, adil dağıtım."""
import time
from collections import Counter

from fastapi.testclient import TestClient

from app.api import game as G
from app.api.ops_extra import morning_push_window
from app.domain.models import Color, Tile
from app.main import app
from app.services.account_store import AccountStore
from app.services.fun_world import FunWorld
from app.services.game_runtime import Room

client = TestClient(app)


def _finish_hand(room):
    j = room.state.joker
    safe = [c for c in Color if c != j.joker_color]
    block = [1, 2, 3, 4] if j.joker_number not in (1, 2, 3, 4) else [5, 6, 7, 8]
    runs = [[Tile(f'r{ci}-{n}', safe[ci], n) for n in block] for ci in range(3)]
    sn = 13 if j.joker_number != 13 else 11
    group = [Tile(f's{i}', safe[i], sn) for i in range(3)]
    last = Tile('last', safe[0], 9 if 9 not in block else 12)
    p = room.state.player(0)
    p.hand = [t for run in runs for t in run] + group + [last]
    p.opened = False
    room.state.current_seat = 0
    room.state.phase = 'discard'
    room.state.min_opening_score = 140
    room.state.variant = 'fold'
    ids = [[t.id for t in run] for run in runs] + [[t.id for t in group]]
    return ids, last


def test_finish_open_below_threshold_keeps_one_tile_and_does_not_raise_fold():
    room = Room(seed=49, random_starter=False)
    ids, last = _finish_hand(room)
    score = room.service.rules.opening_score([[next(t for t in room.state.player(0).hand if t.id == i) for i in g] for g in ids])
    assert 0 < score < 140
    result = room.service.open_series(0, ids)
    assert result.ok, result.code
    assert room.state.player(0).opened
    assert room.state.player(0).opening_score == score
    assert [t.id for t in room.state.player(0).hand] == ['last']
    assert room.state.min_opening_score == 140
    assert result.payload.get('finish_open_below_threshold') is True


def test_below_threshold_with_two_tiles_left_is_still_rejected():
    room = Room(seed=50, random_starter=False)
    ids, last = _finish_hand(room)
    extra = Tile('extra', Color.YELLOW, 1)
    room.state.player(0).hand.append(extra)
    result = room.service.open_series(0, ids)
    assert not result.ok
    assert result.code == 'below_opening_threshold'
    assert room.state.player(0).opened is False


def test_auto_open_accepts_subthreshold_finish_plan():
    room = Room(seed=51, random_starter=False)
    _finish_hand(room)
    result = room.auto_open_series(0)
    assert result.ok, result.code
    assert len(room.state.player(0).hand) == 1


def test_finishing_discard_has_no_useful_warning():
    room = Room(seed=52, random_starter=False)
    ids, last = _finish_hand(room)
    assert room.service.open_series(0, ids).ok
    state = room.public_state(0)
    assert state['penalty_tile_ids'] == []
    before = room.state.player(0).penalty
    thrown = room.discard(0, 'last')
    assert thrown.ok
    assert room.state.player(0).penalty == before
    assert room.state.phase == 'finished'
    assert room.state.winner_seat == 0
    # Aynı turda açıp bitirmek elden bitiştir: açmayan 202×2=404 yazar,
    # açan +202 ceza yazmaz. +101 "işler taş" bu atışa eklenmez.
    assert room.state.round_breakdown[1]['base'] == 404
    assert room.state.round_breakdown[1]['opened'] is False
    assert room.state.round_breakdown[0]['opened'] is True
    assert room.state.round_breakdown[0]['base'] < 0
    assert room.state.round_scores[0] < 0


def test_unopened_gets_202_when_finish_is_not_single_turn():
    room = Room(seed=53, random_starter=False)
    ids, last = _finish_hand(room)
    assert room.service.open_series(0, ids).ok
    # Tur kapanmış gibi: önceki turda açılmış sayılır, elden çarpanı yok.
    room.state.player(0).last_open_batch = None
    room.state.phase = 'discard'
    room.state.current_seat = 0
    before = room.state.player(0).penalty
    thrown = room.discard(0, 'last')
    assert thrown.ok
    assert room.state.player(0).penalty == before
    assert room.state.round_breakdown[1]['base'] == 202
    assert room.state.round_breakdown[1]['opened'] is False
    assert room.state.round_breakdown[0]['base'] == -202
    assert room.state.round_scores[0] < 0


def test_single_opener_turbo_does_not_pay_unopened_second():
    rid = 'pay-single-opener'
    room = Room(seed=7, random_starter=False)
    room.state.turbo = True
    room.state.multiplier = 5
    room.state.entry_fee = 1000
    room.state.match_finished = True
    room.state.total_scores = {0: -202, 1: 202, 2: 40, 3: 80}
    room.state.round_breakdown = {
        0: {'remaining_points': 0, 'opened': True},
        1: {'remaining_points': 10, 'opened': False},
        2: {'remaining_points': 20, 'opened': False},
        3: {'remaining_points': 30, 'opened': False},
    }
    G.ROOMS[rid] = room
    G._ensure_meta(rid)['player_ids'] = {}
    G._settle_if_finished(rid)
    deltas = {row['seat']: row['gross_delta'] for row in G.ROOM_META[rid]['settlement']['rankings']}
    assert deltas[0] > 0
    assert deltas[2] <= 0 and deltas[1] <= 0 and deltas[3] <= 0
    assert G.ROOM_META[rid]['settlement']['winner_seats'] == [0]


def test_settings_keep_five_million_entry_fee():
    pid = 'fee-5m-settings'
    account = G.STORE.ensure(pid, pid, None, None, is_guest=False)
    G.STORE.sync_local_wallet(pid, 20_000_000, 0)
    created = client.post('/api/lobby/rooms', json={
        'player_id': pid,
        'account_token': account['session_token'],
        'entry_fee': 5_000_000,
        'rounds': 1,
    })
    assert created.status_code == 200, created.text
    body = created.json()
    assert body['state']['entry_fee'] == 5_000_000
    updated = client.post(f"/api/game/{body['room_id']}/manage", json={
        'seat': 0,
        'reconnect_token': body['reconnect_token'],
        'action': 'settings',
        'entry_fee': 5_000_000,
    })
    assert updated.status_code == 200, updated.text
    assert updated.json()['state']['entry_fee'] == 5_000_000
    rejected = client.post(f"/api/game/{body['room_id']}/manage", json={
        'seat': 0,
        'reconnect_token': body['reconnect_token'],
        'action': 'settings',
        'entry_fee': 5_000_001,
    })
    assert rejected.status_code == 200
    assert rejected.json()['code'] == 'bad_entry_fee'
    assert G.ROOMS[body['room_id']].state.entry_fee == 5_000_000


def test_deal_is_not_seat_biased_across_two_thousand_hands():
    color_counts = {seat: Counter() for seat in range(4)}
    number_sums = Counter()
    started = time.perf_counter()
    deals = 2000
    for i in range(deals):
        room = Room(seed=20_000 + i, random_starter=False)
        for seat in range(4):
            hand = room.state.player(seat).hand
            assert len(hand) in (21, 22)
            for tile in hand:
                if tile.color is not None:
                    color_counts[seat][tile.color] += 1
                    number_sums[seat] += int(tile.number or 0)
    elapsed = time.perf_counter() - started
    # Her koltuk yaklaşık aynı renk ve sayı payı alır. Oyuncu kimliği dağıtıma girmez.
    totals = [sum(color_counts[s].values()) for s in range(4)]
    assert max(totals) - min(totals) < deals * 2
    for seat in range(4):
        shares = [color_counts[seat][c] / max(1, totals[seat]) for c in Color]
        assert max(shares) < 0.32
        assert min(shares) > 0.18
    means = [number_sums[s] / totals[s] for s in range(4)]
    assert max(means) - min(means) < 0.35
    assert elapsed < 30


def test_morning_window_blocks_evening():
    # 2026-01-01 20:00 TR = 17:00 UTC
    evening = time.mktime((2026, 1, 1, 17, 0, 0, 0, 0, 0)) - time.timezone
    # Use explicit epoch: 2026-01-01 17:00:00 UTC == 20:00 TR
    evening = 1767286800  # 2026-01-01 17:00:00 UTC
    morning = 1767247200  # 2026-01-01 09:00:00 UTC == 12:00? let's compute via helper offsets
    # Türkiye UTC+3. 09:00 TR = 06:00 UTC.
    morning = evening - 11 * 3600  # 06:00 UTC = 09:00 TR
    assert morning_push_window(morning) is True
    assert morning_push_window(evening) is False


def test_dog_level_reward_is_paid_once_inside_daily_cap(tmp_path):
    store = AccountStore(tmp_path / 'pets.json')
    store.ensure('a', 'A', None, None, is_guest=False)
    store._data['accounts']['a']['chips'] = 0
    fw = FunWorld(store)
    now = 1_800_000_000
    assert fw.adopt('a', 'dog', 'Dostum', now=now)['ok']
    store._data['accounts']['a']['pets']['dog']['xp'] = 110
    out = fw.pet_action('a', 'dog', 'play', now=now)
    assert out['ok'] and out['leveled_up'] is True
    assert out['level_bonus'] == 2000
    assert store.get('a')['chips'] == 2000
    again = fw.pet_action('a', 'dog', 'play', now=now + 40 * 60)
    assert again['ok']
    assert int(again.get('level_bonus') or 0) == 0
    assert store.get('a')['chips'] == 2000
