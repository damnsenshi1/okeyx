"""Sahip kararı 20.12.2026: turbo maçta masadan çıkış kapalı kalır; el bitince
bağlantısı kopuk oyuncu masadan çıkarılır (bot oynar, hesaplaşmada kalır,
uygulamayı açınca bu masaya geri çekilmez)."""
import asyncio
from pathlib import Path
from app.api import game
from app.services.account_store import AccountStore


def _setup(tmp_path: Path, monkeypatch):
    game.ROOMS.clear(); game.ROOM_META.clear(); game.SOCKETS.clear()
    s = AccountStore(tmp_path / 'accounts.json')
    for pid, name in [('p1', 'Bir'), ('p2', 'Iki')]:
        s.ensure(pid, name, None, None, is_guest=False); s._data['accounts'][pid]['chips'] = 1_000_000
    s._save()
    monkeypatch.setattr(game, 'STORE', s); monkeypatch.setattr(game, '_persist_runtime', lambda force=False: None)
    a = s.get('p1')
    c = game.create_room(game.CreateRoomIn(player_id='p1', account_token=a['session_token'], owner_name='Bir'))
    b = s.get('p2')
    j = asyncio.run(game.join_room(c['room_id'], game.JoinRoomIn(name='Iki', player_id='p2', account_token=b['session_token'])))
    return s, c, j


def test_turbo_hand_end_drops_long_disconnected_player(tmp_path, monkeypatch):
    s, c, j = _setup(tmp_path, monkeypatch)
    rid = c['room_id']; r = game.ROOMS[rid]; m = game.ROOM_META[rid]
    r.state.turbo = True
    seat = j['seat']
    m['connected'][seat] = False; m['disconnect_at'][seat] = game._now() - game.DISCONNECT_GRACE_SECONDS - 5
    m['connected'][c['seat']] = True
    assert game._drop_turbo_disconnected(rid) is True
    assert 'p2' in m['turbo_dropped_ids'] and 'p1' not in m['turbo_dropped_ids']
    assert r.state.player(seat).bot is True
    # Hesaplaşma için koltuk kaydı korunur (kural/ekonomi değişmez).
    assert m['player_ids'][seat] == 'p2'
    # İkinci çağrı bir şey değiştirmez.
    assert game._drop_turbo_disconnected(rid) is False


def test_short_disconnect_and_standard_tables_untouched(tmp_path, monkeypatch):
    s, c, j = _setup(tmp_path, monkeypatch)
    rid = c['room_id']; r = game.ROOMS[rid]; m = game.ROOM_META[rid]
    seat = j['seat']
    m['connected'][seat] = False; m['disconnect_at'][seat] = game._now() - 5
    r.state.turbo = True
    assert game._drop_turbo_disconnected(rid) is False
    m['disconnect_at'][seat] = game._now() - 999
    r.state.turbo = False
    assert game._drop_turbo_disconnected(rid) is False


def test_dropped_player_is_not_pulled_back_while_match_runs(tmp_path, monkeypatch):
    s, c, j = _setup(tmp_path, monkeypatch)
    rid = c['room_id']; m = game.ROOM_META[rid]
    m.setdefault('turbo_dropped_ids', set()).add('p2')
    b = s.get('p2')
    try:
        out = game.reconnect_game(game.ReconnectIn(player_id='p2', account_token=b['session_token']))
    except Exception as exc:  # aday oda yoksa 404 döner
        out = {'error': str(exc)}
    assert out.get('room_id') != rid
