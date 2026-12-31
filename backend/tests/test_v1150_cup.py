"""Boğaz Kupası: bilet, üç tur, masa akışı, haftalık sıralama, satın alma ve iade."""
import time
from calendar import timegm

import pytest
from fastapi.testclient import TestClient

from app.api import game as G
from app.main import app
from app.services import cup as mod
from app.services.account_store import AccountStore
from app.services.cup import DROP_CHANCE, Cup, maybe_drop, vip_daily_tickets, week_end
from app.services.phase4_service import Phase4Service
from tests.test_v130_matchmaking import _isolate, _player


# ───────── Servis ─────────
@pytest.fixture
def env(tmp_path, monkeypatch):
    clock = {'now': timegm((2026, 12, 30, 12, 0, 0))}
    monkeypatch.setattr(mod, '_now', lambda: clock['now'])
    monkeypatch.setattr(mod, '_day_key', lambda ts=None: time.strftime('%Y-%m-%d', time.gmtime((ts or clock['now']) + 3 * 3600)))
    store = AccountStore(tmp_path / 'a.json')
    for i in range(1, 4):
        store.ensure(f'p{i}', ('', 'Alihan', 'Velican', 'Cansu')[i], None, None, is_guest=False)
    return store, Cup(store), clock


def win_cup(cup, pid):
    mod.give_tickets(cup._acc(pid)[0], 1)
    for i in range(3):
        assert cup.begin(pid) == {'ok': True, 'stage': i}
        cup.seated(pid, f'{pid}-{i}')
        assert cup.finish_stage(pid, f'{pid}-{i}', 1)['passed']


def test_week_ends_on_turkish_monday():
    assert week_end(timegm((2026, 12, 30, 12, 0, 0))) == timegm((2027, 1, 3, 21, 0, 0))   # yılbaşı haftayı bölmez
    assert week_end(timegm((2027, 1, 3, 20, 59, 59))) == timegm((2027, 1, 3, 21, 0, 0))
    assert week_end(timegm((2027, 1, 3, 21, 0, 0))) == timegm((2027, 1, 10, 21, 0, 0))


def test_daily_ticket_once_a_day(env):
    _, cup, clock = env
    assert cup.begin('p1')['code'] == 'no_cup_ticket'
    assert cup.view('p1')['daily_ready'] and cup.claim_daily('p1')['cup']['tickets'] == 1
    assert cup.claim_daily('p1')['code'] == 'already_claimed' and not cup.view('p1')['daily_ready']
    clock['now'] += 86_400
    assert cup.claim_daily('p1')['cup']['tickets'] == 2


def test_full_run_pays_every_stage_once(env):
    store, cup, _ = env
    cup.claim_daily('p1')
    a = store._data['accounts']['p1']
    chips, gems = a['chips'], a['diamonds']
    assert cup.begin('p1')['stage'] == 0 and a['cup_tickets'] == 0
    assert cup.begin('p1')['stage'] == 0 and a['cup_tickets'] == 0      # ikinci basış bilet yemez
    assert cup.finish_stage('p1', 'baska', 1) is None                   # oturmadığı masa
    cup.seated('p1', 'r0')
    assert cup.finish_stage('p1', 'r0', 2)['next'] == 'Yarı final'
    assert cup.finish_stage('p1', 'r0', 1) is None                      # aynı masa ikinci kez ödemez
    assert a['chips'] == chips + 50_000
    cup.seated('p1', 'r1'); cup.finish_stage('p1', 'r1', 1); cup.seated('p1', 'r2')
    out = cup.finish_stage('p1', 'r2', 1)
    assert out['champion'] and out['total_coins'] == 950_000 and a['chips'] == chips + 950_000 and a['diamonds'] == gems + 10
    view = cup.view('p1')
    assert view['run'] is None and view['totals'] == {'runs': 1, 'finals': 1, 'titles': 1}
    assert view['week']['me'] == {'rank': 1, 'name': 'Alihan', 'titles': 1, 'finals': 1} and view['week']['rows'][0]['me']


def test_eliminated_player_keeps_earlier_prize_and_final_needs_first(env):
    store, cup, _ = env
    a = cup._acc('p1')[0]; mod.give_tickets(a, 2); chips = a['chips']
    cup.begin('p1'); cup.seated('p1', 'r0'); cup.finish_stage('p1', 'r0', 1)
    cup.begin('p1'); cup.seated('p1', 'r1')
    out = cup.finish_stage('p1', 'r1', 3)
    assert not out['passed'] and out['total_coins'] == 50_000 and a['chips'] == chips + 50_000
    assert cup.view('p1')['run'] is None and a['cup_tickets'] == 1
    for i, rank in enumerate((1, 1, 2)):
        cup.begin('p1'); cup.seated('p1', f'x{i}'); out = cup.finish_stage('p1', f'x{i}', rank)
    assert not out['champion'] and not out['passed'] and out['coins'] == 0 and cup.view('p1')['week']['me'] is None


def test_leaving_waiting_room_is_free_but_leaving_the_match_eliminates(env):
    _, cup, _ = env
    cup.claim_daily('p1'); cup.begin('p1')
    cup.seated('p1', 'r0'); cup.leave('p1', 'r0', playing=False)
    # Maç başlamadan çıkıldı: hiç girilmemiş sayılır, bilet geri gelir.
    v = cup.view('p1')
    assert v['run'] is None and v['tickets'] == 1 and v['totals']['runs'] == 0 and cup.finish_stage('p1', 'r0', 1) is None
    cup.leave('p1', 'r0', playing=False)
    assert cup.view('p1')['tickets'] == 1                              # ikinci çıkış bilet çoğaltmaz
    cup.begin('p1'); cup.seated('p1', 'r1'); cup.leave('p1', 'r1', playing=True)
    assert cup.view('p1')['run'] is None and cup.view('p1')['last']['rank'] == 4


def test_later_stage_waits_when_the_player_leaves_the_waiting_room(env):
    _, cup, _ = env
    cup.claim_daily('p1'); cup.begin('p1'); cup.seated('p1', 'r0'); cup.finish_stage('p1', 'r0', 1)
    cup.begin('p1'); cup.seated('p1', 'r1'); cup.leave('p1', 'r1', playing=False)
    v = cup.view('p1')
    assert v['run']['stage'] == 1 and v['tickets'] == 0
    cup.heal('p1', False)
    assert cup.view('p1')['run']['stage'] == 1


def test_orphaned_first_stage_returns_the_ticket(env):
    _, cup, clock = env
    cup.claim_daily('p1'); cup.begin('p1'); cup.seated('p1', 'r0')
    cup.heal('p1', False); assert cup.view('p1')['run']                 # masaya otururken geri alınmaz
    clock['now'] += mod.ORPHAN_SECONDS
    cup.heal('p1', True); assert cup.view('p1')['run']                  # masa yaşıyor
    cup.heal('p1', False)
    assert cup.view('p1')['run'] is None and cup.view('p1')['tickets'] == 1


def test_diamond_tickets_have_a_daily_limit(env):
    store, cup, clock = env
    a = cup._acc('p1')[0]; a['diamonds'] = 500
    assert cup.buy('p1', 'yok')['code'] == 'pack_not_found'
    assert cup.buy('p1', 't5')['ok'] and cup.buy('p1', 't5')['ok'] and a['diamonds'] == 300 and a['cup_tickets'] == 10
    assert cup.buy('p1', 't1')['code'] == 'daily_limit' and cup.view('p1')['gem_left'] == 0
    clock['now'] += 86_400
    a['diamonds'] = 24
    assert cup.buy('p1', 't1')['code'] == 'insufficient_diamonds' and a['cup_tickets'] == 10


def test_week_close_rewards_top_players_once(env):
    store, cup, clock = env
    for pid, n in (('p1', 1), ('p2', 2)):
        for _ in range(n): win_cup(cup, pid)
    mod.give_tickets(cup._acc('p3')[0], 1); cup.begin('p3')              # şampiyonluğu yok: sıralamada değil
    clock['now'] = week_end(clock['now']) + 5
    view = cup.view('p1')
    assert [(r['rank'], r['name']) for r in view['previous']] == [(1, 'Velican'), (2, 'Alihan')]
    assert view['week']['rows'] == [] and view['tickets'] == 3
    cup.view('p1'); cup.view('p2')
    p2 = store._data['accounts']['p2']
    assert p2['cup_tickets'] == 5 and p2['inventory'].count('title_bogaz_sampiyonu') == 1
    assert 'title_bogaz_ustasi' in store._data['accounts']['p1']['inventory']
    assert store._data['accounts']['p3']['cup_tickets'] == 0
    assert any('haftanın 1. oyuncususun' in n['title'] for n in p2['notifications'])


def test_drops_stop_at_one_a_week(env):
    _, cup, clock = env
    class Lucky:
        @staticmethod
        def random(): return 0.0
    class Unlucky:
        @staticmethod
        def random(): return .5
    a = cup._acc('p1')[0]
    # Bilet satılıyor: haftada en çok bir tane düşer, gün değişse de yenilenmez.
    assert [maybe_drop(a, s, rng=Lucky) for s in ('match', 'pet', 'slot')] == [True, False, False] and a['cup_tickets'] == 1
    clock['now'] = week_end(clock['now']) - 1
    assert not maybe_drop(a, 'match', rng=Lucky)
    clock['now'] += 1
    assert not maybe_drop(a, 'match', rng=Unlucky) and not maybe_drop(a, 'yok', rng=Lucky) and maybe_drop(a, 'slot', rng=Lucky)


def test_ticket_drop_is_rare():
    assert DROP_CHANCE['match'] <= .02 and DROP_CHANCE['pet'] <= .02 and DROP_CHANCE['slot'] <= .001


def test_purchase_refund_and_vip_daily(env):
    store, _, _ = env
    svc = Phase4Service(store)
    a = svc._ensure_account('p1'); a['chips'] = 1_000_000
    assert svc.grant_verified_purchase('p1', 'okeyx.ticket.10', 'b1', 7_990)['ok']
    assert svc.hub('p1')['wallet']['cup_tickets'] == 10
    assert svc.grant_verified_purchase('p1', 'okeyx.ticket.10', 'b1', 7_990)['code'] == 'already_processed' and a['cup_tickets'] == 10
    svc.refund_purchase('test', 'b1')
    assert a['cup_tickets'] == 0 and a['chips'] == 1_000_000
    svc.grant_verified_purchase('p1', 'okeyx.ticket.3', 'b2', 2_990)
    a['cup_tickets'] = 1                                               # ikisi harcandı
    svc.refund_purchase('test', 'b2')
    assert a['cup_tickets'] == 0 and a['chips'] == 600_000
    assert [vip_daily_tickets(n) for n in (0, 4, 5, 14, 15, 25, 30)] == [0, 0, 1, 1, 2, 3, 3]
    a['vip']['lifetime_spend_minor'] = 10_000_000
    out = svc.claim_vip_daily('p1')
    assert out['ok'] and out['cup_tickets'] == a['cup_tickets'] == vip_daily_tickets(out['vip']['level']) > 0


def test_old_live_config_gets_tickets_and_titles_once(env):
    store, _, _ = env
    svc = Phase4Service(store); cfg = svc._global()['config']
    cfg.pop('cup_version'); cfg.pop('cup', None)
    cfg['billing_products'] = [x for x in cfg['billing_products'] if not x.get('cup_tickets')]
    cfg['cosmetics'] = [x for x in cfg['cosmetics'] if not x['id'].startswith('title_bogaz')]
    hub = svc.hub('p1')
    assert [x['cup_tickets'] for x in hub['billing_products'] if x.get('cup_tickets')] == [3, 10, 25]
    assert sum(x['id'].startswith('title_bogaz') for x in cfg['cosmetics']) == 2
    svc.update_config({'cup': {'enabled': False}})
    Cup(store).claim_daily('p1')
    assert Cup(store).view('p1')['enabled'] is False and Cup(store).claim_daily('p1')['code'] == 'cup_closed' and Cup(store).begin('p1')['code'] == 'cup_closed'


# ───────── Masa akışı ─────────
@pytest.fixture()
def client(monkeypatch):
    monkeypatch.setattr(G, 'QUICK_BOT_FILL_SECONDS', 2.0)
    monkeypatch.setitem(mod.DROP_CHANCE, 'match', 0)
    _isolate()
    with TestClient(app) as c:
        # Önceki koşudan diske kaydedilmiş bekleyen kupa masaları eşleşmeye karışmasın.
        for rid in list(G.ROOMS): G.ROOMS.pop(rid, None); G.ROOM_META.pop(rid, None)
        yield c
    _isolate()


def _body(p, **k): return {'player_id': p[0], 'account_token': p[1], **k}
def _cup(c, p): return c.post('/api/lobby/cup', json=_body(p))
def _tickets(p, n): mod.give_tickets(Cup(G.STORE)._acc(p[0])[0], n)


def _start(rid):
    until = time.time() + 8
    while not G.ROOMS[rid].state.started and time.time() < until: time.sleep(.1)
    assert G.ROOMS[rid].state.started


def _finish(rid, scores):
    st = G.ROOMS[rid].state
    st.total_scores = dict(enumerate(scores)); st.phase = 'finished'; st.match_finished = True
    G._settle_if_finished(rid)


def test_cup_table_from_ticket_to_next_stage(client):
    a, b, other = _player('kupa1'), _player('kupa2'), _player('kupa3')
    assert _cup(client, a).json()['detail'] == 'no_cup_ticket'
    assert client.get(f'/api/cup/{a[0]}').status_code == 401
    head = {'x-account-token': a[1]}
    assert client.post('/api/cup/daily', json={'player_id': a[0]}, headers=head).json()['count'] == 1
    _tickets(b, 1)
    ra, rb = _cup(client, a).json(), _cup(client, b).json()
    rid = ra['room_id']
    assert rb['room_id'] == rid and ra['state']['entry_fee'] == 0 and ra['state']['cup']['name'] == 'Çeyrek final'
    assert ra['state']['canak']['enabled'] is False
    # Kupa masası lobide görünmez, davetle/listeyle girilmez, hızlı oyun ona düşmez.
    assert rid not in {x['room_id'] for x in client.get('/api/lobby/rooms').json()['rooms']}
    assert client.post(f'/api/game/{rid}/join', json=_body(other)).json()['detail'] == 'cup_table'
    q = client.post('/api/lobby/quick', json=_body(other, entry_fee=5000)).json()
    assert q['room_id'] != rid
    _start(rid)
    assert _cup(client, a).json()['room_id'] == rid                     # yeniden basınca aynı masa
    chips = {p: G.STORE.get(p[0])['chips'] for p in (a, b)}
    scores = [300, 300, 300, 300]; scores[ra['seat']] = 10; scores[rb['seat']] = 400
    _finish(rid, scores); _finish(rid, scores)
    assert G.STORE.get(a[0])['chips'] == chips[a] + 50_000 and G.STORE.get(b[0])['chips'] == chips[b]
    assert G._state(rid, ra['seat'])['cup']['result']['next'] == 'Yarı final' and not G._state(rid, rb['seat'])['cup']['result']['passed']
    assert G.STORE.get(a[0])['stats']['games'] == 1                    # normal maç gibi istatistik işler
    act = client.post(f'/api/game/{rid}/action', json={'seat': ra['seat'], 'reconnect_token': ra['reconnect_token'], 'kind': 'rematch', 'payload': {}, 'request_id': 'r1'}).json()
    assert act['code'] == 'cup_table_finished'
    assert client.post(f'/api/game/{rid}/leave', json={'seat': ra['seat'], 'reconnect_token': ra['reconnect_token']}).json()['ok']
    nxt = _cup(client, a).json()                                       # ikinci tur yeni bilet istemez
    assert nxt['state']['cup']['stage'] == 1 and nxt['room_id'] != rid
    assert _cup(client, b).json()['detail'] == 'no_cup_ticket'


def test_leaving_a_running_cup_match_ends_the_run(client):
    a = _player('kupa4'); _tickets(a, 1)
    r = _cup(client, a).json(); rid = r['room_id']
    seat = {'seat': r['seat'], 'reconnect_token': r['reconnect_token']}
    assert client.post(f'/api/game/{rid}/leave', json=seat).json()['code'] == 'left_free'
    head = {'x-account-token': a[1]}
    v = client.get(f'/api/cup/{a[0]}', headers=head).json()
    assert v['run'] is None and v['tickets'] == 1                      # maç başlamadı: bilet geri geldi
    r = _cup(client, a).json(); rid = r['room_id']
    _start(rid)
    room = G.ROOMS[rid]; room.intro_until_ms = 0
    assert client.post(f'/api/game/{rid}/leave', json={'seat': r['seat'], 'reconnect_token': r['reconnect_token']}).json()['ok']
    assert Cup(G.STORE).view(a[0])['run'] is None and _cup(client, a).json()['detail'] == 'no_cup_ticket'


def test_four_players_start_at_once_and_other_table_blocks(client):
    ps = [_player(f'kupa5{i}') for i in range(5)]
    for p in ps: _tickets(p, 1)
    rooms = {_cup(client, p).json()['room_id'] for p in ps[:4]}
    assert len(rooms) == 1 and G.ROOMS[rooms.pop()].state.started
    q = client.post('/api/lobby/quick', json=_body(ps[4], entry_fee=5000)).json(); _start(q['room_id'])
    assert _cup(client, ps[4]).json()['detail'] == 'other_table_open'
    assert Cup(G.STORE).view(ps[4][0])['tickets'] == 1


def test_last_week_champion_carries_a_cup_at_the_table(client):
    a = _player('kupa6'); _tickets(a, 1)
    G.STORE._data['phase4'].setdefault('cup', {})['previous'] = {'ends_at': int(time.time()) - 60, 'rows': [{'id': a[0], 'name': 'x', 'rank': 1, 'titles': 1}]}
    r = _cup(client, a).json()
    assert r['state']['players'][r['seat']]['cup_champion'] is True
    G.STORE._data['phase4']['cup']['previous']['ends_at'] -= 8 * 86_400
    assert G._state(r['room_id'], r['seat'])['players'][r['seat']]['cup_champion'] is False


def test_nobody_hosts_a_cup_table(client):
    a, b = _player('kupa7'), _player('kupa8'); _tickets(a, 1); _tickets(b, 1)
    ra, rb = _cup(client, a).json(), _cup(client, b).json(); rid = ra['room_id']
    # Telefon masa sahibi görmez: bot çağırma, çıkarma ve koltuk menüsü açılmaz.
    assert ra['state']['owner_seat'] == -1 and rb['state']['owner_seat'] == -1
    me = {'seat': ra['seat'], 'reconnect_token': ra['reconnect_token']}
    free = next(s for s in range(4) if s not in (ra['seat'], rb['seat']))
    for body in ({'action': 'add_bot', 'target_seat': free, 'bot_level': 'easy'}, {'action': 'kick', 'target_seat': rb['seat']}, {'action': 'settings', 'rounds': 1}):
        out = client.post(f'/api/game/{rid}/manage', json={**me, **body})
        assert (out.status_code, out.json()['detail']) == (403, 'cup_table')
    out = client.post(f'/api/game/{rid}/sit', json={**me, 'to_seat': free})
    assert (out.status_code, out.json()['detail']) == (403, 'cup_table')
    assert G._human_count(rid) == 2 and G._bot_count(rid) == 0
    _start(rid)                                                        # boş koltuklar yine süre dolunca botla dolar
    # Normal hızlı oyunda düzen aynı kalır.
    c = _player('kupa9'); q = client.post('/api/lobby/quick', json=_body(c, entry_fee=5000)).json()
    assert q['state']['owner_seat'] == q['seat']
    assert client.post(f"/api/game/{q['room_id']}/manage", json={'seat': q['seat'], 'reconnect_token': q['reconnect_token'], 'action': 'add_bot', 'target_seat': (q['seat'] + 1) % 4}).json()['ok']


def test_cup_matches_get_longer_and_total_score_decides(client):
    a = _player('kupa10'); _tickets(a, 1)
    head = {'x-account-token': a[1]}
    assert [s['hands'] for s in client.get(f'/api/cup/{a[0]}', headers=head).json()['stages']] == [1, 2, 3]
    paid = {0: 50_000, 1: 150_000, 2: 750_000}
    for stage, hands in enumerate((1, 2, 3)):
        r = _cup(client, a).json(); rid, seat = r['room_id'], r['seat']
        assert r['state']['cup']['stage'] == stage and r['state']['max_rounds'] == hands
        _start(rid); room = G.ROOMS[rid]; before = G.STORE.get(a[0])['chips']
        for hand in range(1, hands + 1):
            st = room.state
            assert st.round_index == hand
            # İlk elleri kaybedip son elde toplamda birinci olur.
            last = hand == hands
            st.round_scores = {s: (0 if last else 90) if s == seat else (400 if last else 50) for s in range(4)}
            st.phase = 'finished'
            for s, v in st.round_scores.items(): st.total_scores[s] = st.total_scores.get(s, 0) + v
            st.match_finished = last
            G._settle_if_finished(rid)
            if not last:
                assert G.STORE.get(a[0])['chips'] == before                # el arasında ödül ve eleme yok
                assert not G._state(rid, seat)['cup']['result'] and Cup(G.STORE).view(a[0])['run']['stage'] == stage
                assert room.new_hand().ok
        res = G._state(rid, seat)['cup']['result']
        assert res['passed'] and res['rank'] == 1 and G.STORE.get(a[0])['chips'] == before + paid[stage]
        assert client.post(f'/api/game/{rid}/leave', json={'seat': seat, 'reconnect_token': r['reconnect_token']}).json()['ok']
    v = Cup(G.STORE).view(a[0])
    assert v['run'] is None and v['totals']['titles'] == 1


def test_leaving_between_hands_eliminates(client):
    a = _player('kupa11'); _tickets(a, 1)
    c = Cup(G.STORE); c.begin(a[0]); c._acc(a[0])[1]['run'].update(stage=1)
    r = _cup(client, a).json(); rid = r['room_id']; _start(rid)
    room = G.ROOMS[rid]; room.intro_until_ms = 0; room.state.phase = 'finished'
    assert client.post(f'/api/game/{rid}/leave', json={'seat': r['seat'], 'reconnect_token': r['reconnect_token']}).json()['ok']
    v = c.view(a[0]); assert v['run'] is None and v['last']['passed'] is False


def test_every_cup_stage_fills_with_hard_bots(client):
    for stage in range(3):
        a = _player(f'kupa12{stage}'); _tickets(a, 1)
        c = Cup(G.STORE); c.begin(a[0]); c._acc(a[0])[1]['run'].update(stage=stage)
        r = _cup(client, a).json(); _start(r['room_id'])
        bots = [p for p in G.ROOMS[r['room_id']].state.players.values() if p.bot]
        assert len(bots) == 3 and {p.bot_level for p in bots} == {'hard'}
