from app.services import slot_rooms as S


def _acc(name, chips=1000):
    return {'name': name, 'salon_chips': chips, 'vip_level': 2, 'level': 7, 'avatar_url': None}


def test_players_share_room_until_full_then_new_room():
    S.reset_for_tests()
    rooms = set()
    for i in range(7):
        out = S.join(f'p{i}', _acc(f'Oyuncu{i}'), now=1000 + i)
        rooms.add(out['room']['id'])
    assert len(rooms) == 2
    first = S.snapshot('p0', now=1010)
    assert len(first['players']) == S.ROOM_CAPACITY
    assert any(p['me'] for p in first['players'])


def test_presence_timeout_removes_idle_player():
    S.reset_for_tests()
    S.join('a', _acc('A'), now=1000)
    S.join('b', _acc('B'), now=1000)
    snap = S.snapshot('a', now=1000 + S.PRESENCE_TIMEOUT_S + 5)
    assert [p['player_id'] for p in snap['players']] == ['a']


def test_chat_rate_limit_and_feed_and_ticker():
    S.reset_for_tests()
    g = {}
    S.join('a', _acc('A'), now=1000)
    S.join('b', _acc('B'), now=1000)
    assert S.chat('a', 'selam', now=1001)['ok'] is True
    assert S.chat('a', 'tekrar', now=1001.5)['code'] == 'slow_down'
    S.on_spin('b', _acc('B'), {'payout_coins': 50000, 'multiplier': 25}, g, now=1002)
    snap = S.snapshot('a', now=1003)
    assert snap['chat'][-1]['text'] == 'selam'
    assert snap['feed'][-1]['payout'] == 50000
    assert snap['ticker'][-1]['name'] == 'B'
    assert [p for p in snap['players'] if p['player_id'] == 'b'][0]['last_win'] == 50000


def test_daily_ranking_rolls_over_and_prize_claimed_once():
    S.reset_for_tests()
    g = {}
    day1 = 1_765_000_000  # sabit bir gün
    S.on_spin('a', _acc('A'), {'payout_coins': 900, 'multiplier': 3}, g, now=day1)
    S.on_spin('b', _acc('B'), {'payout_coins': 500, 'multiplier': 2}, g, now=day1)
    r = S.ranking(g, 'a', now=day1)
    assert [x['player_id'] for x in r['today']] == ['a', 'b']
    day2 = day1 + 86400
    S.on_spin('c', _acc('C'), {'payout_coins': 10, 'multiplier': 1}, g, now=day2)
    r2 = S.ranking(g, 'a', now=day2)
    assert r2['claimable'] == S.RANK_PRIZES[0]
    acc = _acc('A', chips=0)
    out = S.claim_rank_prize(g, 'a', acc)
    assert out['ok'] and acc['salon_chips'] == S.RANK_PRIZES[0]
    assert S.claim_rank_prize(g, 'a', acc)['code'] == 'already_claimed'
    assert S.claim_rank_prize(g, 'zz', acc)['code'] == 'not_ranked'


def test_endpoints_join_poll_chat(tmp_path, monkeypatch):
    from fastapi.testclient import TestClient
    from app.main import app
    from app.api import phase4
    from tests.test_v1127_ready_free_social import _store
    S.reset_for_tests()
    store = _store(tmp_path)
    monkeypatch.setattr(phase4, 'STORE', store)
    c = TestClient(app)
    a = store.get('p1'); b = store.get('p2')
    h1 = {'x-account-token': a['session_token']}; h2 = {'x-account-token': b['session_token']}
    j1 = c.post('/api/phase4/slot/room/join', json={'player_id': 'p1'}, headers=h1).json()
    j2 = c.post('/api/phase4/slot/room/join', json={'player_id': 'p2'}, headers=h2).json()
    assert j1['ok'] and j2['room']['id'] == j1['room']['id']
    assert c.post('/api/phase4/slot/room/chat', json={'player_id': 'p1', 'text': 'iyi şanslar'}, headers=h1).json()['ok'] is True
    st = c.get('/api/phase4/slot/room', params={'player_id': 'p2'}, headers=h2).json()
    assert len(st['players']) == 2 and st['chat'][-1]['text'] == 'iyi şanslar' and 'ranking' in st
    assert c.get('/api/phase4/slot/room', params={'player_id': 'p2'}, headers={'x-account-token': 'yanlis'}).status_code == 401


def test_net_reaction_clears_after_partial_loss_without_changing_gross_rank():
    S.reset_for_tests()
    g = {}
    S.join('a', _acc('A'), now=1000)
    S.on_spin('a', _acc('A'), {'payout_coins': 200, 'event_bonus_coins': 10, 'wager': 100}, g, now=1001)
    snap = S.snapshot('a', now=1002)
    assert snap['players'][0]['last_win'] == 110
    assert snap['feed'][-1]['payout'] == 110
    S.on_spin('a', _acc('A'), {'payout_coins': 50, 'wager': 100}, g, now=1003)
    snap = S.snapshot('a', now=1004)
    assert snap['players'][0]['last_win'] == 0
    assert len(snap['feed']) == 1
    assert g['slot_daily']['won']['a'] == 250
    S.reset_for_tests()
