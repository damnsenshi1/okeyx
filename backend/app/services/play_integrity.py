"""Play Integrity (yumuşak mod).

Uygulama, sunucunun verdiği tek kullanımlık nonce ile Google'dan bütünlük
tokenı alır; sunucu tokenı Google'a çözdürür ve sonucu hesabın güvenlik
kaydına yazar. Bu sürümde KİMSE ENGELLENMEZ: sonuç yalnız personel ekranında
risk bayrağı olarak görünür. Engelleme ileride ayrı bir kararla açılır.

Yapılandırma (Render ortamı):
  GOOGLE_PLAY_SERVICE_ACCOUNT_JSON  — mevcut Google Play hizmet hesabı (yeniden kullanılır)
  Play Console → Uygulama bütünlüğü → Play Integrity API'yi bir Google Cloud
  projesine bağla; hizmet hesabına o projede erişim ver.
Uygulama tarafı: OKEYX_CLOUD_PROJECT (derleme sabiti) Cloud proje numarası.
"""
from __future__ import annotations

import base64
import json
import secrets
import threading
import time
from typing import Any

import httpx
from jose import jwt

TOKEN_URI = 'https://oauth2.googleapis.com/token'
SCOPE = 'https://www.googleapis.com/auth/playintegrity'
NONCE_TTL_S = 300

_LOCK = threading.Lock()
_NONCES: dict[str, tuple[str, float]] = {}


def issue_nonce(player_id: str, now: float | None = None) -> str:
    now = now or time.time()
    raw = f'okx:{player_id}:{int(now)}:{secrets.token_hex(12)}'.encode()
    nonce = base64.urlsafe_b64encode(raw).decode().rstrip('=')
    with _LOCK:
        for k in [k for k, (_, t) in _NONCES.items() if now - t > NONCE_TTL_S]:
            _NONCES.pop(k, None)
        _NONCES[nonce] = (player_id, now)
    return nonce


def take_nonce(nonce: str, player_id: str, now: float | None = None) -> bool:
    now = now or time.time()
    with _LOCK:
        row = _NONCES.pop(nonce or '', None)
    return bool(row and row[0] == player_id and now - row[1] <= NONCE_TTL_S)


class IntegrityClient:
    def __init__(self, service_account_json: str, package: str, transport: httpx.BaseTransport | None = None):
        self.sa = json.loads(service_account_json)
        self.sa['client_email']; self.sa['private_key']
        self.package = package
        self._http = httpx.Client(timeout=10.0, transport=transport)
        self._token: tuple[str, float] | None = None

    def _access_token(self) -> str:
        now = time.time()
        if self._token and self._token[1] > now + 60:
            return self._token[0]
        claims = {'iss': self.sa['client_email'], 'scope': SCOPE, 'aud': self.sa.get('token_uri', TOKEN_URI), 'iat': int(now), 'exp': int(now) + 3300}
        assertion = jwt.encode(claims, self.sa['private_key'], algorithm='RS256')
        r = self._http.post(self.sa.get('token_uri', TOKEN_URI), data={'grant_type': 'urn:ietf:params:oauth:grant-type:jwt-bearer', 'assertion': assertion})
        if r.status_code != 200:
            raise RuntimeError('integrity_auth_failed')
        tok = r.json()
        self._token = (tok['access_token'], now + int(tok.get('expires_in', 3300)))
        return self._token[0]

    def decode(self, token: str) -> dict[str, Any]:
        url = f'https://playintegrity.googleapis.com/v1/{self.package}:decodeIntegrityToken'
        r = self._http.post(url, json={'integrity_token': token}, headers={'Authorization': f'Bearer {self._access_token()}'})
        if r.status_code != 200:
            raise RuntimeError(f'integrity_decode_{r.status_code}')
        return r.json().get('tokenPayloadExternal') or {}


def summarize(payload: dict[str, Any], package: str, nonce: str) -> dict[str, Any]:
    """Google cevabını sade bir karara çevirir (engelleme yok, yalnız bayrak)."""
    req = payload.get('requestDetails') or {}
    app = payload.get('appIntegrity') or {}
    dev = payload.get('deviceIntegrity') or {}
    acc = payload.get('accountDetails') or {}
    device_verdicts = list(dev.get('deviceRecognitionVerdict') or [])
    flags = []
    if req.get('nonce') != nonce or req.get('requestPackageName') != package:
        flags.append('integrity_request_mismatch')
    if 'MEETS_DEVICE_INTEGRITY' not in device_verdicts and 'MEETS_STRONG_INTEGRITY' not in device_verdicts:
        flags.append('integrity_device_failed')
    app_verdict = app.get('appRecognitionVerdict', 'UNEVALUATED')
    # Uygulama GitHub'dan da dağıtıldığı için UNRECOGNIZED_VERSION tek başına
    # hile sayılmaz; yalnız paket adı / imza farklıysa bayrak düşer.
    if app.get('packageName') and app.get('packageName') != package:
        flags.append('integrity_app_tampered')
    return {
        'device': device_verdicts,
        'app': app_verdict,
        'licensing': acc.get('appLicensingVerdict', 'UNEVALUATED'),
        'flags': flags,
        'ok': not flags,
        'at': int(time.time()),
    }
