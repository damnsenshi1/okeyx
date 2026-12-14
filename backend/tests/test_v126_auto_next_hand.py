"""Sahip kararı 14.12: çok elli maçta el bitince masa beklemez; süre dolunca
yeni el kendiliğinden başlar (kopan oyuncunun yerine bot oynar)."""
import asyncio
import time

from app.api import game as G
from app.services.account_store import STORE
from app.services.game_runtime import new_room


def test_watchdog_starts_next_hand_when_nobody_presses(monkeypatch):
    monkeypatch.setattr(G, 'NEXT_HAND_AUTO_SECONDS', 0.2)
    pid = 'oto-el-oyuncu'
    STORE.ensure(pid, 'S', None, None, is_guest=False)
    STORE.sync_local_wallet(pid, 1_000_000, 0)
    r = new_room(variant='non_fold', entry_fee=50000, max_rounds=2, room_name='t', waiting=True)
    rid = r.state.room_id
    m = G._ensure_meta(rid)
    m['legacy'] = False
    m['quick_match'] = True
    G._bind_human(rid, 0, pid, 'S')
    assert G._fill_bots_and_start(rid)
    r.intro_until_ms = 0
    for s in (1, 2, 3):
        r.state.player(s).opened = True
        r.state.player(s).opening_mode = 'series'
    r.state.stock = []
    r._finish_stock()
    assert r.state.phase == 'finished' and not r.state.match_finished
    first_round = r.state.round_index
    m['connected'][0] = False
    m['disconnect_at'][0] = time.time() - 3600

    async def run():
        try:
            await asyncio.wait_for(G.room_watchdog(), timeout=1.5)
        except asyncio.TimeoutError:
            pass

    asyncio.run(run())
    room = G.ROOMS[rid]
    assert room.state.round_index == first_round + 1
    assert room.state.phase != 'finished'
