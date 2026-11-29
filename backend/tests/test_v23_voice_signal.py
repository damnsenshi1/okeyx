"""Sesli sohbet sinyali canlı hattan yalnız masadakilere gider."""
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
