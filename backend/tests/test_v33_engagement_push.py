import time
import uuid
from app.api import ops_extra
from app.services import live_hub


class FakeSender:
    def __init__(self): self.sent = []
    def send(self, tok, title, body, data=None):
        self.sent.append((tok, title, body, data)); return True


def _acc(store, pid, **kw):
    a = store._data.setdefault('accounts', {})[pid] = {'id': pid, 'name': pid, 'push_tokens': ['t-' + pid], 'friends': [], 'daily': {}, 'last_seen': 0}
    a.update(kw); return a


def test_online_player_gets_no_push(monkeypatch):
    fs = FakeSender(); monkeypatch.setattr(ops_extra, 'fcm', lambda: fs)
    _acc(ops_extra.STORE, 'p_on1')
    monkeypatch.setattr(live_hub, 'is_online', lambda pid: pid == 'p_on1')
    assert ops_extra.push_to_player('p_on1', 'Davet', 'x', {'kind': 'invite'}) == 0
    assert fs.sent == []


def test_engagement_once_per_day_and_window(monkeypatch):
    fs = FakeSender(); monkeypatch.setattr(ops_extra, 'fcm', lambda: fs)
    monkeypatch.setattr(live_hub, 'online_ids', lambda: set())
    monkeypatch.setattr(live_hub, 'is_online', lambda pid: False)
    base = 1_800_000_000 - (1_800_000_000 + 3 * 3600) % 86400  # TR gece yarısı
    morning = base + 9 * 3600 + 600
    before_morning = base + 8 * 3600 + 59 * 60
    u = uuid.uuid4().hex[:6]
    a1, a2 = 'p_eng1' + u, 'p_eng_recent' + u
    _acc(ops_extra.STORE, a1, last_seen=morning - 10 * 3600)
    _acc(ops_extra.STORE, a2, last_seen=morning - 600)
    assert ops_extra.send_engagement_pushes(before_morning) == 0
    ops_extra.send_engagement_pushes(morning)
    who = {d[0] for d in fs.sent}
    assert 't-' + a1 in who and 't-' + a2 not in who
    n = len(fs.sent)
    ops_extra.send_engagement_pushes(morning + 8 * 3600)  # öğleden sonra, yeni gönderim penceresi yok
    assert not any(d[0] == 't-' + a1 for d in fs.sent[n:])
