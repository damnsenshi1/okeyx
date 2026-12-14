"""25 maddenin sunucuda doğrulanabilen kanıtları.

Flutter widget testleri ve gerçek cihaz bu ortamda çalıştırılamaz;
onlar docs/MADDE25_KANIT.md içinde komut olarak durur.
"""
import time
from collections import Counter

from fastapi.testclient import TestClient

from app.api import account as A
from app.api import community
from app.api import ops_extra
from app.api.account import CoinTransferIn, parse_compact_amount
from app.main import app
from app.services.account_store import GIFT_CATALOG, GIFT_FUN, AccountStore
from app.services.fun_world import PET_ACTIONS, PET_DAILY_CAP, PET_LEVEL_REWARDS, FunWorld
from app.services.game_runtime import Room

client = TestClient(app)


def test_item2_quiet_hours_block_evening_and_morning_window_is_narrow():
    # 2026-01-05 21:30 TR = 18:30 UTC
    evening = 1767641400
    morning = evening - (12 * 3600 + 30 * 60)  # 09:00 TR
    assert ops_extra.quiet_hours(evening) is True
    assert ops_extra.quiet_hours(morning) is False
    assert ops_extra.morning_push_window(morning) is True
    assert ops_extra.morning_push_window(evening) is False
    assert ops_extra.notify_started_events(evening) == 0


def test_item4_cat_level_bonus_once_and_daily_cap_holds(tmp_path):
    store = AccountStore(tmp_path / 'cat.json')
    store.ensure('c', 'C', None, None, is_guest=False)
    store._data['accounts']['c']['chips'] = 0
    fw = FunWorld(store)
    now = 1_800_000_000
    assert fw.adopt('c', 'cat', 'Pati', now=now)['ok']
    store._data['accounts']['c']['pets']['cat']['xp'] = 110
    out = fw.pet_action('c', 'cat', 'play', now=now)
    assert out['leveled_up'] is True
    assert out['level_bonus'] == PET_LEVEL_REWARDS[2]
    again = fw.pet_action('c', 'cat', 'play', now=now + 40 * 60)
    assert int(again.get('level_bonus') or 0) == 0
    assert PET_ACTIONS['feed'][3] == 0
    assert PET_DAILY_CAP == 40_000


def test_item6_chat_delete_routes_are_registered():
    paths = {getattr(r, 'path', '') for r in community.router.routes}
    assert '/chat/delete' in paths
    assert '/chat/delete-many' in paths
    assert '/chat/clear' in paths
    assert '/dm/delete' in paths
    assert '/dm/delete-many' in paths


def test_item10_fun_gifts_exist_and_gosteri_is_not_a_style():
    for gid in ('zurna', 'halay', 'tesbih', 'kemence', 'davul'):
        assert gid in GIFT_CATALOG
        assert gid in GIFT_FUN
        assert GIFT_CATALOG[gid]['style'] == 'fun'
        assert GIFT_CATALOG[gid]['cost'] == 0
    assert 'gosteri' not in {row.get('style') for row in GIFT_CATALOG.values()}
    assert 'Gösteri' not in {row.get('name') for row in GIFT_CATALOG.values()}


def test_item14_unseeded_deals_cover_colors_without_a_fixed_first_tile():
    colors = Counter()
    first = []
    for _ in range(80):
        room = Room(seed=None, random_starter=False)
        tile = room.state.player(0).hand[0]
        first.append(tile.id)
        if tile.color is not None:
            colors[tile.color] += 1
        dealt = [t.id for s in range(4) for t in room.state.player(s).hand]
        dealt += [t.id for t in room.state.stock]
        dealt.append(room.state.indicator.id)
        assert len(dealt) == 106 and len(set(dealt)) == 106
    assert len(set(first)) > 20
    assert len(colors) == 4


def test_item15_room_create_and_discard_stay_inside_a_local_budget():
    started = time.perf_counter()
    room = None
    for i in range(40):
        room = Room(seed=15000 + i, random_starter=False)
    create_s = time.perf_counter() - started
    assert room is not None and create_s < 3
    # Ölçüm bütçesi: hızlandık iddiası değil, yerel üst sınır.
    assert create_s / 40 < 0.08


def test_item18_public_profile_relationship():
    store = A.STORE
    a = store.ensure('viewer-25-kanit', 'A', None, None, is_guest=False)
    b = store.ensure('target-25-kanit', 'B', None, None, is_guest=False)
    store._data['accounts'][a['id']]['friends'] = [x for x in store._data['accounts'][a['id']].get('friends') or [] if x != b['id']]
    store._data['accounts'][b['id']]['friends'] = [x for x in store._data['accounts'][b['id']].get('friends') or [] if x != a['id']]
    store._data['accounts'][a['id']]['sent_friend_requests'] = []
    store._data['accounts'][b['id']]['friend_requests'] = []
    # 14.12: ilişki yalnız doğrulanmış oturuma söylenir → isteklerde oturum başlığı.
    ha = {'x-account-token': store._data['accounts'][a['id']]['session_token']}
    hb = {'x-account-token': store._data['accounts'][b['id']]['session_token']}
    none_rel = client.get(f"/api/account/public/{b['id']}?viewer_id={a['id']}", headers=ha)
    assert none_rel.status_code == 200
    assert none_rel.json()['relationship'] == 'none'
    assert store.request_friend(a['id'], b['id'])['ok'] is True
    sent = client.get(f"/api/account/public/{b['id']}?viewer_id={a['id']}", headers=ha).json()['relationship']
    incoming = client.get(f"/api/account/public/{a['id']}?viewer_id={b['id']}", headers=hb).json()['relationship']
    assert sent == 'sent' and incoming == 'incoming'
    assert store.request_friend(a['id'], b['id'])['code'] == 'already_requested'
    assert store.accept_friend(b['id'], a['id'])['ok'] is True
    friend = client.get(f"/api/account/public/{b['id']}?viewer_id={a['id']}", headers=ha).json()['relationship']
    assert friend == 'friend'


def test_item19_online_player_gets_in_app_request_but_phone_push_is_skipped(monkeypatch):
    store = A.STORE
    a = store.ensure('from-25-kanit', 'Ali', None, None, is_guest=False)
    b = store.ensure('to-25-kanit', 'Veli', None, None, is_guest=False)
    store._data['accounts'][b['id']]['push_tokens'] = ['token-1']
    store._data['accounts'][b['id']]['friend_requests'] = []
    store._data['accounts'][a['id']]['sent_friend_requests'] = []
    store._data['accounts'][b['id']]['notifications'] = []
    notes = []

    class _Sender:
        def send(self, *args, **kwargs):
            notes.append(args)
            return True

    monkeypatch.setattr(ops_extra, 'fcm', lambda: _Sender())
    monkeypatch.setattr(ops_extra, 'STORE', store)
    monkeypatch.setattr(ops_extra, 'player_online', lambda pid: pid == b['id'])
    sent = ops_extra.push_to_player(b['id'], 'Arkadaşlık isteği', 'Ali', {'kind': 'friend_request', 'from_id': a['id']})
    assert sent == 0 and notes == []
    monkeypatch.setattr(ops_extra, 'player_online', lambda pid: False)
    sent_off = ops_extra.push_to_player(b['id'], 'Arkadaşlık isteği', 'Ali', {'kind': 'friend_request', 'from_id': a['id']})
    assert sent_off == 1 and notes
    req = store.request_friend(a['id'], b['id'])
    assert req['ok'] is True
    inbox = store.get(b['id'])['notifications']
    assert inbox and inbox[0]['kind'] == 'friend_request'
    assert inbox[0]['data']['from_id'] == a['id']
    again = store.request_friend(a['id'], b['id'])
    assert again.get('code') == 'already_requested'
    assert sum(1 for n in store.get(b['id'])['notifications'] if n['kind'] == 'friend_request') == 1


def test_item21_transfer_parses_compact_amounts_and_checks_balance(tmp_path):
    assert parse_compact_amount('2m') == 2_000_000
    assert parse_compact_amount('1.5m') == 1_500_000
    assert parse_compact_amount('500k') == 500_000
    assert parse_compact_amount('1k') == 1_000
    body = CoinTransferIn(from_id='a', to_id='b', amount='2m')
    assert body.amount == 2_000_000
    store = AccountStore(tmp_path / 'gold.json')
    a = store.ensure('gold-a', 'A', None, None, is_guest=False)
    b = store.ensure('gold-b', 'B', None, None, is_guest=False)
    store._data['accounts'][a['id']]['chips'] = 1000
    store._data['accounts'][a['id']]['friends'] = [b['id']]
    store._data['accounts'][b['id']]['friends'] = [a['id']]
    denied = store.transfer_coins(a['id'], b['id'], 2_000_000)
    assert denied['code'] == 'insufficient_balance'
    assert store.get(a['id'])['chips'] == 1000
    ok = store.transfer_coins(a['id'], b['id'], 1000)
    assert ok['ok'] is True
    assert store.get(a['id'])['chips'] == 0
    assert store.get(b['id'])['chips'] >= 1000


def test_item20_friend_table_notifies_once_and_respects_pref(tmp_path, monkeypatch):
    from app.api import game as G
    store = AccountStore(tmp_path / 'table.json')
    host = store.ensure('host-20', 'Host', None, None, is_guest=False)
    pal = store.ensure('pal-20', 'Pal', None, None, is_guest=False)
    store._data['accounts'][host['id']]['friends'] = [pal['id']]
    monkeypatch.setattr(G, 'STORE', store)
    G._ping_friends_table(host['id'], 'ROOM1', 'create', 'Masa kuruldu', 'Host masa kurdu')
    notes = store.get(pal['id'])['notifications']
    assert len(notes) == 1 and notes[0]['kind'] == 'friend_table'
    assert notes[0]['data']['room_id'] == 'ROOM1'
    G._ping_friends_table(host['id'], 'ROOM1', 'create', 'Masa kuruldu', 'Host masa kurdu')
    assert len(store.get(pal['id'])['notifications']) == 1
    store._data['accounts'][pal['id']]['notification_prefs'] = {'friend_table': False}
    G._ping_friends_table(host['id'], 'ROOM2', 'sit', 'Oturdu', 'Host oturdu')
    assert all(n['data'].get('room_id') != 'ROOM2' for n in store.get(pal['id'])['notifications'])


def test_item22_opponent_hands_stay_hidden():
    room = Room(seed=22, random_starter=False)
    state = room.public_state(0)
    assert state['players'][0]['hand']
    for seat in (1, 2, 3):
        assert state['players'][seat]['hand'] == []
        assert state['players'][seat]['rack_value'] is None
