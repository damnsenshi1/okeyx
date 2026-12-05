"""Oda listesi masa sahibinin adını da döner (Oda Bul ekranı için)."""
from fastapi.testclient import TestClient

from app.api import game as G
from app.main import app

client = TestClient(app)


def test_room_list_includes_owner_name():
    pid = 'owner-a'
    a = G.STORE.ensure(pid, 'SAHIP', None, None, is_guest=False)
    G.STORE.sync_local_wallet(pid, 1_000_000, 0)
    r = client.post('/api/lobby/rooms', json={'player_id': pid, 'account_token': a['session_token'], 'owner_name': 'Sahip Ali', 'entry_fee': 5000})
    assert r.status_code == 200, r.text
    rid = r.json()['room_id']
    G.ROOM_META[rid]['connected'][0] = True
    rows = client.get('/api/lobby/rooms').json()['rooms']
    row = next(x for x in rows if x['room_id'] == rid)
    # Sunucu, istemcinin gönderdiği adı değil hesaptaki adı kullanır.
    assert row['owner_name'] == 'SAHIP'
    # Eski alanlar aynen duruyor (API sözleşmesi korunur).
    for k in ('name', 'variant', 'entry_fee', 'players', 'locked', 'required_balance'):
        assert k in row


def test_blocked_list_endpoint():
    a = G.STORE.ensure('blk-a', 'BLKA', None, None, is_guest=False)
    G.STORE.ensure('blk-b', 'Engelli Bey', None, None, is_guest=False)
    tok = a['session_token']
    r = client.post('/api/social/block', json={'player_id': 'blk-a', 'target_id': 'blk-b', 'enabled': True}, headers={'x-account-token': tok})
    assert r.status_code == 200, r.text
    out = client.get('/api/social/blk-a/blocked', headers={'x-account-token': tok}).json()
    assert [x['id'] for x in out['blocked']] == ['blk-b']
    assert out['blocked'][0]['name'] == 'Engelli Bey'
    # Başkası göremez
    assert client.get('/api/social/blk-a/blocked', headers={'x-account-token': 'yanlis'}).status_code in (401, 403)
    client.post('/api/social/block', json={'player_id': 'blk-a', 'target_id': 'blk-b', 'enabled': False}, headers={'x-account-token': tok})
    assert client.get('/api/social/blk-a/blocked', headers={'x-account-token': tok}).json()['blocked'] == []
