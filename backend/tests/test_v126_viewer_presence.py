"""Arkadaş listesindeki "İzle"/"Katıl": izleyene göre süzülür (engel, kapalı masa)."""
from app.api import account as A
from app.api import game as G


def test_blocked_viewer_does_not_get_watch_or_join(monkeypatch):
    accounts = {
        'oyuncu': {'blocked': ['izleyen']},
        'izleyen': {'blocked': [], 'friends': ['oyuncu']},
        'dost': {'blocked': [], 'friends': ['oyuncu']},
    }
    monkeypatch.setattr(G.STORE, 'get', lambda pid: accounts.get(pid))
    monkeypatch.setitem(G.ROOM_META, 'masa-x', {'player_ids': {0: 'oyuncu'}, 'allow_spectators': True, 'spectators': {}})
    row = {'id': 'oyuncu', 'room_id': 'masa-x', 'can_spectate': True, 'joinable': True}
    blocked = A._for_viewer(row, 'izleyen')
    assert blocked['can_spectate'] is False and blocked['joinable'] is False
    ok = A._for_viewer(row, 'dost')
    assert ok['can_spectate'] is True and ok['joinable'] is True
    # Odası olmayan satıra dokunulmaz.
    assert A._for_viewer({'id': 'x'}, 'izleyen') == {'id': 'x'}


def test_closed_table_hides_watch(monkeypatch):
    monkeypatch.setattr(G.STORE, 'get', lambda pid: {'blocked': []})
    monkeypatch.setitem(G.ROOM_META, 'masa-k', {'player_ids': {0: 'oyuncu'}, 'allow_spectators': False, 'spectators': {}})
    out = A._for_viewer({'id': 'oyuncu', 'room_id': 'masa-k', 'can_spectate': True}, 'izleyen')
    assert out['can_spectate'] is False
