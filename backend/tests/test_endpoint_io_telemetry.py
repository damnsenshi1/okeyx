from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse
from fastapi.testclient import TestClient

from app.core.observability import ENDPOINT_IO, WEBSOCKET_IO, WebSocketObservabilityMiddleware, _websocket_route, observability_middleware, snapshot


def test_observability_counts_route_bytes_without_retaining_player_id():
    ENDPOINT_IO.clear()
    app = FastAPI()
    app.middleware('http')(observability_middleware)

    @app.post('/api/profile/{player_id}')
    async def profile(player_id: str, request: Request):
        await request.json()
        return JSONResponse({'ok': True, 'player_id': player_id})

    payload = {'name': 'Oyuncu'}
    with TestClient(app) as client:
        response = client.post('/api/profile/private-player-id', json=payload)

    assert response.status_code == 200
    rows = snapshot()['endpoint_io']
    key = 'POST /api/profile/{player_id} 200'
    assert list(rows) == [key]
    assert rows[key]['requests'] == 1
    assert rows[key]['request_bytes'] == len(b'{"name":"Oyuncu"}')
    assert rows[key]['response_bytes'] == len(response.content)
    assert rows[key]['duration_ms_total'] >= rows[key]['duration_ms_avg'] >= 0
    assert rows[key]['status_counts'] == {'200': 1}
    assert 'private-player-id' not in str(rows)


def test_websocket_telemetry_counts_frames_and_hides_room_id():
    WEBSOCKET_IO.clear()
    events = [
        {'type': 'websocket.connect'},
        {'type': 'websocket.receive', 'text': '{"type":"ping"}'},
        {'type': 'websocket.disconnect', 'code': 1000},
    ]

    async def receive():
        return events.pop(0)

    sent = []

    async def send(message):
        sent.append(message)

    async def app(scope, receive, send):
        await receive()
        await send({'type': 'websocket.accept'})
        await receive()
        await send({'type': 'websocket.send', 'text': 'pong'})
        await receive()

    middleware = WebSocketObservabilityMiddleware(app)
    import asyncio
    asyncio.run(middleware(
        {'type': 'websocket', 'path': '/api/game/private-room-identifier/ws'},
        receive,
        send,
    ))

    assert sent == [{'type': 'websocket.accept'}, {'type': 'websocket.send', 'text': 'pong'}]
    row = snapshot()['websocket_io']['/api/game/{room_id}/ws']
    assert row['connections'] == row['accepted'] == 1
    assert row['messages_in'] == row['messages_out'] == 1
    assert row['bytes_in'] == len(b'{"type":"ping"}')
    assert row['bytes_out'] == len(b'pong')
    assert row['close_codes'] == {'1000': 1}
    assert 'private-room-identifier' not in str(snapshot()['websocket_io'])
    assert _websocket_route('/api/game/another-private-id/spectate/ws') == '/api/game/{room_id}/spectate/ws'
    assert _websocket_route('/api/live/ws') == '/api/live/ws'
