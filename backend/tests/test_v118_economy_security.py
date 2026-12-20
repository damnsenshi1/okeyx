"""1.1.18 kalıcı ekonomi ve güvenlik testleri (denetimde elle denenen senaryolar).

- Eşzamanlı ödül talepleri tek kez öder (günlük, çark, salon, ücretsiz mama, maç sandığı).
- Eşzamanlı altın transferlerinde toplam bakiye korunur; negatif/sıfır/kendine/başkası adına reddedilir.
- Aynı satın alma makbuzu (tekrar ve eşzamanlı) yalnız bir kez teslim edilir.
- Reklam ödülü Google SSV doğrulaması olmadan verilmez; başka oyuncu adına / aynı işlemle ikinci oturum doğrulanamaz.
- Hiçbir işlemden sonra bakiye eksiye düşmez.
Ödül miktarları ve limitler bu testlerde DEĞİŞTİRİLMEZ; yalnız okunur.
"""
from __future__ import annotations

import threading
import uuid

import pytest

from app.services import food as FOOD
from app.services.account_store import AccountStore
from app.services.fun_world import FunWorld
from app.services.phase4_service import Phase4Service


@pytest.fixture()
def store(tmp_path):
    s = AccountStore(tmp_path / 's.json')
    for pid in ('a', 'b', 'c'):
        s.ensure(pid, pid.upper(), None, None, is_guest=False)
        s._data['accounts'][pid]['chips'] = 100_000
    s._data['accounts']['a']['friends'] = ['b']
    s._data['accounts']['b']['friends'] = ['a']
    s._save()
    return s


def _burst(fn, n=8):
    out, errs = [], []

    def go():
        try:
            out.append(fn())
        except Exception as exc:  # noqa: BLE001
            errs.append(exc)

    ths = [threading.Thread(target=go) for _ in range(n)]
    [t.start() for t in ths]
    [t.join() for t in ths]
    assert not errs, errs
    return out


def _ok(rows):
    return sum(1 for r in rows if isinstance(r, dict) and r.get('ok'))


def _no_negative(store):
    for a in store._data['accounts'].values():
        assert int(a.get('chips', 0)) >= 0
        assert int(a.get('salon_chips', 0) or 0) >= 0


# ───────── eşzamanlı ödüller ─────────
def test_concurrent_daily_reward_pays_once(store):
    before = store.get('a')['chips']
    rows = _burst(lambda: store.claim_daily('a'))
    assert _ok(rows) == 1
    paid = store.get('a')['chips'] - before
    rows2 = _burst(lambda: store.claim_daily('a'), n=3)
    assert _ok(rows2) == 0 and store.get('a')['chips'] - before == paid
    _no_negative(store)


def test_concurrent_wheel_spins_once(store):
    before = store.get('a')['chips']
    rows = _burst(lambda: store.spin_wheel('a'))
    assert _ok(rows) == 1, rows
    assert store.get('a')['chips'] >= before


def test_concurrent_salon_claim_once(store):
    svc = Phase4Service(store)
    rows = _burst(lambda: svc.salon_claim('a'))
    assert _ok(rows) <= 1


def test_concurrent_free_food_once(store):
    fw = FunWorld(store)
    rows = _burst(lambda: fw.claim_free_food('a'))
    assert _ok(rows) == 1
    inv = store._data['accounts']['a']['food']
    assert inv['pet_food'] == FOOD.DAILY_FREE['pet_food'] and inv['feed'] == FOOD.DAILY_FREE['feed']


def test_food_chest_claimed_once(store):
    a = store._data['accounts']['a']
    FOOD._bag(a, 'chest')['feed'] = 2
    fw = FunWorld(store)
    rows = _burst(lambda: fw.claim_food_chest('a'))
    assert _ok(rows) == 1
    assert store._data['accounts']['a']['food']['feed'] == 2


# ───────── transferler ─────────
def test_concurrent_transfers_keep_total(store):
    total = store.get('a')['chips'] + store.get('b')['chips']
    _burst(lambda: store.transfer_coins('a', 'b', 1_000), n=10)
    assert store.get('a')['chips'] + store.get('b')['chips'] == total
    _no_negative(store)


def test_cross_transfers_keep_total(store):
    total = store.get('a')['chips'] + store.get('b')['chips']
    ths = [threading.Thread(target=store.transfer_coins, args=(x, y, 2_500)) for x, y in [('a', 'b'), ('b', 'a')] * 6]
    [t.start() for t in ths]
    [t.join() for t in ths]
    assert store.get('a')['chips'] + store.get('b')['chips'] == total


@pytest.mark.parametrize('amount', [-1000, 0, 10 ** 12])
def test_bad_transfer_amounts_rejected(store, amount):
    before = (store.get('a')['chips'], store.get('b')['chips'])
    try:
        out = store.transfer_coins('a', 'b', amount)
        assert not out.get('ok')
    except (ValueError, AssertionError):
        pass
    assert (store.get('a')['chips'], store.get('b')['chips']) == before


def test_self_and_stranger_transfer_rejected(store):
    before = store.get('a')['chips']
    assert not store.transfer_coins('a', 'a', 1000).get('ok')
    assert not store.transfer_coins('a', 'c', 1000).get('ok')  # arkadaş değil
    assert store.get('a')['chips'] == before


def test_transfer_on_behalf_of_other_player_needs_their_token(tmp_path, monkeypatch):
    from fastapi.testclient import TestClient
    from app.main import app
    from app.services.account_store import STORE
    c = TestClient(app)
    ids = []
    for n in ('X', 'Y'):
        pid = f'econ-{uuid.uuid4().hex[:8]}'
        tok = c.post('/api/account/bootstrap', json={'player_id': pid, 'name': n}).json()['session_token']
        ids.append((pid, tok))
    (x, xt), (y, _yt) = ids
    before = STORE.get(y)['chips']
    r = c.post('/api/social/transfer-coins', json={'from_id': y, 'to_id': x, 'amount': 1000}, headers={'x-account-token': xt})
    assert r.status_code in (401, 403)
    assert STORE.get(y)['chips'] == before
    r = c.post(f'/api/account/{y}/daily', headers={'x-account-token': xt})
    assert r.status_code in (401, 403)


# ───────── satın alma: çift teslimat ─────────
def test_purchase_receipt_delivered_once(store):
    svc = Phase4Service(store)
    sku = 'okeyx.gold.50000'
    before = store.get('a')['chips']
    first = svc.grant_verified_purchase('a', sku, 'order-1', 3990, 'TRY', 'google_play')
    assert first['ok']
    gained = store.get('a')['chips'] - before
    assert gained > 0
    again = svc.grant_verified_purchase('a', sku, 'order-1', 3990, 'TRY', 'google_play')
    assert again.get('code') == 'already_processed'
    rows = _burst(lambda: svc.grant_verified_purchase('a', sku, 'order-2', 3990, 'TRY', 'google_play'))
    assert _ok(rows) >= 1
    assert sum(1 for r in rows if r.get('code') != 'already_processed') == 1
    assert store.get('a')['chips'] - before == gained * 2
    # Başka oyuncu aynı makbuzu kullanamaz
    other = svc.grant_verified_purchase('b', sku, 'order-1', 3990, 'TRY', 'google_play')
    assert other.get('code') == 'already_processed' and store.get('b')['chips'] == 100_000


def test_test_billing_endpoint_closed():
    from fastapi.testclient import TestClient
    from app.main import app
    c = TestClient(app)
    pid = f'econ-{uuid.uuid4().hex[:8]}'
    tok = c.post('/api/account/bootstrap', json={'player_id': pid, 'name': 'Z'}).json()['session_token']
    r = c.post('/api/phase4/dev/verify-purchase', json={'player_id': pid, 'sku': 'okeyx.gold.50000', 'receipt_id': 'x', 'amount_minor': 1, 'currency': 'TRY'}, headers={'x-account-token': tok})
    assert r.status_code == 403


# ───────── reklam ödülü: SSV zorunlu ─────────
def test_ad_reward_requires_ssv(store):
    svc = Phase4Service(store)
    before = store.get('a')['chips']
    tok = svc.start_ad_session('a', 'coins')['token']
    rows = _burst(lambda: svc.claim_ad_reward('a', tok), n=4)
    assert _ok(rows) == 0 and all(r['code'] == 'ad_not_verified_yet' for r in rows)
    assert store.get('a')['chips'] == before


def test_ad_ssv_user_match_and_single_transaction(store):
    svc = Phase4Service(store)
    tok_a = svc.start_ad_session('a', 'coins')['token']
    # Başka oyuncunun kimliğiyle doğrulama reddedilir
    assert svc.mark_ad_ssv(tok_a, 'tx-1', user_id='b')['code'] == 'ad_user_mismatch'
    # İşlem kimliği olmadan doğrulama yok
    assert svc.mark_ad_ssv(tok_a, '', user_id='a')['code'] == 'ad_transaction_missing'
    assert svc.mark_ad_ssv(tok_a, 'tx-1', user_id='a')['ok']
    before = store.get('a')['chips']
    rows = _burst(lambda: svc.claim_ad_reward('a', tok_a), n=5)
    assert _ok(rows) == 1
    assert store.get('a')['chips'] > before
    # Aynı Google işlemi ikinci bir oturumu doğrulamaz
    tok_a2 = svc.start_ad_session('a', 'coins')
    if tok_a2.get('ok'):
        t2 = tok_a2['token']
        assert svc.mark_ad_ssv(t2, 'tx-1', user_id='a').get('duplicate')
        assert svc.claim_ad_reward('a', t2)['code'] == 'ad_not_verified_yet'
    _no_negative(store)


def test_ad_reward_amount_unchanged(store):
    # Reklam ödülü yalnız sahip onayıyla değişir. 20.12.2026 sahip onayı:
    # "şimdilik 25k altın reklamı" → 25.000 (önceki değer 3.500).
    svc = Phase4Service(store)
    assert int(svc._global()['config'].get('rewarded_coin_amount', 25000)) == 25000


# ───────── genel ─────────
def test_store_buy_concurrent_charges_once(store):
    from app.services.phase4_service import _effective_price, _store_visible
    svc = Phase4Service(store)
    items = [x for x in svc._global()['config'].get('cosmetics', [])
             if x.get('currency', 'coins') == 'coins' and _effective_price(x) > 0 and _store_visible(x) and not int(x.get('min_vip', 0) or 0)]
    assert items, 'mağazada altınla satılan ürün yok'
    item = items[0]
    price = _effective_price(item)
    store._data['accounts']['a']['chips'] = price * 3
    rows = _burst(lambda: svc.buy_cosmetic('a', item['id']), n=5)
    assert sum(1 for r in rows if r.get('ok') and not r.get('already_owned')) == 1
    assert store.get('a')['chips'] == price * 2
    assert store.get('a')['inventory'].count(item['id']) == 1
    _no_negative(store)
