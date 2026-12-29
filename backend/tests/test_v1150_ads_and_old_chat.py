import logging
from fastapi.testclient import TestClient
from app.main import app
from app.services.account_store import STORE
from app.services.community import Community

client = TestClient(app)


def test_ad_problem_is_logged_on_one_line_and_needs_token(caplog):
    a = STORE.ensure('ad-prob', 'AdProb', None, None, is_guest=False)
    body = {'player_id': 'ad-prob', 'code': 'ad_load_failed', 'detail': 'code: 3,\nmessage: No fill.'}
    assert client.post('/api/phase4/ads/problem', json=body).status_code in (401, 403)
    with caplog.at_level(logging.WARNING, logger='okeyx'):
        assert client.post('/api/phase4/ads/problem', json=body, headers={'x-account-token': a['session_token']}).json() == {'ok': True}
    assert 'ad_problem code=ad_load_failed detail=code: 3, message: No fill.' in caplog.text


def test_old_club_messages_without_at_are_shown():
    svc = Community.__new__(Community)
    svc.store = STORE
    old = {'id': 'm1', 'player_id': 'x', 'name': 'X', 'text': 'selam', 'created_at': 77}
    assert svc._view_msg(old, 'y', False)['at'] == 77
    gone = svc._view_msg({**old, 'deleted': True}, 'y', False)
    assert gone['at'] == 77 and gone['text'] == ''
