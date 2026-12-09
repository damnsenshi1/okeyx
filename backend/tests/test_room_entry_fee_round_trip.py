import pytest
from fastapi.testclient import TestClient

from app.api import game
from app.main import app


client = TestClient(app)


@pytest.mark.parametrize(('entry_fee', 'turbo', 'required_balance'), [
    (1_000, False, 1_000),
    (25_000, False, 25_000),
    (25_000, True, 250_000),
    (5_000_000, False, 5_000_000),
])
def test_create_room_preserves_selected_entry_fee(entry_fee, turbo, required_balance):
    pid = f'entry-fee-{entry_fee}-{int(turbo)}'
    account = game.STORE.ensure(pid, pid, None, None, is_guest=False)
    game.STORE.sync_local_wallet(pid, 5_000_000, 0)

    response = client.post('/api/lobby/rooms', json={
        'player_id': pid,
        'account_token': account['session_token'],
        'entry_fee': entry_fee,
        'turbo': turbo,
        'rounds': 1,
    })

    assert response.status_code == 200, response.text
    state = response.json()['state']
    assert state['entry_fee'] == entry_fee
    assert state['required_balance'] == required_balance
