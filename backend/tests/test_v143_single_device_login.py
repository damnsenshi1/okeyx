"""Tek cihaz kuralı: hesaba yeni telefondan girilince eski telefon düşer ve
kendi kendine geri giremez; masadaki yer yeni telefona geçer."""
import uuid

import pytest
from fastapi.testclient import TestClient

from app.api import account as A
from app.main import app
from app.services import live_hub
from app.services.account_store import STORE


@pytest.fixture()
def ctx():
    pid = f'tek-{uuid.uuid4().hex[:8]}'
    who = {'sid': 'telefon-1'}
    app.dependency_overrides[A._google_user] = lambda: {'id': pid, 'email': 'a@b.c', 'claims': {'session_id': who['sid']}}

    def login(c, sid):
        who['sid'] = sid
        return c.post('/api/account/bootstrap-supabase', json={'name': 'Tek', 'device_id': f'd-{sid}', 'is_guest': False})
    with TestClient(app) as c:
        yield c, pid, login
    app.dependency_overrides.pop(A._google_user, None)


def _me(c, pid, tok):
    return c.get(f'/api/account/{pid}', headers={'x-account-token': tok}).status_code


def test_second_phone_logs_first_one_out_for_good(ctx):
    c, pid, login = ctx
    t1 = login(c, 'telefon-1').json()['session_token']
    assert _me(c, pid, t1) == 200
    r2 = login(c, 'telefon-2')
    assert r2.status_code == 200
    assert 'retired_logins' not in r2.json() and 'login_id' not in r2.json()
    t2 = r2.json()['session_token']
    assert _me(c, pid, t1) == 401
    back = login(c, 'telefon-1')  # eski telefon uygulamayı kapatıp açtı
    assert back.status_code == 401 and back.json()['detail'] == 'account_session_replaced'
    assert _me(c, pid, t2) == 200  # yenisi etkilenmedi
    assert login(c, 'telefon-1b').status_code == 200  # gerçekten yeniden giriş yaparsa girer
    assert login(c, 'telefon-2').status_code == 401


def test_same_phone_restart_is_not_a_new_login(ctx):
    c, pid, login = ctx
    for _ in range(3):
        assert login(c, 'telefon-1').status_code == 200


def test_first_phone_is_told_instantly_and_loses_the_table_seat(ctx):
    c, pid, login = ctx
    t1 = login(c, 'telefon-1').json()['session_token']
    STORE.sync_local_wallet(pid, 1_000_000, 0)
    q = c.post('/api/lobby/quick', json={'player_id': pid, 'account_token': t1, 'entry_fee': 5000, 'turbo': False}).json()
    with c.websocket_connect(f'/api/live/ws?player_id={pid}', headers={'x-account-token': t1}) as ws:
        assert ws.receive_json()['type'] == 'hello'
        t2 = login(c, 'telefon-2').json()['session_token']
        assert ws.receive_json()['type'] == 'session_replaced'
    old = {'seat': q['seat'], 'reconnect_token': q['reconnect_token']}
    assert c.post(f"/api/game/{q['room_id']}/leave", json=old).status_code == 401
    again = c.post('/api/game/reconnect', json={'player_id': pid, 'account_token': t2}).json()
    assert again['ok'] and again['room_id'] == q['room_id'] and again['seat'] == q['seat']
