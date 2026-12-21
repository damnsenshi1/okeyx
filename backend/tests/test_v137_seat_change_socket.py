"""Sahip bildirimi 21.12.2026: oyunda "altının 85 bin" görünüyordu. Bekleme
odasında koltuk değişince açık bağlantı eski (bot) koltukta kalıyor, oyuncu
botun gösterim altınını kendi bakiyesi sanıyordu."""
import asyncio
from pathlib import Path
from app.api import game
from app.services.account_store import AccountStore


class _WS:
    def __init__(self): self.sent = []
    async def send_json(self, payload): self.sent.append(payload)


def _setup(tmp_path: Path, monkeypatch):
    game.ROOMS.clear(); game.ROOM_META.clear(); game.SOCKETS.clear()
    s = AccountStore(tmp_path / 'accounts.json')
    s.ensure('p1', 'Bir', None, None, is_guest=False); s._data['accounts']['p1']['chips'] = 1_400_000_000
    s._save()
    monkeypatch.setattr(game, 'STORE', s); monkeypatch.setattr(game, '_persist_runtime', lambda force=False: None)
    a = s.get('p1')
    c = game.create_room(game.CreateRoomIn(player_id='p1', account_token=a['session_token'], owner_name='Bir'))
    return s, c


def test_seat_change_moves_socket_and_balance_stays_real(tmp_path, monkeypatch):
    s, c = _setup(tmp_path, monkeypatch)
    rid, src = c['room_id'], c['seat']
    r = game.ROOMS[rid]
    dst = next(i for i in range(len(r.state.players)) if i != src and game._seat_is_open(rid, i))
    ws = _WS()
    game.SOCKETS.setdefault(rid, {}).setdefault(src, []).append(ws)
    out = asyncio.run(game.change_seat(rid, game.SitIn(seat=src, to_seat=dst, reconnect_token=c['reconnect_token'])))
    assert out['ok'] is True and out['seat'] == dst
    assert ws in game.SOCKETS[rid].get(dst, []) and ws not in game.SOCKETS[rid].get(src, [])
    assert game._ws_seat(rid, ws, src) == dst
    # Bağlantıya giden son durum yeni koltuğun gözünden ve gerçek bakiyeyle.
    last = [p for p in ws.sent if p.get('type') == 'state'][-1]['state']
    assert last['viewer_chips'] == 1_400_000_000


def test_bot_seat_view_never_reports_bot_chips(tmp_path, monkeypatch):
    s, c = _setup(tmp_path, monkeypatch)
    rid = c['room_id']; r = game.ROOMS[rid]
    other = next(i for i in range(len(r.state.players)) if i != c['seat'])
    r.set_player_identity(other, f'bot-seat-{other}', 'Bot', bot=True)
    st = game._state(rid, other)
    assert st['viewer_chips'] is None
