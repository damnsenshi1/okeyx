"""Aşama 1 (1.1.30): özel masada "Otomatik başlat" herkes hazır olunca maçı
başlatır; gerçek ayar değişikliğinde "Masa ayarları değişti" sayacı bir artar."""
from app.api import game as G
from app.services.account_store import STORE
from app.services.game_runtime import new_room


def _private_room(pids, chips=1_000_000):
    r = new_room(variant='non_fold', entry_fee=1000, max_rounds=1, room_name='oto', waiting=True)
    rid = r.state.room_id
    m = G._ensure_meta(rid)
    m['legacy'] = False
    m['quick_match'] = False
    m['owner_seat'] = 0
    for seat, pid in enumerate(pids):
        STORE.ensure(pid, pid, None, None, is_guest=False)
        STORE.sync_local_wallet(pid, chips, 0)
        G._bind_human(rid, seat, pid, pid)
    return r, rid, m


def test_auto_start_needs_flag_and_all_ready():
    r, rid, m = _private_room(['oa0', 'oa1', 'oa2', 'oa3'])
    m['ready_seats'] = {1, 2, 3}
    assert not G._try_auto_start(rid)          # bayrak kapalı: kurucu başlatır
    assert r.state.phase == 'waiting'
    m['auto_rematch'] = True
    m['ready_seats'] = {1, 2}
    assert not G._try_auto_start(rid)          # biri hazır değil
    assert r.state.phase == 'waiting'
    m['ready_seats'] = {1, 2, 3}
    assert G._try_auto_start(rid)              # herkes hazır: başlar
    assert r.state.started


def test_auto_start_skips_empty_seat_and_broke_player():
    r, rid, m = _private_room(['ob0', 'ob1', 'ob2'])
    m['auto_rematch'] = True
    m['ready_seats'] = {1, 2}
    assert not G._try_auto_start(rid)          # 4. koltuk boş
    r2, rid2, m2 = _private_room(['oc0', 'oc1', 'oc2', 'oc3'])
    STORE.sync_local_wallet('oc2', 10, 0)      # bakiyesi yetmiyor
    m2['auto_rematch'] = True
    m2['ready_seats'] = {1, 2, 3}
    assert not G._try_auto_start(rid2)
    assert r2.state.phase == 'waiting' and not m2.get('economy_charged')


def test_settings_rev_only_on_real_change():
    r, rid, m = _private_room(['od0', 'od1'])
    before = G._settings_fingerprint(r, m)
    assert G._settings_fingerprint(r, m) == before
    r.state.turn_seconds = int(r.state.turn_seconds) + 5
    assert G._settings_fingerprint(r, m) != before
    st = G._state(rid, 0)
    assert st['settings_rev'] == 0
