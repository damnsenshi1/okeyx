"""§23 izleyici modu: gizli el asla gitmez, hamle yapamaz, koltuk almaz, izinler."""
import json

from fastapi.testclient import TestClient

from app.api import game as G
from app.main import app

client = TestClient(app)


def _acct(pid):
    a = G.STORE.ensure(pid, pid.upper(), None, None, is_guest=False)
    G.STORE.sync_local_wallet(pid, 1_000_000, 0)
    return pid, a['session_token']


def _live_room(quick=True):
    r = G.new_room(room_name='İzleme', waiting=False, entry_fee=0)
    rid = r.state.room_id
    m = G._ensure_meta(rid)
    m['quick_match'] = quick
    return rid, r, m


def _spec(rid, pid, tok, action='join', value=''):
    return client.post(f'/api/game/{rid}/spectate', json={'player_id': pid, 'account_token': tok, 'action': action, 'value': value})


def _hand_ids(room):
    return {t.id for p in room.state.players.values() for t in p.hand}


def test_spectator_never_receives_hidden_hands():
    rid, room, m = _live_room()
    pid, tok = _acct('spec-a')
    r = _spec(rid, pid, tok)
    assert r.status_code == 200, r.text
    st = r.json()['state']
    assert st['viewer_seat'] == -1
    assert all(p['hand'] == [] for p in st['players'])
    blob = json.dumps(st)
    leaked = [tid for tid in _hand_ids(room) if f'"{tid}"' in blob]
    assert leaked == []
    for k in ('available_actions', 'useful_tile_ids', 'penalty_tile_ids', 'pending_left_opening', 'assisted_series_groups', 'left_useful_tile_id'):
        assert k not in st
    assert all('pending_left_tile_id' not in p and 'rack_value' not in p for p in st['players'])


def test_spectator_does_not_take_a_seat_and_cannot_act():
    rid, room, m = _live_room()
    pid, tok = _acct('spec-b')
    seats_before = dict(m['player_ids'])
    _spec(rid, pid, tok)
    assert m['player_ids'] == seats_before
    assert len(m['spectators']) == 1
    # İzleyicinin koltuk anahtarı yok: oyun hamlesi reddedilir.
    r = client.post(f'/api/game/{rid}/action', json={'seat': 0, 'kind': 'draw', 'payload': {}, 'reconnect_token': tok})
    assert r.status_code in (401, 403)
    assert _spec(rid, pid, tok, 'leave').json()['ok'] and pid not in m['spectators']


def test_private_and_password_tables_closed_by_default_owner_can_open():
    rid, room, m = _live_room(quick=False)
    pid, tok = _acct('spec-c')
    r = _spec(rid, pid, tok)
    assert r.status_code == 403 and r.json()['detail'] == 'spectating_closed'
    # Özel masa masadakilerin arkadaşlarına açıktır.
    owner, _ = _acct('spec-c-owner')
    m['player_ids'][0] = owner
    G.STORE._data['accounts'][pid]['friends'].append(owner)
    assert _spec(rid, pid, tok).status_code == 200
    _spec(rid, pid, tok, 'leave')
    G.STORE._data['accounts'][pid]['friends'].remove(owner)
    m['allow_spectators'] = True
    assert _spec(rid, pid, tok).status_code == 200
    rid2, room2, m2 = _live_room(quick=True)
    m2['password_hash'] = 'x'
    assert _spec(rid2, pid, tok).status_code == 403


def test_spectator_chat_permissions():
    rid, room, m = _live_room()
    pid, tok = _acct('spec-d')
    _spec(rid, pid, tok)
    out = _spec(rid, pid, tok, 'chat', 'güzel el').json()
    assert out['ok'] and out['state']['spectator_chat_log'][-1]['value'] == 'güzel el'
    assert any(x.get('value') == 'güzel el' for x in m['chat'])      # varsayılan: oyuncularla ortak
    m['spectator_chat'] = 'spectators'
    from app.services.community import Community
    Community._rate.clear()
    assert _spec(rid, pid, tok, 'chat', 'aramızda').status_code == 200
    assert all(x.get('value') != 'aramızda' for x in m['chat'])
    m['spectator_chat'] = 'all'
    from app.services.community import Community
    Community._rate.clear()                                          # hız sınırını test için sıfırla
    assert _spec(rid, pid, tok, 'chat', 'herkese selam').status_code == 200
    assert m['chat'][-1]['value'] == 'herkese selam' and m['chat'][-1]['spectator']
    m['spectator_chat'] = 'off'
    assert _spec(rid, pid, tok, 'chat', 'kapalı').status_code == 403


def test_muted_spectator_cannot_chat():
    rid, room, m = _live_room()
    pid, tok = _acct('spec-e')
    G.STORE._data.setdefault('phase4', {}).setdefault('sanctions', []).append(
        {'id': 'x1', 'player_id': pid, 'type': 'mute', 'active': True, 'reason': 't', 'starts_at': 0, 'ends_at': None, 'actor': 'sys'})
    _spec(rid, pid, tok)
    assert _spec(rid, pid, tok, 'chat', 'selam').status_code == 403


def test_spectator_socket_streams_public_state():
    rid, room, m = _live_room()
    pid, tok = _acct('spec-f')
    _spec(rid, pid, tok)
    with client.websocket_connect(f'/api/game/{rid}/spectate/ws?player_id={pid}&token={tok}') as ws:
        msg = ws.receive_json()
        assert msg['type'] == 'spectator_state'
        blob = json.dumps(msg)
        assert not [t for t in _hand_ids(room) if f'"{t}"' in blob]
        ws.send_text('ping')
        assert ws.receive_text() == 'pong'


def test_table_chat_history_pages_and_keeps_archive():
    rid, room, m = _live_room()
    tok = m['seat_tokens'].get(0) or 'tok0'
    m['seat_tokens'][0] = tok
    for i in range(45):
        G._append_chat(rid, 0, 'text', f'msg {i}')
    assert len(m['chat']) == 30 and len(m['chat_archive']) == 45
    r = client.get(f'/api/game/{rid}/chat/history', params={'seat': 0, 'reconnect_token': tok, 'limit': 20}).json()
    assert len(r['messages']) == 20 and r['has_more'] and r['messages'][-1]['value'] == 'msg 44'
    r2 = client.get(f'/api/game/{rid}/chat/history', params={'seat': 0, 'reconnect_token': tok, 'limit': 50, 'before': r['messages'][0]['id']}).json()
    assert r2['messages'][0]['value'] == 'msg 0' and not r2['has_more']
