"""v20.11.3: oyundan düşme sebepleri — yavaş gönderim, dağıtım sonrası eksik masa."""
import asyncio

from app.api import game as G


class _SlowWs:
    def __init__(self, fail):
        self.fail = fail

    async def send_json(self, payload):
        if self.fail == 'timeout':
            await asyncio.sleep(10)
        if self.fail == 'closed':
            raise RuntimeError('closed')


def test_single_slow_send_does_not_drop_socket(monkeypatch):
    monkeypatch.setattr(G, 'SEND_TIMEOUT', 0.05)
    r = G.new_room(room_name='Yavaş', waiting=False, entry_fee=0)
    rid = r.state.room_id
    G._ensure_meta(rid)
    ws = _SlowWs('timeout')
    G.SOCKETS.setdefault(rid, {})[0] = [ws]
    asyncio.run(G._broadcast(rid))
    assert ws in G.SOCKETS[rid][0]
    asyncio.run(G._broadcast(rid))
    assert ws in G.SOCKETS[rid][0]
    asyncio.run(G._broadcast(rid))            # 3. ardışık zaman aşımı
    assert ws not in G.SOCKETS[rid][0]


def test_closed_socket_is_dropped_immediately():
    r = G.new_room(room_name='Kapalı', waiting=False, entry_fee=0)
    rid = r.state.room_id
    G._ensure_meta(rid)
    ws = _SlowWs('closed')
    G.SOCKETS.setdefault(rid, {})[1] = [ws]
    asyncio.run(G._broadcast(rid))
    assert ws not in G.SOCKETS[rid][1]


def test_catchup_adopts_missing_and_newer_rooms_only():
    a = G.new_room(room_name='Eski sunucuda açıldı', waiting=False, entry_fee=0)
    rid_a = a.state.room_id
    meta_a = dict(G._ensure_meta(rid_a))
    del G.ROOMS[rid_a]; del G.ROOM_META[rid_a]

    b = G.new_room(room_name='Geride kaldı', waiting=False, entry_fee=0)
    rid_b = b.state.room_id
    G._ensure_meta(rid_b)['state_version'] = 3
    newer_b = dict(G.ROOM_META[rid_b]); newer_b['state_version'] = 9

    c = G.new_room(room_name='Burada oynanıyor', waiting=False, entry_fee=0)
    rid_c = c.state.room_id
    G._ensure_meta(rid_c)['state_version'] = 3
    G._HUMAN_ACTED.add(rid_c)
    newer_c = dict(G.ROOM_META[rid_c]); newer_c['state_version'] = 9

    adopted = G._adopt_remote_rooms({rid_a: a, rid_b: b, rid_c: c}, {rid_a: meta_a, rid_b: newer_b, rid_c: newer_c})
    assert rid_a in G.ROOMS and rid_a in adopted
    assert G.ROOM_META[rid_b]['state_version'] == 9
    assert rid_c not in adopted and G.ROOM_META[rid_c]['state_version'] == 3


def test_spectate_policy_friends_for_private_tables():
    r = G.new_room(room_name='Özel', waiting=False, entry_fee=0)
    m = G._ensure_meta(r.state.room_id)
    m['quick_match'] = False
    assert G._spectate_policy(m) == 'friends'
    m['allow_spectators'] = False
    assert G._spectate_policy(m) == 'closed'
    m['allow_spectators'] = True
    assert G._spectate_policy(m) == 'open'
    m['practice'] = True
    assert G._spectate_policy(m) == 'closed'
