"""Rejected settings must leave the room and spectator access unchanged."""
import asyncio

import pytest
from fastapi import HTTPException

from app.api import game
from app.services.account_store import AccountStore
from app.services import game_runtime


@pytest.fixture
def table(tmp_path, monkeypatch):
    store = AccountStore(tmp_path / 'accounts.json', local_only=True)
    monkeypatch.setattr(game, 'STORE', store)
    monkeypatch.setattr(game, '_persist_runtime', lambda force=False: None)
    monkeypatch.setattr('app.services.game_runtime.ROOMS', {})
    monkeypatch.setattr(game, 'ROOMS', game_runtime.ROOMS)
    for collection in ('ROOM_META', 'SOCKETS', 'SPECTATOR_SOCKETS'):
        monkeypatch.setattr(game, collection, {})
    user = store.ensure('host', name='Host', is_guest=True)
    created = game.create_room(game.CreateRoomIn(
        player_id='host', account_token=user['session_token'], entry_fee=5000))
    rid = created['room_id']

    def update(**fields):
        request = game.ManageRoomIn(action='settings', seat=created['seat'],
                                    reconnect_token=created['reconnect_token'], **fields)
        return asyncio.run(game.manage_room(rid, request))

    return game.ROOMS[rid].state, game.ROOM_META[rid], update


@pytest.mark.parametrize('fields,code', [
    ({'entry_fee': 123}, 'bad_entry_fee'),
    ({'entry_fee': 5000000, 'turbo': True}, 'room_player_insufficient_balance'),
    ({'password': ' x ', 'allow_spectators': False, 'chat_enabled': False}, 'bad_room_password'),
    ({'variant': 'duz'}, 'variant_change_needs_new_room'),
])
def test_rejection_is_atomic(table, fields, code):
    state, meta, update = table

    def snapshot():
        return (state.room_name, state.turn_seconds, state.turbo, state.entry_fee,
                state.pot, meta.get('chat_enabled'), meta.get('allow_spectators'),
                meta.get('password_hash'), meta['state_version'])

    before = snapshot()
    try:
        result = update(room_name='Changed', turn_seconds=60, **fields)
    except HTTPException as exc:
        assert exc.status_code == 409 and exc.detail == code
    else:
        assert result['ok'] is False and result['code'] == code
    assert snapshot() == before


def test_valid_update_still_applies(table):
    state, meta, update = table
    result = update(room_name='  Yeni   masa ', entry_fee=1000, password='abc')
    assert result['ok'] and result['code'] == 'settings_updated'
    assert (state.room_name, state.entry_fee, state.pot) == ('Yeni masa', 1000, 4000)
    assert meta['password_hash']
