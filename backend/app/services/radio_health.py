"""Radyo kanal sağlık denetimi.

Sunucu her kanalın yayın adresine kısa bir istek atar (ilk birkaç KB), yayın
gerçekten ses/playlist döndürüyor mu bakar. Sonuç 6 saat önbellekte durur;
uygulama yalnız çalışan kanalları gösterir. Bir denetim turu kanal başına en
fazla ~16 KB indirir (24 kanal ≈ 0,4 MB / 6 saat), trafiği önemsizdir.

Kanal listesi uygulamadaki yerleşik listeyle aynı kimlikleri kullanır; burada
yalnız adresler vardır. Yeni kanal eklenince iki yere de eklenmelidir.
"""
from __future__ import annotations

import asyncio
import time
from typing import Any

import httpx

STATIONS: dict[str, str] = {
    'kral_pop': 'https://dygedge.radyotvonline.net/kralpop/playlist.m3u8',
    'kral_fm': 'https://dygedge2.radyotvonline.net/kralfm/playlist.m3u8',
    'power_fm': 'https://listen.powerapp.com.tr/powerfm/mpeg/icecast.audio',
    'power_turk': 'https://listen.powerapp.com.tr/powerturk/abr/powerturk/128/playlist.m3u8',
    'metro_fm': 'https://17773.live.streamtheworld.com/METRO_FM128AAC.aac',
    'fenomen': 'https://live.radyofenomen.com/fenomen/abr/playlist.m3u8',
    'joy_turk': 'https://playerservices.streamtheworld.com/api/livestream-redirect/JOY_TURK.mp3',
    'super_fm': 'https://playerservices.streamtheworld.com/api/livestream-redirect/SUPER_FM.mp3',
    'slow_turk': 'https://radyo.dogannet.tv/slowturk',
    'radyo_d': 'https://radyo.dogannet.tv/radyod',
    'virgin_tr': 'https://playerservices.streamtheworld.com/api/livestream-redirect/VIRGIN_RADIO.mp3',
    'number1': 'https://n10101m.mediatriple.net/numberone',
    'trt_fm': 'https://radio-trtfm.live.trt.com.tr/master.m3u8',
    'trt_turku': 'https://radio-trtturku.live.trt.com.tr/master.m3u8',
    'trt_nagme': 'https://radio-trtnagme.live.trt.com.tr/master.m3u8',
    'trt_radyo1': 'https://radio-trtradyo1.live.trt.com.tr/master.m3u8',
    'trt_radyo3': 'https://radio-trtradyo3.live.trt.com.tr/master.m3u8',
    'swiss_classic': 'https://stream.srg-ssr.ch/m/rsc_de/mp3_128',
    'soma_drone': 'https://ice2.somafm.com/dronezone-128-mp3',
    'swiss_jazz': 'https://stream.srg-ssr.ch/m/rsj/mp3_128',
    'soma_groove': 'https://ice2.somafm.com/groovesalad-128-mp3',
    'soma_lush': 'https://ice2.somafm.com/lush-128-mp3',
    'soma_secret': 'https://ice2.somafm.com/secretagent-128-mp3',
    'jazz24': 'https://live.wostreaming.net/direct/ppm-jazz24mp3-ibc1',
    # 1.1.16 yedek kanallar: denetimden geçerse görünür.
    'best_fm': 'https://bestfm.turkhosted.com/;stream.mp3',
    'alem_fm': 'https://turkmedya.radyotvonline.net/alemfmaac',
    'radyo_7': 'https://moondigitaledge.radyotvonline.net/radyo7/playlist.m3u8',
    'trt_radyo_haber': 'https://radio-trtradyohaber.live.trt.com.tr/master.m3u8',
    'soma_bossa': 'https://ice2.somafm.com/bossa-128-mp3',
    'soma_folkfwd': 'https://ice2.somafm.com/folkfwd-128-mp3',
}

TTL_OK = 6 * 3600
TTL_FAIL = 30 * 60
READ_BYTES = 16 * 1024

_cache: dict[str, Any] = {'at': 0.0, 'result': {}}
_lock = asyncio.Lock()


def classify(status: int, content_type: str, head: bytes) -> tuple[bool, str]:
    """Yanıtın gerçek bir yayın olup olmadığına karar verir."""
    if status >= 400:
        return False, f'http_{status}'
    ct = (content_type or '').lower()
    text = head[:2048].decode('utf-8', 'ignore')
    if '#EXTM3U' in text:
        return ('#EXT' in text and ('.ts' in text or '.aac' in text or '.m3u8' in text or '#EXTINF' in text or '#EXT-X-STREAM-INF' in text)), 'playlist'
    if ct.startswith('audio/') or 'mpegurl' in ct or ct in ('application/octet-stream', 'application/ogg'):
        return len(head) >= 1024, 'audio' if len(head) >= 1024 else 'audio_empty'
    if text.lstrip().lower().startswith(('<!doctype', '<html')):
        return False, 'html'
    # İçerik türü bildirmeyen ama ses baytı akan sunucular (eski shoutcast).
    return len(head) >= 4096, 'bytes'


async def _probe(client: httpx.AsyncClient, sid: str, url: str) -> dict[str, Any]:
    t0 = time.monotonic()
    try:
        async with client.stream('GET', url) as r:
            head = b''
            async for chunk in r.aiter_bytes():
                head += chunk
                if len(head) >= READ_BYTES:
                    break
            ok, kind = classify(r.status_code, r.headers.get('content-type', ''), head)
    except Exception as e:  # zaman aşımı, DNS, TLS…
        ok, kind = False, type(e).__name__
    return {'ok': ok, 'kind': kind, 'ms': int((time.monotonic() - t0) * 1000)}


async def check_all(force: bool = False) -> dict[str, Any]:
    now = time.time()
    res = _cache['result']
    ttl = TTL_OK if res and all(v['ok'] for v in res.values()) else TTL_FAIL
    if res and not force and now - _cache['at'] < ttl:
        return {'checked_at': int(_cache['at']), 'stations': res}
    async with _lock:
        if _cache['result'] and not force and time.time() - _cache['at'] < ttl:
            return {'checked_at': int(_cache['at']), 'stations': _cache['result']}
        timeout = httpx.Timeout(8.0, connect=4.0, read=6.0)
        async with httpx.AsyncClient(timeout=timeout, follow_redirects=True, headers={'User-Agent': 'Mozilla/5.0 OkeyX-Radio-Check/1.1', 'Icy-MetaData': '0'}) as client:
            sem = asyncio.Semaphore(6)

            async def one(sid: str, url: str):
                async with sem:
                    return sid, await _probe(client, sid, url)

            pairs = await asyncio.gather(*(one(s, u) for s, u in STATIONS.items()))
        _cache['result'] = dict(pairs)
        _cache['at'] = time.time()
        return {'checked_at': int(_cache['at']), 'stations': _cache['result']}


def summary(full: dict[str, Any]) -> dict[str, Any]:
    st = full.get('stations') or {}
    return {
        'checked_at': full.get('checked_at', 0),
        'ok_ids': sorted(k for k, v in st.items() if v.get('ok')),
        'dead_ids': sorted(k for k, v in st.items() if not v.get('ok')),
        'detail': st,
    }
