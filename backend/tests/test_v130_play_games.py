"""Madde 1: Play Games hesap bağlama. Kimlik Google'dan sunucuda okunur; bir
Play Games oyuncusu yalnız bir OkeyX hesabına bağlanır; yapılandırma yoksa kapalı."""
import httpx
import pytest

from app.core.config import settings
from app.services import play_games as PG
from app.services.account_store import AccountStore


def _transport(token_ok=True, player='g123'):
    def handler(req: httpx.Request):
        if req.url.host == 'oauth2.googleapis.com':
            return httpx.Response(200 if token_ok else 400, json={'access_token': 'AT'} if token_ok else {'error': 'invalid_grant'})
        assert req.headers['Authorization'] == 'Bearer AT'
        return httpx.Response(200, json={'playerId': player, 'displayName': 'Oyuncu'})
    return httpx.MockTransport(handler)


def test_not_configured(monkeypatch):
    monkeypatch.setattr(settings, 'pgs_oauth_client_id', '')
    with pytest.raises(PG.PlayGamesError) as e:
        PG.verify_code('kod')
    assert e.value.code == 'play_games_not_configured'


def test_verify_and_link_once(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, 'pgs_oauth_client_id', 'cid')
    monkeypatch.setattr(settings, 'pgs_oauth_client_secret', 'sec')
    assert PG.verify_code('kod', transport=_transport()) == {'player_id': 'g123', 'name': 'Oyuncu'}
    with pytest.raises(PG.PlayGamesError) as e:
        PG.verify_code('kod', transport=_transport(token_ok=False))
    assert e.value.code == 'play_games_code_rejected'
    s = AccountStore(tmp_path / 's.json')
    s.ensure('a', 'A', None, None, is_guest=False)
    s.ensure('b', 'B', None, None, is_guest=False)
    assert s.link_play_games('a', 'g123', 'Oyuncu')['ok']
    assert s.link_play_games('b', 'g123')['code'] == 'play_games_linked_elsewhere'
    s.purge_account('a')
    assert s.link_play_games('b', 'g123')['ok']
