"""Kopan oyuncu geri geldiğinde: süren maça döner; bitmişse bir kez 'game_finished'."""
from fastapi.testclient import TestClient

from app.api import game as G
from app.main import app

client = TestClient(app)


def _acct(pid):
    a = G.STORE.ensure(pid, 'Rc', None, None, is_guest=False)
    G.STORE.sync_local_wallet(pid, 1_000_000, 0)
    return pid, a['session_token']


def _rc(pid, tok):
    r = client.post('/api/game/reconnect', json={'player_id': pid, 'account_token': tok})
    assert r.status_code == 200, r.text
    return r.json()


def test_reconnect_returns_live_table_then_reports_finish_once():
    pid, tok = _acct('rc-finish-1')
    r = client.post('/api/lobby/practice', json={'player_id': pid, 'account_token': tok})
    rid = r.json()['room_id']
    live = _rc(pid, tok)
    assert live['ok'] is True and live['room_id'] == rid and live['reconnect_token']
    G.ROOMS[rid].state.match_finished = True
    first = _rc(pid, tok)
    assert first['ok'] is False and first['code'] == 'game_finished' and first['room_id'] == rid
    second = _rc(pid, tok)
    assert second['code'] == 'active_game_not_found'


def test_reconnect_without_any_table():
    pid, tok = _acct('rc-none-1')
    assert _rc(pid, tok)['code'] == 'active_game_not_found'
