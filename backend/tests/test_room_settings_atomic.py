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


def test_settings_revision_is_shared_and_idempotent(table):
    state, meta, update = table
    rid = state.room_id
    guest = game.STORE.ensure('guest', name='Guest', is_guest=True)
    peer = asyncio.run(game.join_room(rid, game.JoinRoomIn(
        name='Guest', player_id='guest', account_token=guest['session_token'])))
    assert peer['state']['settings_revision'] == 0
    first = update(room_name='Güncel', turn_seconds=49, chat_enabled=False)['state']
    assert first['settings_revision'] == 1
    assert game._state(rid, peer['seat'])['settings_revision'] == 1
    duplicate = update(room_name=' Güncel ', turn_seconds=49, chat_enabled=False)['state']
    assert duplicate['state_version'] == first['state_version']
    assert duplicate['settings_revision'] == 1
    assert update(password='abc')['state']['settings_revision'] == 2
    assert update(password='abc')['state']['settings_revision'] == 2
    assert update(password='x')['ok'] is False
    assert meta['settings_revision'] == 2
    event = game._append_chat(rid, 0, 'gift', 'Çay', peer['seat'])
    assert event['to_player_id'] == 'guest'
    assert game._state(rid, peer['seat'])['reactions'][-1]['to_player_id'] == 'guest'
