"""Hata kaydı, yavaş istek takibi ve bellek içi sayaçlar (Render günlüklerine yazılır)."""
from __future__ import annotations

import logging
import re
import time
import uuid
from collections import Counter, deque

from starlette.requests import Request
from starlette.responses import JSONResponse

log = logging.getLogger('okeyx')
if not log.handlers:
    h = logging.StreamHandler()
    h.setFormatter(logging.Formatter('%(asctime)s %(levelname)s okeyx %(message)s'))
    log.addHandler(h)
    log.setLevel(logging.INFO)

SLOW_SECONDS = 1.5
STARTED = time.time()
STATUS = Counter()           # '2xx','4xx','5xx'
SLOW: deque = deque(maxlen=50)   # son yavaş istekler
ERRORS: deque = deque(maxlen=50)  # son 5xx / istisnalar
ROUTE_MS: dict[str, deque] = {}
ENDPOINT_IO: dict[str, dict] = {}
WEBSOCKET_IO: dict[str, dict] = {}
_ROUTE_KEYS = ('/lobby/rooms', '/lobby/quick', '/action', '/chat', '/spectate', '/manage')
_WS_ROUTES = (
    (re.compile(r'^/api/game/[^/]+/ws$'), '/api/game/{room_id}/ws'),
    (re.compile(r'^/api/game/[^/]+/spectate/ws$'), '/api/game/{room_id}/spectate/ws'),
    (re.compile(r'^/api/live/ws$'), '/api/live/ws'),
)


def _route_bucket(path: str) -> str | None:
    for key in _ROUTE_KEYS:
        if key in path:
            return key
    return None


def _pct_ms(samples, pct: float):
    if not samples:
        return None
    ordered = sorted(samples)
    index = min(len(ordered) - 1, int(round((pct / 100.0) * (len(ordered) - 1))))
    return round(ordered[index] * 1000.0, 2)


def snapshot() -> dict:
    return {
        'uptime_seconds': int(time.time() - STARTED),
        'status_counts': dict(STATUS),
        'recent_slow': list(SLOW)[-10:],
        'recent_errors': list(ERRORS)[-10:],
        'route_ms': {
            key: {'n': len(samples), 'p50_ms': _pct_ms(samples, 50), 'p95_ms': _pct_ms(samples, 95)}
            for key, samples in ROUTE_MS.items()
        },
        # Route templates and byte totals only: never retain player IDs,
        # tokens, query strings, request bodies, or response contents.
        'endpoint_io': {key: {
            'requests': value['requests'],
            'request_bytes': value['request_bytes'],
            'response_bytes': value['response_bytes'],
            'duration_ms_total': round(value['duration_ms_total'], 2),
            'duration_ms_avg': round(value['duration_ms_total'] / value['requests'], 2) if value['requests'] else 0,
            'status_counts': dict(value['status_counts']),
        } for key, value in ENDPOINT_IO.items()},
        'websocket_io': {key: {
            'connections': value['connections'],
            'accepted': value['accepted'],
            'messages_in': value['messages_in'],
            'messages_out': value['messages_out'],
            'bytes_in': value['bytes_in'],
            'bytes_out': value['bytes_out'],
            'duration_ms_total': round(value['duration_ms_total'], 2),
            'close_codes': dict(value['close_codes']),
        } for key, value in WEBSOCKET_IO.items()},
    }


def _websocket_route(path: str) -> str:
    for pattern, template in _WS_ROUTES:
        if pattern.fullmatch(path):
            return template
    return '/unmatched'


class WebSocketObservabilityMiddleware:
    """Count application WebSocket frames and byte sizes without recording content or IDs."""

    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope.get('type') != 'websocket':
            await self.app(scope, receive, send)
            return
        route = _websocket_route(str(scope.get('path') or ''))
        row = WEBSOCKET_IO.setdefault(route, {
            'connections': 0, 'accepted': 0, 'messages_in': 0, 'messages_out': 0,
            'bytes_in': 0, 'bytes_out': 0, 'duration_ms_total': 0.0,
            'close_codes': Counter(),
        })
        started = time.perf_counter()
        closed = False

        def frame_size(message: dict) -> int:
            value = message.get('text')
            if isinstance(value, str):
                return len(value.encode('utf-8'))
            value = message.get('bytes')
            return len(value) if isinstance(value, (bytes, bytearray, memoryview)) else 0

        def record_close(code: int | str):
            nonlocal closed
            if closed:
                return
            row['close_codes'][str(code)] += 1
            closed = True

        async def counted_receive():
            nonlocal closed
            message = await receive()
            kind = message.get('type')
            if kind == 'websocket.connect':
                row['connections'] += 1
            elif kind == 'websocket.receive':
                row['messages_in'] += 1
                row['bytes_in'] += frame_size(message)
            elif kind == 'websocket.disconnect':
                record_close(int(message.get('code', 1000)))
            return message

        async def counted_send(message: dict):
            nonlocal closed
            kind = message.get('type')
            if kind == 'websocket.accept':
                row['accepted'] += 1
            elif kind == 'websocket.send':
                row['messages_out'] += 1
                row['bytes_out'] += frame_size(message)
            elif kind == 'websocket.close':
                record_close(int(message.get('code', 1000)))
            await send(message)

        try:
            await self.app(scope, counted_receive, counted_send)
        finally:
            if not closed:
                row['close_codes']['abnormal'] += 1
            row['duration_ms_total'] += (time.perf_counter() - started) * 1000.0


def _endpoint_key(request: Request, status_code: int) -> str:
    route = request.scope.get('route')
    template = getattr(route, 'path', None)
    if not template:
        # Unknown/unmatched paths are grouped instead of retaining arbitrary
        # caller-supplied path segments.
        template = '/unmatched'
    return f'{request.method} {template} {status_code}'


def _record_endpoint_io(key: str, status_code: int, request_bytes: int, response_bytes: int, duration_ms: float) -> None:
    row = ENDPOINT_IO.setdefault(key, {
        'requests': 0,
        'request_bytes': 0,
        'response_bytes': 0,
        'duration_ms_total': 0.0,
        'status_counts': Counter(),
    })
    row['requests'] += 1
    row['request_bytes'] += max(0, request_bytes)
    row['response_bytes'] += max(0, response_bytes)
    row['duration_ms_total'] += max(0.0, duration_ms)
    row['status_counts'][str(status_code)] += 1


async def observability_middleware(request: Request, call_next):
    rid = uuid.uuid4().hex[:10]
    t0 = time.perf_counter()
    try:
        response = await call_next(request)
    except Exception as exc:  # beklenmeyen hata: kaydet, gövdeyi sızdırma
        ERRORS.append({'rid': rid, 'path': request.url.path, 'error': type(exc).__name__, 'at': int(time.time())})
        STATUS['5xx'] += 1
        log.exception('unhandled rid=%s %s %s', rid, request.method, request.url.path)
        return JSONResponse({'detail': 'internal_error', 'request_id': rid}, status_code=500)
    dt = time.perf_counter() - t0
    STATUS[f'{response.status_code // 100}xx'] += 1
    if response.status_code >= 500:
        ERRORS.append({'rid': rid, 'path': request.url.path, 'status': response.status_code, 'at': int(time.time())})
        log.error('5xx rid=%s %s %s -> %s', rid, request.method, request.url.path, response.status_code)
    if dt >= SLOW_SECONDS:
        SLOW.append({'rid': rid, 'path': request.url.path, 'seconds': round(dt, 2), 'at': int(time.time())})
        log.warning('slow rid=%s %s %s %.2fs', rid, request.method, request.url.path, dt)
    bucket = _route_bucket(request.url.path)
    if bucket:
        ROUTE_MS.setdefault(bucket, deque(maxlen=200)).append(dt)
    response.headers['X-Request-Id'] = rid

    # Count bytes as Starlette sends the body. This also handles streaming
    # responses without buffering them or changing their contents.
    endpoint_key = _endpoint_key(request, response.status_code)
    try:
        request_bytes = max(0, int(request.headers.get('content-length', '0') or 0))
    except (TypeError, ValueError):
        request_bytes = 0
    body_iterator = response.body_iterator

    async def count_response_bytes():
        response_bytes = 0
        try:
            async for chunk in body_iterator:
                if isinstance(chunk, (bytes, bytearray, memoryview)):
                    response_bytes += len(chunk)
                yield chunk
        finally:
            _record_endpoint_io(
                endpoint_key,
                response.status_code,
                request_bytes,
                response_bytes,
                (time.perf_counter() - t0) * 1000.0,
            )

    response.body_iterator = count_response_bytes()
    return response
