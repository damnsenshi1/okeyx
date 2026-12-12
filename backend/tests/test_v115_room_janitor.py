"""Madde 39: uzun süre testinde bellek sızıntısı — biten/boş masalar temizlenir, canlı masa kalır."""
from app.api import game as G
from app.services.game_runtime import Room


def _mk(rid, *, started=False, finished=False, settled=False, humans=('p1',), age=0.0, now=10_000_000.0):
    r = Room(seed=3, random_starter=False)
    r.state.started = started
    r.state.match_finished = finished
    G.ROOMS[rid] = r
    m = G._ensure_meta(rid)
    m['player_ids'] = {i: pid for i, pid in enumerate(humans)}
    m['settled'] = settled
    m['created_at'] = now - age
    m['touched'] = now - age
    return m


def test_prune_rules(monkeypatch):
    monkeypatch.setattr(G, '_persist_runtime', lambda force=False: None)
    G.ROOMS.clear(); G.ROOM_META.clear(); G.SOCKETS.clear(); G.SPECTATOR_SOCKETS.clear()
    now = 10_000_000.0
    _mk('bitti-eski', started=True, finished=True, settled=True, age=20 * 60)
    _mk('bitti-yeni', started=True, finished=True, settled=True, age=60)
    _mk('bos-eski', humans=(), age=20 * 60)
    _mk('oyun-suruyor', started=True, age=2 * 3600)
    _mk('terk-edilmis', started=True, age=7 * 3600)
    _mk('bitti-bagli', started=True, finished=True, settled=True, age=3 * 3600)
    G.SOCKETS['bitti-bagli'] = {0: [object()]}
    removed = G.prune_rooms(now)
    assert removed == 3
    assert set(G.ROOMS) == {'bitti-yeni', 'oyun-suruyor', 'bitti-bagli'}
    assert set(G.ROOM_META) == set(G.ROOMS)
    G.ROOMS.clear(); G.ROOM_META.clear(); G.SOCKETS.clear()
