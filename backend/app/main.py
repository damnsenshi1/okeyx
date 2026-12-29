from fastapi import FastAPI, APIRouter, HTTPException, Query
import re
import time
from html import unescape
import httpx
from fastapi.middleware.cors import CORSMiddleware
from starlette.middleware.gzip import GZipMiddleware
from app.core.config import settings
from app.api.health import router as health_router
from app.api.game import router as game_router, start_watchdog
from app.core.auth import _jwks
from app.api.account import router as account_router
from app.api.phase4 import router as phase4_router
from app.api.legal import router as legal_router
from app.core.ratelimit import rate_limit_middleware
from app.core import log_redact
log_redact.install()
from app.core.observability import observability_middleware, WebSocketObservabilityMiddleware

app=FastAPI(title=settings.app_name,version='16.0.0')
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.origins,
    allow_origin_regex=r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$",
    allow_credentials=True,
    allow_methods=['*'],
    allow_headers=['*'],
)
# Sunucu trafiği: JSON yanıtları gzip ile (uygulamanın HttpClient'ı gzip ister ve
# kendisi açar). 800 bayttan küçükler sıkıştırılmaz. Gözlem ara katmanı dışta
# kaldığı için ölçülen bayt sayısı gerçekten giden (sıkıştırılmış) boyuttur.
app.add_middleware(GZipMiddleware, minimum_size=800, compresslevel=6)
app.add_middleware(WebSocketObservabilityMiddleware)
app.middleware('http')(rate_limit_middleware)


_LEDGER_ID=re.compile(r'/(?:[0-9a-fA-F-]{16,}|OX-\d+|[A-Za-z0-9_-]{20,})(?=/|$)')


async def ledger_reason_middleware(request, call_next):
    """Bakiye hareket kaydına işlemin kaynağını yazar (ör. "POST /phase4/store/buy").
    Kimlik gibi uzun parçalar ":id" olur; kayıt kişisel veri içermez."""
    from app.services.account_store import LEDGER_REASON
    tok=LEDGER_REASON.set(f"{request.method} {_LEDGER_ID.sub('/:id',request.url.path)}"[:80])
    try:
        return await call_next(request)
    finally:
        LEDGER_REASON.reset(tok)


app.middleware('http')(ledger_reason_middleware)
app.middleware('http')(observability_middleware)
app.include_router(health_router)
app.include_router(legal_router)

_radio_cache: dict[str, tuple[float, dict]] = {}
_RADIO_CACHE_TTL_SECONDS = 30
_RADIO_FAILURE_CACHE_TTL_SECONDS = 8

@app.get('/api/radio/health')
async def radio_health_view():
    """Çalışan/çalışmayan radyo kanalları (uygulama ölüleri gizler)."""
    from app.services import radio_health
    return radio_health.summary(await radio_health.check_all())


@app.get('/api/radio/now-playing')
async def radio_now_playing(station: str = Query('kral_pop')):
    station = station.strip().lower()
    pages = {
        'kral_pop': 'https://www.kralmuzik.com.tr/radyo/kral-pop',
        'kral_fm': 'https://www.kralmuzik.com.tr/radyo/kral-fm/',
        'power_fm': 'https://www.powerapp.com.tr/radios/powerfm/',
        'power_turk': 'https://www.powerapp.com.tr/radios/powerturk/',
        'metro_fm': 'https://metrofm.com.tr/frekanslar',
        'fenomen': 'https://www.radyofenomen.com/',
    }
    url = pages.get(station)
    if not url:
        raise HTTPException(404, 'radio_station_not_found')
    cached = _radio_cache.get(station)
    now = time.monotonic()
    cache_ttl = _RADIO_CACHE_TTL_SECONDS if cached and cached[1].get('ok') else _RADIO_FAILURE_CACHE_TTL_SECONDS
    if cached and now - cached[0] < cache_ttl:
        return cached[1]
    try:
        async with httpx.AsyncClient(
            timeout=httpx.Timeout(4.0, connect=2.0),
            follow_redirects=True,
            headers={'User-Agent': 'Mozilla/5.0 OkeyX/12.1.0', 'Accept': 'text/html,application/xhtml+xml'},
        ) as client:
            response = await client.get(url)
            response.raise_for_status()
            page = response.text
        # The station pages expose current artist/title as adjacent H2/H3.
        matches = re.findall(r'<h2[^>]*>(.*?)</h2>\s*<h3[^>]*>(.*?)</h3>', page, re.I | re.S)
        def clean(value: str) -> str:
            value = re.sub(r'<[^>]+>', ' ', value)
            return re.sub(r'\s+', ' ', unescape(value)).strip()
        artist = title = ''
        for a, t in matches:
            a, t = clean(a), clean(t)
            if a and t and '%' not in a and '%' not in t and len(a) < 120 and len(t) < 160:
                artist, title = a, t
                break
        if not (artist or title):
            plain = clean(page)
            if station == 'fenomen':
                m = re.search(r"Şu anda Radyo Fenomen'de\s+(.+?)\s+(.+?)\s+DİNLE", plain, re.I)
                if m:
                    artist, title = m.group(1).strip(), m.group(2).strip()
            elif station == 'metro_fm':
                m = re.search(r'ŞU AN ÇALAN\s+(.{2,80}?)\s+CANLI DİNLE', plain, re.I)
                if m:
                    title = m.group(1).strip()
        payload = {'ok': bool(artist or title), 'station': station, 'artist': artist, 'title': title}
        if artist or title:
            _radio_cache[station] = (now, payload)
        else:
            # Cache empty results briefly too: provider outages or markup changes
            # must not turn every active client poll into another outbound fetch.
            _radio_cache[station] = (now, payload)
        return payload
    except Exception as exc:
        if cached and cached[1].get('ok'):
            _radio_cache[station] = (now, cached[1])
            return cached[1]
        payload = {'ok': False, 'station': station, 'artist': '', 'title': '', 'error': type(exc).__name__}
        _radio_cache[station] = (now, payload)
        return payload


# Google/Supabase auth is optional for local guest development.
# An older venv can therefore still start the lobby instead of killing the whole backend.
try:
    from app.api.auth_me import router as auth_router
    app.include_router(auth_router,prefix='/api')
except ModuleNotFoundError:
    fallback=APIRouter()
    @fallback.get('/auth/me')
    async def auth_unavailable():
        raise HTTPException(503,'google_auth_dependencies_missing')
    app.include_router(fallback,prefix='/api')

app.include_router(game_router,prefix='/api')
app.include_router(account_router,prefix='/api')
app.include_router(phase4_router,prefix='/api')
from app.api.ops_extra import router as ops_extra_router, push_to_player
from app.services.account_store import STORE as _STORE
app.include_router(ops_extra_router,prefix='/api')
from app.api.community import router as community_router
app.include_router(community_router,prefix='/api')
from app.api.fun import router as fun_router
app.include_router(fun_router,prefix='/api')
from app.api.cup import router as cup_router
app.include_router(cup_router,prefix='/api')
_STORE.push_hook=push_to_player

@app.on_event('startup')
async def _start_background_ops():
    import asyncio, os
    # Canlı hat, senkron uçlardan olayları bu döngüye güvenle aktarır.
    from app.services import live_hub as _live_hub
    _live_hub.attach_loop(asyncio.get_running_loop())
    from app.api.ops_extra import background_ops_loop, broadcast_loop
    if not os.environ.get('PYTEST_CURRENT_TEST'):
        asyncio.create_task(background_ops_loop())
        asyncio.create_task(broadcast_loop())
    try:
        from app.api.game import room_janitor_loop
        if not os.environ.get('PYTEST_CURRENT_TEST'):
            asyncio.create_task(room_janitor_loop())
    except Exception as exc:  # temizleyici olmasa da sunucu açılır
        print(f'OKEYX_ROOM_JANITOR_FAIL {exc}', flush=True)
    if not os.environ.get('PYTEST_CURRENT_TEST'):
        asyncio.create_task(_radio_health_loop())


async def _radio_health_loop():
    """Radyo kanallarını açılıştan 30 sn sonra, sonra 6 saatte bir denetle."""
    import asyncio
    from app.services import radio_health
    await asyncio.sleep(30)
    while True:
        try:
            out = radio_health.summary(await radio_health.check_all(force=True))
            print(f"OKEYX_RADIO_HEALTH ok={len(out['ok_ids'])} dead={','.join(out['dead_ids'])}", flush=True)
        except Exception as exc:
            print(f'OKEYX_RADIO_HEALTH_FAIL {exc}', flush=True)
        await asyncio.sleep(radio_health.TTL_OK)

@app.on_event('startup')
async def _startup_watchdog():
    # Local USB gameplay must become healthy immediately. Supabase JWKS is only
    # needed by the internet/release bootstrap path; waiting for it here was
    # making /healthz look ready late and the Flutter lobby time out.
    if not settings.local_dev_mode:
        try:
            await _jwks()
        except Exception as exc:
            print(f'OKEYX_JWKS_PREWARM_FAIL {exc}', flush=True)
    else:
        print('OKEYX_LOCAL_GAMEPLAY_READY', flush=True)
    start_watchdog()


@app.on_event('shutdown')
async def _shutdown_flush():
    # Kapanmadan önce açık masaları ve bekleyen hesap değişikliklerini Supabase'e yaz.
    try:
        from app.api.game import flush_runtime_on_shutdown
        flush_runtime_on_shutdown()
    except Exception as exc:
        print(f'OKEYX_SHUTDOWN_ROOMS_FAIL {exc}', flush=True)
    try:
        from app.services.account_store import STORE
        STORE.flush()
    except Exception as exc:
        print(f'OKEYX_SHUTDOWN_FLUSH_FAIL {exc}', flush=True)
