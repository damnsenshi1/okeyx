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
