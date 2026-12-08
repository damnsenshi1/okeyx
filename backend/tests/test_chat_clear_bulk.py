import time

import pytest
from fastapi.testclient import TestClient

from app.api import account as account_api
from app.main import app
from app.services.account_store import AccountStore
from app.services.community import Community, CommunityError

client = TestClient(app)


def _service(tmp_path):
    store = AccountStore(tmp_path / 'accounts.json')
    for pid in ('a', 'b', 'c'):
        store.ensure(pid, pid, None, None, is_guest=False)
    return store, Community(store)


def test_chat_clear_is_per_player_and_only_hides_messages_before_marker(tmp_path):
    store, chat = _service(tmp_path)
    rows = chat._root()['global_chat']
    first = {'id': 'first', 'player_id': 'a', 'name': 'a', 'text': 'first', 'at': int(time.time()), 'deleted': False}
    second = {'id': 'second', 'player_id': 'b', 'name': 'b', 'text': 'second', 'at': int(time.time()), 'deleted': False}
    rows.extend([first, second])
    store._save()

    assert chat.clear_chat('a', 'global') == {'ok': True, 'cleared_through': 'second'}
    assert chat.global_history('a')['messages'] == []
    assert [m['id'] for m in chat.global_history('b')['messages']] == ['first', 'second']

    rows.append({'id': 'later', 'player_id': 'b', 'name': 'b', 'text': 'later', 'at': int(time.time()), 'deleted': False})
    assert [m['id'] for m in chat.global_history('a')['messages']] == ['later']


def test_bulk_chat_delete_validates_all_messages_before_mutating(tmp_path):
    store, chat = _service(tmp_path)
    rows = chat._root()['global_chat']
    rows.extend([
        {'id': 'mine-1', 'player_id': 'a', 'name': 'a', 'text': 'one', 'at': 1, 'deleted': False},
        {'id': 'mine-2', 'player_id': 'a', 'name': 'a', 'text': 'two', 'at': 2, 'deleted': False},
        {'id': 'theirs', 'player_id': 'b', 'name': 'b', 'text': 'three', 'at': 3, 'deleted': False},
    ])

    with pytest.raises(CommunityError, match='not_your_message'):
        chat.delete_messages('a', 'global', ['mine-1', 'theirs'])
    assert not rows[0]['deleted']

    assert chat.delete_messages('a', 'global', ['mine-1', 'mine-2']) == {'ok': True, 'deleted': 2}
    assert rows[0]['deleted'] and rows[1]['deleted'] and not rows[2]['deleted']


def test_dm_clear_is_private_and_bulk_delete_is_atomic(tmp_path):
    store, chat = _service(tmp_path)
    cid = chat._conv_id('a', 'b')
    conv = {
        'id': cid,
        'members': ['a', 'b'],
        'messages': [
            {'id': 'dm-1', 'from': 'a', 'name': 'a', 'text': 'one', 'at': 1, 'deleted': False},
            {'id': 'dm-2', 'from': 'b', 'name': 'b', 'text': 'two', 'at': 2, 'deleted': False},
        ],
        'read': {},
    }
    chat._root()['dms'][cid] = conv
    store._save()

    assert chat.dm_clear('a', 'b')['cleared_through'] == 'dm-2'
    assert chat.dm_history('a', 'b')['messages'] == []
    assert [m['id'] for m in chat.dm_history('b', 'a')['messages']] == ['dm-1', 'dm-2']

    conv['messages'].append({'id': 'dm-3', 'from': 'a', 'name': 'a', 'text': 'new', 'at': 3, 'deleted': False})
    assert [m['id'] for m in chat.dm_history('a', 'b')['messages']] == ['dm-3']
    with pytest.raises(CommunityError, match='not_your_message'):
        chat.dm_delete_many('a', 'b', ['dm-3', 'dm-2'])
    assert not conv['messages'][-1]['deleted']
    assert chat.dm_delete_many('a', 'b', ['dm-3']) == {'ok': True, 'deleted': 1}


def test_chat_clear_and_bulk_delete_routes_require_account_auth(tmp_path, monkeypatch):
    store, chat = _service(tmp_path)
    monkeypatch.setattr(account_api, 'STORE', store)
    rows = chat._root()['global_chat']
    rows.append({'id': 'mine', 'player_id': 'a', 'name': 'a', 'text': 'one', 'at': int(time.time()), 'deleted': False})
    store._save()
    headers = {'x-account-token': store.get('a')['session_token']}

    response = client.post('/api/chat/delete-many', headers=headers, json={'player_id': 'a', 'channel': 'global', 'message_ids': ['mine']})
    assert response.status_code == 200 and response.json() == {'ok': True, 'deleted': 1}
    response = client.post('/api/chat/clear', headers=headers, json={'player_id': 'a', 'channel': 'global'})
    assert response.status_code == 200 and response.json()['ok'] is True
    response = client.post('/api/chat/clear', json={'player_id': 'a', 'channel': 'global'})
    assert response.status_code == 401


def test_dm_clear_and_bulk_delete_routes(tmp_path, monkeypatch):
    store, chat = _service(tmp_path)
    monkeypatch.setattr(account_api, 'STORE', store)
    cid = chat._conv_id('a', 'b')
    chat._root()['dms'][cid] = {
        'id': cid,
        'members': ['a', 'b'],
        'messages': [{'id': 'dm-own', 'from': 'a', 'name': 'a', 'text': 'one', 'at': 1, 'deleted': False}],
        'read': {},
    }
    store._save()
    headers = {'x-account-token': store.get('a')['session_token']}

    response = client.post('/api/dm/delete-many', headers=headers, json={'player_id': 'a', 'other_id': 'b', 'message_ids': ['dm-own']})
    assert response.status_code == 200 and response.json() == {'ok': True, 'deleted': 1}
    response = client.post('/api/dm/clear', headers=headers, json={'player_id': 'a', 'other_id': 'b'})
    assert response.status_code == 200 and response.json()['ok'] is True
