"""Sesli sohbet sinyali canlı hattan yalnız masadakilere gider."""
import json

from fastapi.testclient import TestClient

from app.api import game as G
from app.main import app
from app.services import live_hub

client = TestClient(app)


def _acct(pid):
    a = G.STORE.ensure(pid, pid.upper(), None, None, is_guest=False)
    return pid, a['session_token']


def test_voice_signal_only_between_seated_players():
    a, ta = _acct('vs-a')
    b, _ = _acct('vs-b')
    c, tc = _acct('vs-c')
    r = G.new_room(room_name='Ses', waiting=False, entry_fee=0)
    m = G._ensure_meta(r.state.room_id)
    m['player_ids'][0] = a
    m['player_ids'][1] = b
    sid, q = live_hub.subscribe(b)
    try:
        out = client.post('/api/live/voice', headers={'X-Account-Token': ta}, json={'player_id': a, 'room_id': r.state.room_id, 'to': b, 'data': {'type': 'offer', 'sdp': 'x'}})
        assert out.status_code == 200, out.text
        assert out.json()['delivered'] == 1
        assert '"voice_signal"' in q.get_nowait()
        bad = client.post('/api/live/voice', headers={'X-Account-Token': tc}, json={'player_id': c, 'room_id': r.state.room_id, 'to': b, 'data': {}})
        assert bad.status_code == 403
    finally:
        live_hub.unsubscribe(b, sid)


def test_voice_candidate_batch_is_forwarded_as_legacy_individual_signals():
    a, ta = _acct('vs-batch-a')
    b, _ = _acct('vs-batch-b')
    room = G.new_room(room_name='Ses', waiting=False, entry_fee=0)
    meta = G._ensure_meta(room.state.room_id)
    meta['player_ids'][0] = a
    meta['player_ids'][1] = b
    sid, queue = live_hub.subscribe(b)
    candidates = [
        {'type': 'candidate', 'candidate': f'candidate:{i}', 'sdpMid': '0', 'sdpMLineIndex': 0}
        for i in range(3)
    ]
    try:
        response = client.post(
            '/api/live/voice/batch',
            headers={'X-Account-Token': ta},
            json={'player_id': a, 'room_id': room.state.room_id, 'to': b, 'data': candidates},
        )
        assert response.status_code == 200, response.text
        assert response.json() == {'ok': True, 'delivered': 3, 'signals': 3}
        events = [json.loads(queue.get_nowait()) for _ in candidates]
        assert [event['data'] for event in events] == candidates
        assert all(event['type'] == 'voice_signal' and event['from'] == a for event in events)
    finally:
        live_hub.unsubscribe(b, sid)


def test_voice_candidate_batch_rejects_non_candidates_and_unseated_callers():
    a, ta = _acct('vs-batch-invalid')
    b, tb = _acct('vs-batch-unseated')
    room = G.new_room(room_name='Ses', waiting=False, entry_fee=0)
    G._ensure_meta(room.state.room_id)['player_ids'][0] = a
    invalid = client.post(
        '/api/live/voice/batch', headers={'X-Account-Token': ta},
        json={'player_id': a, 'room_id': room.state.room_id, 'data': [{'type': 'offer', 'sdp': 'x'}]},
    )
    assert invalid.status_code == 400
    unseated = client.post(
        '/api/live/voice/batch', headers={'X-Account-Token': tb},
        json={'player_id': b, 'room_id': room.state.room_id, 'data': [{'type': 'candidate', 'candidate': 'x'}]},
    )
    assert unseated.status_code == 403
