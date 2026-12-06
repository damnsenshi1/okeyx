"""Kulüp SANDIK AL uç noktası (eskiden tanımsız fonksiyon yüzünden 500) ve son maç kaydı."""
from pathlib import Path

from fastapi.testclient import TestClient

from app.api import account as acc_api
from app.main import app
from app.services.account_store import AccountStore


def test_club_weekly_claim_endpoint_works(tmp_path: Path, monkeypatch):
    s = AccountStore(tmp_path / 'a.json', local_only=True)
    monkeypatch.setattr(acc_api, 'STORE', s)
    a = s.ensure('kc', 'Kulüpçü', None, None, is_guest=False)
    tok = s.rotate_session('kc')['session_token']
    out = s.club_create('kc', 'Testçiler') if hasattr(s, 'club_create') else None
    client = TestClient(app)
    r = client.post('/api/clubs/weekly/claim', json={'player_id': 'kc', 'club_id': '', 'task_id': 'games_25'}, headers={'X-Account-Token': tok})
    assert r.status_code == 200, r.text
    assert r.json()['ok'] is False and r.json()['code'] in ('club_event_not_complete', 'not_in_club')


def test_last_match_record(tmp_path: Path):
    s = AccountStore(tmp_path / 'b.json', local_only=True)
    s.ensure('lm', 'Son', None, None, is_guest=False)
    s.set_last_match('lm', {'id': 'x', 'room': 'Masa', 'delta': -100000, 'away': True, 'kind': 'left'})
    assert s.get('lm')['last_match']['delta'] == -100000
    s.set_last_match('yok', {'id': 'y'})  # hesabı olmayan sessizce geçilir
