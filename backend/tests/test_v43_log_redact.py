import asyncio
import logging

from fastapi.testclient import TestClient

from app.core.log_redact import redact, RedactFilter


def test_redacts_tokens_in_query_strings():
    line = 'GET /api/game/AB12/?seat=2&reconnect_token=abcDEF123&before= HTTP/1.1'
    out = redact(line)
    assert 'abcDEF123' not in out and 'reconnect_token=***' in out and 'seat=2' in out
    assert redact('/api/live/ws?player_id=p1&token=SECRETX') == '/api/live/ws?player_id=p1&token=***'
    assert redact('https://x.metered.live/api/v1/turn/credentials?apiKey=K1') .endswith('apiKey=***')


def test_filter_masks_uvicorn_access_record_args():
    rec = logging.LogRecord('uvicorn.access', logging.INFO, __file__, 1, '%s - "%s %s HTTP/%s" %d',
                            ('1.2.3.4:5', 'GET', '/api/game/R/?seat=0&reconnect_token=zzz', '1.1', 200), None)
    RedactFilter().filter(rec)
    assert 'zzz' not in rec.getMessage()


def test_game_state_accepts_token_from_header(tmp_path, monkeypatch):
    from app.main import app
    from app.api import game
    from tests.test_v1127_ready_free_social import _reset, _store
    _reset(); store = _store(tmp_path); monkeypatch.setattr(game, 'STORE', store); monkeypatch.setattr(game, '_persist_runtime', lambda force=False: None)
    a = store.get('p1')
    c = game.create_room(game.CreateRoomIn(player_id='p1', account_token=a['session_token'], owner_name='Bir'))
    client = TestClient(app)
    ok = client.get(f"/api/game/{c['room_id']}", params={'seat': c['seat']}, headers={'x-seat-token': c['reconnect_token']})
    assert ok.status_code == 200, ok.text
    bad = client.get(f"/api/game/{c['room_id']}", params={'seat': c['seat']}, headers={'x-seat-token': 'wrong'})
    assert bad.status_code == 401
    # Eski istemci (adreste) hâlâ çalışır
    old = client.get(f"/api/game/{c['room_id']}", params={'seat': c['seat'], 'reconnect_token': c['reconnect_token']})
    assert old.status_code == 200
