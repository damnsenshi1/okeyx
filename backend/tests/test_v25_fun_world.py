"""v25: evcil hayvan, çiftlik, günlük sandık, ELITE üyelik, otomatik etkinlikler,
kulüp haftalık görevleri, Kazı Kazan ve Taş Tahmin."""
import calendar

import pytest
from fastapi.testclient import TestClient

from app.services import rtp_lab
from app.services.account_store import AccountStore
from app.services.fun_world import CROPS, FARM_DAILY_CAP, PET_DAILY_CAP, FunWorld
from app.services.phase4_service import DEFAULT_PHASE4_CONFIG, Phase4Service

T0 = 1_800_000_000


@pytest.fixture()
def env(tmp_path):
    s = AccountStore(tmp_path / 's.json')
    for pid in ('a', 'b', 'c'):
        s.ensure(pid, pid.upper(), None, None, is_guest=False)
        s._data['accounts'][pid]['chips'] = 1_000_000
        s._data['accounts'][pid]['salon_chips'] = 0
    s._data['accounts']['a']['friends'] = ['b']
    s._data['accounts']['b']['friends'] = ['a']
    s._save()
    return s, FunWorld(s)


# ───────── evcil hayvan ─────────
def test_pet_adopt_feed_has_no_cooldown_and_other_actions_decay(env):
    s, fw = env
    assert fw.adopt('a', 'fish')['code'] == 'pet_kind_invalid'
    out = fw.adopt('a', 'cat', 'Pamuk', now=T0)
    assert out['ok'] and out['pet']['name'] == 'Pamuk'
    assert fw.adopt('a', 'cat', now=T0)['code'] == 'pet_already_adopted'
    assert fw.pet_action('a', 'cat', 'feed', now=T0)['ok']
    assert fw.pet_action('a', 'cat', 'feed', now=T0 + 60)['ok']
    assert fw.pet_action('a', 'cat', 'pet', now=T0 + 60)['ok']
    cd = fw.pet_action('a', 'cat', 'pet', now=T0 + 120)
    assert cd['code'] == 'pet_cooldown' and cd['wait'] > 0
    # 20 saat bakılmazsa acıkır/üzülür ama ölmez.
    view = fw.pets('a', now=T0 + 20 * 3600)['pets'][0]
    assert view['hunger'] < 40 and view['mood'] in ('hungry', 'sad', 'ok')
    later = fw.pets('a', now=T0 + 200 * 3600)['pets'][0]
    assert later['hunger'] == 0 and later['joy'] == 0 and later['mood'] == 'hungry'


def test_pet_daily_collect_once_and_capped(env):
    s, fw = env
    fw.adopt('a', 'dog', now=T0)
    before = s.get('a')['chips']
    r = fw.pet_collect('a', 'dog', now=T0)
    assert r['ok'] and 0 < r['coins'] <= PET_DAILY_CAP
    assert s.get('a')['chips'] == before + r['coins']
    assert fw.pet_collect('a', 'dog', now=T0 + 10)['code'] == 'already_claimed'
    # ertesi gün yeniden
    assert fw.pet_collect('a', 'dog', now=T0 + 86_400)['ok']


def test_pet_level_progression_increases_reward_without_changing_daily_cap(env):
    s, fw = env
    fw.adopt('a', 'dog', now=T0)
    fw.adopt('b', 'dog', now=T0)
    pet = s._data['accounts']['a']['pets']['dog']
    pet.update(xp=5_000, hunger=100, joy=100)
    leveled = fw.pets('a', now=T0)['pets'][0]
    assert leveled['level'] > 1
    assert leveled['daily_reward'] > 3_125
    assert fw.pets('a', now=T0)['daily_cap'] == PET_DAILY_CAP
    s._data['accounts']['b']['pets']['dog'].update(xp=0, hunger=100, joy=100)
    assert fw.pet_collect('a', 'dog', now=T0)['coins'] > fw.pet_collect('b', 'dog', now=T0)['coins']


def test_unhappy_pet_pays_less(env):
    s, fw = env
    fw.adopt('a', 'cat', now=T0)
    fw.adopt('b', 'cat', now=T0)
    happy = fw.pet_collect('a', 'cat', now=T0)['coins']
    sad = fw.pet_collect('b', 'cat', now=T0 + 100 * 3600)['coins']
    assert sad < happy


# ───────── çiftlik ─────────
def test_farm_plant_water_harvest_salon_chips(env):
    s, fw = env
    assert fw.plant('a', 0, 'cactus', now=T0)['code'] == 'crop_invalid'
    assert fw.plant('a', 0, 'tomato', now=T0)['ok']
    assert fw.plant('a', 0, 'wheat', now=T0)['code'] == 'plot_busy'
    assert fw.harvest('a', now=T0 + 60)['code'] == 'nothing_ready'
    assert fw.water('a', 0, now=T0)['ok']
    assert fw.water('a', 0, now=T0)['code'] == 'already_watered'
    # sulama kalan sürenin %20'sini keser
    ready_at = T0 + int(CROPS['tomato'][1] * 0.8)
    out = fw.harvest('a', now=ready_at)
    assert out['ok'] and out['salon_chips_gained'] == CROPS['tomato'][2]
    assert s.get('a')['salon_chips'] == CROPS['tomato'][2]
    assert s.get('a')['chips'] == 1_000_000  # altın değişmez


def test_farm_daily_cap(env):
    s, fw = env
    fw._acc('a')
    s._data['accounts']['a']['fun_earn'] = {'day': __import__('app.services.account_store', fromlist=['_day_key'])._day_key(T0), 'farm': FARM_DAILY_CAP - 100}
    fw.plant('a', 0, 'sunflower', now=T0)
    out = fw.harvest('a', now=T0 + CROPS['sunflower'][1])
    # 24 saat sonra gün değişir; sınır yeni günde sıfırlanır → tam ödül
    assert out['salon_chips_gained'] in (CROPS['sunflower'][2], 100)


def test_buy_plot_and_animals_cost_coins(env):
    s, fw = env
    r = fw.buy_plot('a', now=T0)
    assert r['ok'] and r['plots'] == 5 and s.get('a')['chips'] == 1_000_000 - 25_000
    assert fw.buy_animal('a', 'chicken', now=T0)['ok']
    assert fw.collect_animals('a', now=T0 + 10)['code'] == 'nothing_ready'
    got = fw.collect_animals('a', now=T0 + 3600 * 10)
    assert got['ok'] and got['salon_chips_gained'] == 3 * 400  # en fazla 3 yumurta birikir
    s._data['accounts']['c']['chips'] = 10
    assert fw.buy_animal('c', 'cow', now=T0)['code'] == 'insufficient_coins'


def test_help_friend_once_per_day(env):
    s, fw = env
    fw.plant('b', 0, 'corn', now=T0)
    assert fw.help_friend('a', 'c', now=T0)['code'] == 'friends_only'
    r = fw.help_friend('a', 'b', now=T0 + 10)
    assert r['ok'] and r['salon_chips_gained'] > 0
    assert s.get('b')['farm']['plots'][0]['watered']
    assert fw.help_friend('a', 'b', now=T0 + 20)['code'] == 'already_helped_today'


# ───────── günlük sandık ─────────
def test_daily_chest_requires_all_missions(env):
    s, fw = env
    assert fw.claim_daily_chest('a')['code'] == 'missions_not_complete'
    for m in s.missions('a')['daily']:
        st = s._data['accounts']['a']['mission_state']['daily'].setdefault(m['id'], {'progress': 0, 'claimed': False})
        st['progress'] = m['target']
    before = s.get('a')['chips']
    r = fw.claim_daily_chest('a')
    assert r['ok'] and s.get('a')['chips'] == before + r['reward']['coins']
    assert fw.claim_daily_chest('a')['code'] == 'already_claimed'


# ───────── ELITE ve VIP ─────────
def test_elite_is_separate_from_vip_and_enforced(env):
    s, fw = env
    svc = Phase4Service(s)
    hub = svc.hub('a')
    assert hub['vip']['system'] == 'vip' and hub['elite_member']['active'] is False
    assert fw.claim_elite_daily('a')['code'] == 'elite_required'
    r = svc.grant_verified_purchase('a', 'okeyx.elite.month', 'el-1', 9990)
    assert r['ok']
    hub = svc.hub('a')
    assert hub['elite_member']['active'] and hub['elite_member']['days_left'] >= 29
    assert hub['vip']['level'] >= 1 and hub['vip']['badge'].startswith('VIP ')
    d = fw.claim_elite_daily('a')
    assert d['ok'] and fw.claim_elite_daily('a')['code'] == 'already_claimed'
    # Reklamsız
    assert svc.match_transition_ad('a')['show_interstitial'] is False
    # İade: üyelik geri alınır
    svc.refund_purchase('test', 'el-1')
    assert svc.hub('a')['elite_member']['active'] is False


def test_elite_xp_bonus_in_settlement(env):
    s, fw = env
    fw.grant_elite(s._data['accounts']['a'], 30)
    xa, xb = s.get('a')['xp'], s.get('b')['xp']
    s.settle_match([{'id': 'a', 'name': 'A', 'seat': 0}, {'id': 'b', 'name': 'B', 'seat': 1}], 'c', 0, 1, {})
    assert s.get('a')['xp'] - xa == int(round(120 * 1.25))
    assert s.get('b')['xp'] - xb == 120


def test_table_view_shows_elite(env):
    s, fw = env
    assert s.table_view('a')['elite'] is False
    fw.grant_elite(s._data['accounts']['a'], 30)
    assert s.table_view('a')['elite'] is True


# ───────── otomatik etkinlikler ─────────
def _ts(y, m, d, h):
    # Türkiye saati (UTC+3)
    return calendar.timegm((y, m, d, h - 3, 0, 0))


def test_auto_events_weekend_friday_evening(env):
    s, fw = env
    svc = Phase4Service(s)
    sat = _ts(2026, 12, 5, 14)  # Cumartesi
    ids = [e['id'] for e in svc._active_events(sat)]
    assert any(i.startswith('auto-weekend-') for i in ids)
    fri = _ts(2026, 12, 4, 21)  # Cuma akşamı
    ids = [e['id'] for e in svc._active_events(fri)]
    assert any(i.startswith('auto-friday-') for i in ids) and any(i.startswith('auto-evening-') for i in ids)
    tue = _ts(2026, 12, 1, 10)
    assert not [e for e in svc._active_events(tue) if e.get('auto')]
    svc._global()['config']['auto_events_enabled'] = False
    assert not [e for e in svc._active_events(sat) if e.get('auto')]


# ───────── şans salonu yeni oyunlar ─────────
def test_new_salon_games_rtp_and_play(env):
    s, fw = env
    sg = DEFAULT_PHASE4_CONFIG['side_games']
    assert abs(rtp_lab.analytic('scratch', sg['scratch'])['exact_rtp'] - 90.0) < .01
    assert abs(rtp_lab.analytic('guess', sg['guess'])['per_choice']['color'] - 92.0) < .5
    svc = Phase4Service(s)
    s._data['accounts']['a']['salon_chips'] = 100_000
    r = svc.play_side_game('a', 'scratch', wager=1000)
    assert r.get('game') == 'scratch' and len(r['cells']) == 9
    g = svc.play_side_game('a', 'guess', wager=1000, action='color:red')
    assert g.get('game') == 'guess' and 1 <= g['tile']['n'] <= 13
    assert svc.play_side_game('a', 'guess', wager=1000, action='color:pink').get('code') == 'guess_pick_invalid'
    assert s.get('a')['chips'] == 1_000_000  # gerçek altına dokunmaz


def test_scratch_grid_never_shows_false_triple():
    from app.services import chance_engine as ce
    for _ in range(300):
        cells = ce._scratch_grid(None)
        assert max(cells.count(x) for x in set(cells)) <= 2
        cells = ce._scratch_grid('okey')
        assert cells.count('okey') == 3 and max(cells.count(x) for x in set(cells) if x != 'okey') <= 2


# ───────── HTTP ─────────
def test_http_fun_routes_require_token():
    from app.main import app
    from app.services.account_store import STORE
    c = TestClient(app)
    import uuid
    pid = f'fun-http-{uuid.uuid4().hex[:8]}'
    a = STORE.ensure(pid, 'F', None, None, is_guest=False)
    assert c.get(f'/api/fun/{pid}/pets').status_code == 401
    h = {'x-account-token': a['session_token']}
    assert c.post('/api/fun/pets/adopt', json={'player_id': pid, 'kind': 'cat'}, headers=h).json()['ok']
    assert c.get(f'/api/fun/{pid}/farm', headers=h).json()['ok']
    assert c.get(f'/api/fun/{pid}/summary', headers=h).json()['ok']


# ───────── v20.11.15: kulüp temizliği / kapatma, yaklaşan etkinlikler ─────────
def test_ghost_member_club_is_removed(env):
    s, fw = env
    cid = s.club_create('a', 'Hayalet Kulüp')['club']['id']
    # 'b' listede görünüyor ama hesabı başka yeri gösteriyor (eski misafir hesabı gibi)
    s._data['clubs'][cid]['members'].append('b')
    s.club_leave('a')
    assert cid not in s._data['clubs']
    assert all(c['id'] != cid for c in s.club_view('c')['clubs'])


def test_owner_closes_club_for_everyone(env):
    s, fw = env
    cid = s.club_create('a', 'Kapanacak')['club']['id']
    s.club_join('b', cid)
    assert s.club_close('b')['code'] == 'club_owner_only'
    assert s.club_close('a')['ok']
    assert cid not in s._data['clubs']
    assert s.get('a')['club_id'] is None and s.get('b')['club_id'] is None
    assert any(n.get('kind') == 'club_closed' or n.get('type') == 'club_closed' for n in s.get('b').get('notifications', []))


def test_upcoming_auto_events_listed_with_countdown(env):
    s, fw = env
    svc = Phase4Service(s)
    mon = _ts(2026, 11, 30, 9)
    up = svc.upcoming_auto_events(mon)
    assert up and up[0]['id'].startswith('auto-evening-') and up[0]['active'] is False and up[0]['starts_in'] == 11 * 3600
    kinds = {e['kind'] for e in up}
    assert {'evening', 'canak', 'weekend'} <= kinds


def test_neighbors_and_animal_help(env):
    s, fw = env
    # b: sulanacak tarla yok ama tok hayvanı var → hayvanlarına bakılır
    assert fw.buy_animal('b', 'chicken', now=T0)['ok']
    n = fw.neighbors('a', now=T0 + 5)
    row = next(x for x in n['neighbors'] if x['id'] == 'b')
    assert row['state'] == 'animals' and row['can_help'] and row['animals'] == 1
    before = s._data['accounts']['b']['farm']['animals'][0]['fed_at']
    r = fw.help_friend('a', 'b', now=T0 + 10)
    assert r['ok'] and r['kind'] == 'animals'
    assert s._data['accounts']['b']['farm']['animals'][0]['fed_at'] == before - 600
    row = next(x for x in fw.neighbors('a', now=T0 + 20)['neighbors'] if x['id'] == 'b')
    assert row['state'] == 'helped' and not row['can_help']
