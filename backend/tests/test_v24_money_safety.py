"""v24: kapanış kilidi + bakiye/ödül/hesaplaşma/satın alma veri güvenliği."""
import threading

import pytest

from app.api import game as G
from app.api.game import ROOMS, ROOM_META, _settle_if_finished
from app.services.account_store import AccountStore
from app.services.game_runtime import Room
from app.services.phase4_service import Phase4Service
from app.services.runtime_persistence import RemoteMirror


# ───────── kapanış kilidi ─────────
class _KV:
    def __init__(self):
        self.rows = []

    def upsert(self, row):
        self.rows.append(row)


def test_push_now_never_releases_unowned_lock(tmp_path):
    p = tmp_path / 'r.bin'
    p.write_bytes(b'x' * 10)
    m = RemoteMirror(_KV())
    assert m.push_now(str(p)) is True
    # Kilit serbest kalmalı; arka plan yazımı hâlâ çalışabilmeli.
    assert m._busy.acquire(blocking=False)
    m._busy.release()


def test_push_now_waits_for_background_push(tmp_path):
    p = tmp_path / 'r.bin'
    p.write_bytes(b'y' * 10)
    m = RemoteMirror(_KV())
    m._busy.acquire()  # arka plan yazımı sürüyor gibi
    threading.Timer(0.2, m._busy.release).start()
    assert m.push_now(str(p), wait=3.0) is True
    assert len(m.kv.rows) == 1


def test_shutdown_flush_uses_push_now(monkeypatch):
    calls = []

    class FakeMirror:
        def push_now(self, path):
            calls.append(path)
            return True

        def _push(self, path):  # eski hatalı yol; çağrılmamalı
            raise RuntimeError('release unlocked lock')

    monkeypatch.setattr(G, '_mirror', lambda: FakeMirror())
    G.flush_runtime_on_shutdown()
    assert calls


# ───────── hesap deposu ─────────
@pytest.fixture()
def store(tmp_path):
    s = AccountStore(tmp_path / 's.json')
    for pid in ('a', 'b', 'c', 'd'):
        s.ensure(pid, pid, None, None, is_guest=False)
        s._data['accounts'][pid]['chips'] = 10_000
    s._data['accounts']['a']['friends'] = ['b']
    s._data['accounts']['b']['friends'] = ['a']
    s._save()
    return s


def test_debit_never_negative(store):
    assert store.debit('a', 20_000) is False
    assert store.get('a')['chips'] == 10_000
    assert store.debit('a', -500) is True  # negatif tutar 0 sayılır, para doğmaz
    assert store.get('a')['chips'] == 10_000


def test_debit_upto_caps_at_balance(store):
    assert store.debit_upto('a', 25_000) == 10_000
    assert store.get('a')['chips'] == 0
    assert store.debit_upto('a', 5) == 0


def test_claim_once_is_persistent(store, tmp_path):
    assert store.claim_once('match_settlement', 'k1') is True
    assert store.claim_once('match_settlement', 'k1') is False
    again = AccountStore(tmp_path / 's.json')
    assert again.claim_once('match_settlement', 'k1') is False


def test_concurrent_transfers_cannot_overspend(store):
    results = []

    def go():
        results.append(store.transfer_coins('a', 'b', 6_000))

    ts = [threading.Thread(target=go) for _ in range(6)]
    [t.start() for t in ts]
    [t.join() for t in ts]
    assert sum(1 for r in results if r.get('ok')) == 1
    assert store.get('a')['chips'] == 4_000
    assert store.get('b')['chips'] == 16_000


def test_transfer_rejects_client_tricks(store):
    assert store.transfer_coins('a', 'a', 5_000)['code'] == 'cannot_transfer_self'
    assert store.transfer_coins('a', 'b', -5_000)['code'] == 'transfer_minimum'
    assert store.transfer_coins('a', 'c', 5_000)['code'] == 'friends_only'


def test_daily_and_mission_claim_once(store):
    first = store.claim_daily('a')
    assert first['ok']
    assert store.claim_daily('a')['code'] == 'already_claimed'


def test_gift_request_id_is_idempotent(store):
    r1 = store.send_gift('a', 'b', next(iter(__import__('app.services.account_store', fromlist=['GIFT_CATALOG']).GIFT_CATALOG)), 'req-1', notify=False)
    assert r1['ok']
    n = len(store.get('b')['gifts_received'])
    r2 = store.send_gift('a', 'b', r1['gift']['gift_type'], 'req-1', notify=False)
    assert r2['ok'] and len(store.get('b')['gifts_received']) == n


# ───────── satın alma / ödül ─────────
def test_purchase_receipt_reuse_and_concurrent_buy(store):
    svc = Phase4Service(store)
    sku = next(x['sku'] for x in svc._global()['config']['billing_products'] if not x.get('first_purchase'))
    before = store.get('a')['chips']
    r1 = svc.grant_verified_purchase('a', sku, 'rcpt-1', 1000)
    assert r1['ok']
    mid = store.get('a')['chips']
    r2 = svc.grant_verified_purchase('a', sku, 'rcpt-1', 1000)
    assert r2['code'] == 'already_processed'
    assert store.get('a')['chips'] == mid >= before
    # Aynı fiş başka hesaba aktarılamaz.
    r3 = svc.grant_verified_purchase('b', sku, 'rcpt-1', 1000)
    assert r3['code'] == 'already_processed'
    assert store.get('b')['chips'] == 10_000


def test_concurrent_cosmetic_buy_charges_once(store):
    svc = Phase4Service(store)
    item = next(x for x in svc._global()['config']['cosmetics'] if int(x.get('price', 0) or 0) > 0 and x.get('currency', 'coins') == 'coins')
    store._data['accounts']['a']['chips'] = int(item['price']) * 3
    store._data['accounts']['a']['inventory'] = [i for i in store._data['accounts']['a'].get('inventory', []) if i != item['id']]
    item['archived'] = False
    item['on_sale'] = True
    out = []
    ts = [threading.Thread(target=lambda: out.append(svc.buy_cosmetic('a', item['id']))) for _ in range(5)]
    [t.start() for t in ts]
    [t.join() for t in ts]
    paid = [r for r in out if r.get('ok') and not r.get('already_owned')]
    assert len(paid) <= 1
    spent = int(item['price']) * 3 - store.get('a')['chips']
    assert spent >= 0
    assert store.get('a')['inventory'].count(item['id']) <= 1
    if paid:
        assert spent == int(paid[0]['wallet']['coins'] and int(item['price']) * 3 - paid[0]['wallet']['coins'])


def test_ad_token_single_use(store, monkeypatch):
    from app.core import config as C
    svc = Phase4Service(store)
    tok = svc.start_ad_session('a', 'coins')['token']
    assert svc.claim_ad_reward('a', tok)['code'] == 'ad_not_verified_yet'
    assert svc.mark_ad_ssv(tok, 'tx-single', user_id='a')['ok']
    assert svc.claim_ad_reward('a', tok)['ok']
    assert svc.claim_ad_reward('a', tok)['code'] == 'ad_session_used'
    assert svc.claim_ad_reward('b', tok)['code'] == 'ad_session_invalid'


# ───────── maç hesaplaşması ─────────
def _room(rid, pids, scores, fee=1000):
    r = Room(seed=3, random_starter=False)
    r.state.entry_fee = fee
    r.state.match_finished = True
    r.state.total_scores = scores
    r.state.round_breakdown = {s: {'remaining_points': 0} for s in range(4)}
    ROOMS[rid] = r
    m = G._ensure_meta(rid)
    m['player_ids'] = dict(pids)
    return r, m


def _use_store(monkeypatch, store):
    monkeypatch.setattr(G, 'STORE', store)


def test_settlement_is_paid_once_even_after_restart(store, monkeypatch):
    _use_store(monkeypatch, store)
    rid = 'safe-once'
    r, m = _room(rid, {0: 'a', 1: 'b', 2: 'c', 3: 'd'}, {0: -101, 1: 20, 2: 30, 3: 40})
    _settle_if_finished(rid)
    after = {p: store.get(p)['chips'] for p in 'abcd'}
    # Yeniden başlatma: eski görüntü settled=False ile geri gelir.
    m['settled'] = False
    _settle_if_finished(rid)
    assert {p: store.get(p)['chips'] for p in 'abcd'} == after
    assert after['b'] == after['c'] == after['d'] == 9_000
    assert after['a'] > 10_000


def test_settlement_never_creates_money_when_loser_spent_midgame(store, monkeypatch):
    _use_store(monkeypatch, store)
    store._data['accounts']['d']['chips'] = 300  # maç ortasında harcadı
    total_before = sum(store.get(p)['chips'] for p in 'abcd')
    rid = 'safe-short'
    _room(rid, {0: 'a', 1: 'b', 2: 'c', 3: 'd'}, {0: -101, 1: 20, 2: 30, 3: 40})
    _settle_if_finished(rid)
    st = ROOM_META[rid]['settlement']
    assert st.get('rankings'), st  # hesaplaşma kilitlenmedi
    total_after = sum(store.get(p)['chips'] for p in 'abcd')
    assert total_after <= total_before  # yoktan para yok (komisyon kasaya)
    assert store.get('d')['chips'] == 0
    assert st['shortfall'] == 700
    assert all(store.get(p)['chips'] >= 0 for p in 'abcd')


def test_rematch_settles_again_with_new_key(store, monkeypatch):
    _use_store(monkeypatch, store)
    rid = 'safe-rematch'
    r, m = _room(rid, {0: 'a', 1: 'b', 2: 'c', 3: 'd'}, {0: -101, 1: 20, 2: 30, 3: 40})
    _settle_if_finished(rid)
    m['match_seq'] = 1
    m['settled'] = False
    _settle_if_finished(rid)
    assert store.get('b')['chips'] == 8_000


# ───────── mağaza temizliği + yeni hediyeler ─────────
def test_store_cleanup_hides_useless_items_but_keeps_inventory(store):
    store._data['accounts']['a'].setdefault('inventory', []).append('avatar_fox')
    svc = Phase4Service(store)
    for_sale = {c['id'] for c in svc.hub('b')['cosmetics'] if not c['owned']}
    assert not any(i.startswith(('avatar_', 'emoji_')) for i in for_sale)
    # 20.11.24: unvanlar artık sohbette/profilde göründüğü için yeniden satışta.
    assert any(i.startswith('title_') for i in for_sale)
    assert svc.buy_cosmetic('b', 'avatar_fox')['code'] == 'item_not_on_sale'
    owned = {i['id'] for i in svc.inventory_view('a')['items']}
    assert 'avatar_fox' in owned


def test_new_comic_gifts_are_stick_gifts():
    from app.services.account_store import GIFT_CATALOG, GIFT_STICK
    for gid in ('rolling_pin', 'pan', 'watermelon', 'cabbage', 'snowball', 'pillow', 'rubber_duck', 'smelly_sock', 'onion', 'mud'):
        assert gid in GIFT_CATALOG and gid in GIFT_STICK
        assert GIFT_CATALOG[gid]['style'] == 'stick' and GIFT_CATALOG[gid]['cost'] == 0


def test_credit_returns_actually_applied_amount_at_cap(store):
    """Bakiye tavanında ödül kırpılır; credit gerçekte ekleneni döndürür ki maç
    kaydı (wallet_applied) cüzdandaki gerçek değişimle aynı olsun."""
    from app.services.account_store import CHIPS_CAP
    store._data['accounts']['a']['chips'] = CHIPS_CAP - 300
    assert store.credit('a', 1_000) == 300
    assert store.get('a')['chips'] == CHIPS_CAP
    assert store.credit('a', 50) == 0
    assert store.credit('b', 700) == 700  # normal bakiye: tamamı
    assert store.credit('b', -5) == 0
