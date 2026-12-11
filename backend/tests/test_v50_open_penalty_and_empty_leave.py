"""Geçersiz açma +101 biriktirmez. Boş masada ayrılan oyuncu geri çekilmez."""
import asyncio

from app.api import game
from app.domain.models import Color, Tile
from app.services.game_runtime import Room
from tests.test_multiplayer_matchmaking import _isolated_store, _join, _reset_runtime
from tests.test_v49_rule_and_social import _finish_hand


def test_rejected_open_does_not_stack_101():
    room = Room(seed=50, random_starter=False)
    ids, _last = _finish_hand(room)
    extra = Tile('extra', Color.YELLOW, 1)
    room.state.player(0).hand.append(extra)
    before = room.state.player(0).penalty
    first = room.action(0, 'open_series', {'groups': ids})
    second = room.action(0, 'open_series', {'groups': ids})
    assert first.ok is False and first.code == 'below_opening_threshold'
    assert second.ok is False
    assert room.state.player(0).penalty == before
    assert room.state.player(0).opened is False
    assert not any(row.get('reason') == 'rule_penalty' for row in (getattr(room.state.player(0), 'penalty_log', None) or []))


def test_last_human_leaves_without_fee_and_is_not_rejoined(tmp_path, monkeypatch):
    _reset_runtime()
    store = _isolated_store(tmp_path)
    monkeypatch.setattr(game, 'STORE', store)
    monkeypatch.setattr(game, '_persist_runtime', lambda force=False: None)
    created = asyncio.run(game.quick_room(_join(store, 'solo')))
    rid = created['room_id']
    room = game.ROOMS[rid]
    room.intro_until_ms = 0
    room.state.phase = 'draw'
    room.state.started = True
    meta = game.ROOM_META[rid]
    seat = created['seat']
    chips = store.get('solo')['chips']
    left = asyncio.run(game.leave_room(rid, game.LeaveIn(seat=seat, reconnect_token=meta['seat_tokens'][seat])))
    assert left['ok'] is True and left['code'] == 'left_empty'
    assert store.get('solo')['chips'] == chips
    assert 'solo' not in meta['player_ids'].values()
    token = store.get('solo')['session_token']
    back = game.reconnect_game(game.ReconnectIn(player_id='solo', account_token=token))
    assert back['ok'] is False
    assert back['code'] == 'active_game_not_found'
