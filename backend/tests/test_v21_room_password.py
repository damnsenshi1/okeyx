import asyncio
import pytest
from fastapi import HTTPException
from app.api import game
from tests.test_v1127_ready_free_social import _reset, _store, _join


def test_host_can_set_change_and_remove_room_password(tmp_path, monkeypatch):
    _reset(); store = _store(tmp_path); monkeypatch.setattr(game, 'STORE', store)
    monkeypatch.setattr(game, '_persist_runtime', lambda force=False: None)
    a = store.get('p1')
    c = game.create_room(game.CreateRoomIn(player_id='p1', account_token=a['session_token'], owner_name='Bir'))
    rid = c['room_id']

    def manage(**kw):
        return asyncio.run(game.manage_room(rid, game.ManageRoomIn(seat=c['seat'], reconnect_token=c['reconnect_token'], action='settings', **kw)))

    assert manage(password='ab')['ok'] is False
    assert manage(password='kahve')['ok'] is True
    assert game._state(rid, c['seat'])['locked'] is True
    with pytest.raises(HTTPException):
        asyncio.run(game.join_room(rid, _join(store, 'p2')))
    body = _join(store, 'p2'); body.password = 'kahve'
    asyncio.run(game.join_room(rid, body))
    assert manage(password='')['ok'] is True
    assert game._state(rid, c['seat'])['locked'] is False
