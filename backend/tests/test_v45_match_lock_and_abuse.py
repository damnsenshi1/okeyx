"""v45: maç kilidi (turbo'da yoktan altın açığı), aynı cihaz aynı masa engeli,
tek parça hesaplaşma ve şüpheli ikili raporu."""
import pytest

from app.api import game as G
from app.api.game import ROOMS, _settle_if_finished
from app.services import chance_engine
from app.services.account_store import AccountStore, spendable_chips
from app.services.game_runtime import Room


@pytest.fixture()
def store(tmp_path, monkeypatch):
    s = AccountStore(tmp_path / 's.json')
    for pid in ('a', 'b', 'c', 'd'):
        s.ensure(pid, pid, None, None, is_guest=False)
        s._data['accounts'][pid]['chips'] = 100_000
    s._data['accounts']['a']['friends'] = ['d']
    s._data['accounts']['d']['friends'] = ['a']
    s._save()
    monkeypatch.setattr(G, 'STORE', s)
    return s


def _room(rid, pids, scores, fee=1000, turbo=False):
    r = Room(seed=3, random_starter=False)
    r.state.entry_fee = fee
    r.state.turbo = turbo
    r.state.total_scores = scores
    r.state.round_breakdown = {s: {'remaining_points': 0} for s in range(4)}
    ROOMS[rid] = r
    m = G._ensure_meta(rid)
    m['player_ids'] = dict(pids)
    for seat in pids:
        r.state.players[seat].bot = False
    return r, m


def test_turbo_loser_cannot_drain_chips_midmatch(store):
    rid = 'lock-turbo'
    r, m = _room(rid, {0: 'a', 1: 'b', 2: 'c', 3: 'd'}, {0: -101, 1: 20, 2: 30, 3: 40}, fee=5000, turbo=True)
    ok, _ = G._charge_entries(rid)
    assert ok
    # 10 × 5000 kilitli: d maç ortasında altınını arkadaşına boşaltamaz.
    assert spendable_chips(store.get('d')) == 50_000
    out = store.transfer_coins('d', 'a', 90_000)
    assert out['code'] == 'chips_locked_in_match'
    assert store.transfer_coins('d', 'a', 50_000)['ok'] is True
    assert store.get('d')['chips'] == 50_000
    # Kilitli kısım yan oyunlarda / mağazada da harcanamaz.
    with pytest.raises(ValueError):
        chance_engine.charge(store.get('d'), 1)
    assert store.debit('d', 1) is False
    # Maç bitti: kaybeden tam tahsil edilir, kilit kalkar.
    r.state.match_finished = True
    _settle_if_finished(rid)
    st = m['settlement']
    assert st.get('shortfall', 0) == 0, st
    assert not (store.get('d').get('match_locks') or {})
    assert spendable_chips(store.get('d')) == store.get('d')['chips']


def test_lock_released_when_start_fails(store):
    rid = 'lock-fail'
    _room(rid, {0: 'a', 1: 'b', 2: 'c', 3: 'd'}, {})
    assert G._charge_entries(rid)[0]
    assert spendable_chips(store.get('a')) < store.get('a')['chips']
    G._release_match_locks(rid)
    assert spendable_chips(store.get('a')) == store.get('a')['chips']


def test_lock_expires_by_itself(store):
    store.lock_match_chips('a', 'old', 90_000)
    store._data['accounts']['a']['match_locks']['old']['until'] = 1
    assert spendable_chips(store.get('a')) == 100_000


def test_same_device_accounts_cannot_share_table(store):
    store.track_device('a', 'dev-1')
    store.track_device('d', 'dev-1')
    store.track_device('b', 'dev-2')
    m = {'player_ids': {0: 'a'}}
    assert G._same_device_at_table(m, 'd') is True
    assert G._same_device_at_table(m, 'b') is False
    assert G._same_device_at_table(m, 'a') is False  # kendisi


def test_settlement_holds_store_lock_for_whole_money_move(store, monkeypatch):
    """Kalıcı kayıt fotoğrafı (aynı kilidi alır) düşme ile ödeme arasına giremez."""
    rid = 'atomic'
    r, m = _room(rid, {0: 'a', 1: 'b', 2: 'c', 3: 'd'}, {0: -101, 1: 20, 2: 30, 3: 40})
    r.state.match_finished = True
    seen = []
    real_credit = store.credit

    def credit(*a, **k):
        # RLock sahibi bu iş parçacığı olmalı (hesaplaşma kilidi tutuyor).
        seen.append(store._lock._is_owned())
        return real_credit(*a, **k)

    monkeypatch.setattr(store, 'credit', credit)
    real_debit = store.debit_upto

    def debit_upto(*a, **k):
        seen.append(store._lock._is_owned())
        return real_debit(*a, **k)

    monkeypatch.setattr(store, 'debit_upto', debit_upto)
    _settle_if_finished(rid)
    assert seen and all(seen)


def test_one_sided_pair_shows_up_for_staff(store):
    for _ in range(8):
        store.record_pair_results([{'pid': 'a', 'delta': 3000, 'rank': 1}, {'pid': 'd', 'delta': -1000, 'rank': 4},
                                   {'pid': 'b', 'delta': -1000, 'rank': 2}])
    pairs = store.suspicious_pairs()
    top = [p for p in pairs if {p['gainer'], p['loser']} == {'a', 'd'}]
    assert top and top[0]['gainer'] == 'a' and top[0]['matches'] == 8 and top[0]['one_sided_pct'] == 100
    # Az maçlı ikili listelenmez.
    store.record_pair_results([{'pid': 'c', 'delta': 10, 'rank': 1}, {'pid': 'b', 'delta': -10, 'rank': 2}])
    assert not [p for p in store.suspicious_pairs() if 'c' in (p['gainer'], p['loser'])]


# ───────── Play Integrity (yumuşak mod) ─────────
def test_integrity_nonce_single_use_and_bound_to_player():
    from app.services import play_integrity as PI
    n = PI.issue_nonce('a')
    assert PI.take_nonce(n, 'b') is False  # başka oyuncu kullanamaz (ve nonce yanar)
    n = PI.issue_nonce('a')
    assert PI.take_nonce(n, 'a') is True
    assert PI.take_nonce(n, 'a') is False  # ikinci kez kullanılamaz


def test_integrity_summary_flags_without_blocking(store):
    from app.services import play_integrity as PI
    good = {'requestDetails': {'nonce': 'n1', 'requestPackageName': 'com.senshilabs.okeyx_mobile'},
            'appIntegrity': {'appRecognitionVerdict': 'UNRECOGNIZED_VERSION', 'packageName': 'com.senshilabs.okeyx_mobile'},
            'deviceIntegrity': {'deviceRecognitionVerdict': ['MEETS_DEVICE_INTEGRITY']}}
    v = PI.summarize(good, 'com.senshilabs.okeyx_mobile', 'n1')
    assert v['ok'] is True  # GitHub APK'sı (UNRECOGNIZED) tek başına hile sayılmaz
    bad = {'requestDetails': {'nonce': 'n1', 'requestPackageName': 'com.senshilabs.okeyx_mobile'},
           'deviceIntegrity': {'deviceRecognitionVerdict': []}}
    v = PI.summarize(bad, 'com.senshilabs.okeyx_mobile', 'n1')
    assert 'integrity_device_failed' in v['flags']
    store.record_integrity('a', v)
    assert 'integrity_device_failed' in store.get('a')['security']['risk_flags']
    assert [r['id'] for r in store.integrity_flagged()] == ['a']
    store.record_integrity('a', PI.summarize(good, 'com.senshilabs.okeyx_mobile', 'n1'))
    assert 'integrity_device_failed' not in store.get('a')['security']['risk_flags']


def test_staff_can_target_player_by_visible_id_or_name(tmp_path):
    from app.services.community import Community
    s = AccountStore(tmp_path / 'c.json')
    s.ensure('owner-x', 'senshi', None, None, is_guest=False)
    s.ensure('u-1', 'Ahmet', None, None, is_guest=False)
    c = Community(s)
    pub = s.get('u-1')['public_id']
    assert c.resolve_player('u-1') == 'u-1'
    assert c.resolve_player(str(pub)) == 'u-1'
    assert c.resolve_player('#' + str(pub).lstrip('#')) == 'u-1'
    assert c.resolve_player(' ahmet ') == 'u-1'
    assert c.resolve_player('yok-boyle') == 'yok-boyle'
