"""Masadaki oyuncunun bakiyesi hesaptan okunur: koltuk kaydında altın
görünmese de (yerine bot oynarken vb.) 0 sayılıp masadan atılmaz."""
import asyncio

from app.api import game as G
from app.services.account_store import AccountStore


def test_viewer_chips_come_from_account(tmp_path, monkeypatch):
    G.ROOMS.clear(); G.ROOM_META.clear(); G.SOCKETS.clear(); G.QUICK_FILL_TASKS.clear()
    store = AccountStore(tmp_path / 'a.json')
    monkeypatch.setattr(G, 'STORE', store)
    monkeypatch.setattr(G, '_persist_runtime', lambda force=False: None)
    monkeypatch.setattr(G, '_broadcast', lambda _r, **_k: asyncio.sleep(0))
    store.ensure('rich', 'Zengin', None, None, is_guest=True)
    store.credit('rich', 29_500_000_000, 'test', notify=False)
    room = G.new_room(room_name='x', waiting=True, entry_fee=5_000_000)
    rid = room.state.room_id
    G._bind_human(rid, 0, 'rich', 'Zengin')
    st = G._state(rid, 0)
    assert st['viewer_chips'] >= 29_500_000_000
    assert st['viewer_chips'] >= st['required_balance']
