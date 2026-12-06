"""Sesli sohbet için Cloudflare TURN: kısa ömürlü ICE bilgisi.

Gizli anahtar (CF_TURN_API_TOKEN) yalnız sunucuda durur; istemciye 24 saatlik
geçici kullanıcı adı/parola verilir. Anahtar yoksa boş liste döner ve uygulama
yalnız doğrudan (STUN) bağlantıyı dener — bugünkü davranış.
"""
from __future__ import annotations

import os
import threading
import time

import httpx

_CACHE: dict = {'at': 0.0, 'servers': []}
_LOCK = threading.Lock()
TTL_S = 24 * 3600
REFRESH_S = 6 * 3600  # aynı geçici bilgi 6 saat paylaşılır, sonra yenilenir


def _provider() -> str:
    if os.getenv('METERED_API_KEY', '').strip() and os.getenv('METERED_DOMAIN', '').strip():
        return 'metered'
    if os.getenv('CF_TURN_KEY_ID', '').strip() and os.getenv('CF_TURN_API_TOKEN', '').strip():
        return 'cloudflare'
    return ''


def configured() -> bool:
    return bool(_provider())


def status() -> dict:
    return {'configured': configured(), 'provider': _provider(), 'cached': bool(_CACHE['servers']), 'age_s': int(time.time() - _CACHE['at']) if _CACHE['at'] else None}


def ice_servers(transport: httpx.BaseTransport | None = None) -> list[dict]:
    if not configured():
        return []
    now = time.time()
    with _LOCK:
        if _CACHE['servers'] and now - _CACHE['at'] < REFRESH_S:
            return list(_CACHE['servers'])
    provider = _provider()
    try:
        with httpx.Client(timeout=6.0, transport=transport) as client:
            if provider == 'metered':
                # Metered Open Relay (ücretsiz 20 GB/ay): METERED_DOMAIN örn. "okeyx.metered.live"
                domain = os.getenv('METERED_DOMAIN', '').strip().removeprefix('https://').rstrip('/')
                r = client.get(f'https://{domain}/api/v1/turn/credentials', params={'apiKey': os.getenv('METERED_API_KEY', '').strip()})
            else:
                key_id = os.getenv('CF_TURN_KEY_ID', '').strip()
                token = os.getenv('CF_TURN_API_TOKEN', '').strip()
                url = f'https://rtc.live.cloudflare.com/v1/turn/keys/{key_id}/credentials/generate-ice-servers'
                r = client.post(url, headers={'Authorization': f'Bearer {token}', 'Content-Type': 'application/json'}, json={'ttl': TTL_S})
        if r.status_code not in (200, 201):
            return list(_CACHE['servers'])
        data = r.json()
        servers = data if isinstance(data, list) else data.get('iceServers')
        if isinstance(servers, dict):
            servers = [servers]
        clean = []
        for s in servers or []:
            if not isinstance(s, dict) or not s.get('urls'):
                continue
            row = {'urls': s['urls']}
            if s.get('username'):
                row['username'] = s['username']
            if s.get('credential'):
                row['credential'] = s['credential']
            clean.append(row)
        if clean:
            with _LOCK:
                _CACHE['servers'] = clean
                _CACHE['at'] = now
        return clean
    except Exception:
        return list(_CACHE['servers'])
