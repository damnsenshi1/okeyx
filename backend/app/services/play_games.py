"""Google Play Games hesap bağlama (madde 1).

İstemcinin söylediği oyuncu kimliğine güvenilmez: uygulama Google'dan tek
kullanımlık "sunucu yetki kodu" alır, sunucu bu kodu Google'da erişim
anahtarına çevirir ve oyuncu kimliğini Google Games API'den kendisi okur.
OAuth istemcisi tanımlı değilse özellik kapalıdır.
"""
from __future__ import annotations

import httpx

from app.core.config import settings

TOKEN_URL = 'https://oauth2.googleapis.com/token'
ME_URL = 'https://games.googleapis.com/games/v1/players/me'


class PlayGamesError(Exception):
    def __init__(self, code: str):
        super().__init__(code)
        self.code = code


def configured() -> bool:
    return bool(settings.pgs_oauth_client_id.strip() and settings.pgs_oauth_client_secret.strip())


def verify_code(code: str, transport: httpx.BaseTransport | None = None) -> dict:
    """Sunucu yetki kodunu doğrular; {'player_id','name'} döner."""
    if not configured():
        raise PlayGamesError('play_games_not_configured')
    if not code or len(code) > 2048:
        raise PlayGamesError('play_games_code_invalid')
    with httpx.Client(timeout=8.0, transport=transport) as c:
        r = c.post(TOKEN_URL, data={
            'code': code, 'client_id': settings.pgs_oauth_client_id.strip(),
            'client_secret': settings.pgs_oauth_client_secret.strip(),
            'grant_type': 'authorization_code', 'redirect_uri': '',
        })
        if r.status_code != 200:
            raise PlayGamesError('play_games_code_rejected')
        token = (r.json() or {}).get('access_token')
        if not token:
            raise PlayGamesError('play_games_code_rejected')
        me = c.get(ME_URL, headers={'Authorization': f'Bearer {token}'})
        if me.status_code != 200:
            raise PlayGamesError('play_games_player_unavailable')
        data = me.json() or {}
    pid = str(data.get('playerId') or '').strip()
    if not pid:
        raise PlayGamesError('play_games_player_unavailable')
    return {'player_id': pid, 'name': str(data.get('displayName') or '')[:40]}
