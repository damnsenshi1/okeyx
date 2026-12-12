from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse
from fastapi.testclient import TestClient

from app.core.observability import ENDPOINT_IO, observability_middleware, snapshot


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
