"""Aşama 2 güvenlik denetimi (madde 4): her değiştiren uç nokta jetonsuz,
başkasının jetonuyla ve personel olmayan bir hesapla denenir; hiçbiri başka
oyuncunun hesabını değiştirememeli. Masa durumu gizli taş sızdırmamalı."""
import json
import re

from fastapi.testclient import TestClient

from app.api import game as G
from app.main import app
from app.services.account_store import STORE
from app.services.game_runtime import new_room

client = TestClient(app, raise_server_exceptions=False)

# Kimlik gerektirmeyen, bilerek açık uçlar.
PUBLIC_OK = {
    '/api/telemetry/crash',   # anonim çökme raporu, hesap değiştirmez
    '/api/game/new',          # yalnız yerel geliştirmede açık (yayında 404)
}
BODY = {'player_id': None, 'from_id': None, 'to_id': None, 'actor_id': None, 'target_id': None, 'target': None,
        'amount': 999_999, 'seat': 0, 'kind': 'draw', 'sku': 'gold_small', 'item_id': 'x', 'gift_type': 'rose',
        'reconnect_token': 'bad', 'token': 'bad', 'receipt_id': 'r1', 'purchase_token': 't', 'product_id': 'p',
        'currency': 'chips', 'reason': 'x', 'game': 'slot', 'percent': 99, 'item': {'id': 'x', 'price': 1},
        'patch': {}, 'value': 'x', 'status': 'x', 'ids': [], 'op': 'x'}


def _account(pid, chips=0, token=None):
    STORE.ensure(pid, pid, None, None, is_guest=False)
    STORE.sync_local_wallet(pid, chips, 0)
    if token:
        STORE._data['accounts'][pid]['session_token'] = token


def _snap(*pids):
    return json.dumps({p: STORE.get(p) for p in pids}, sort_keys=True, default=str)


def _sweep(actor, victim, headers, only=None):
    leaks = []
    for r in app.routes:
        path = r.path
        if only and not any(x in path for x in only):
            continue
        for m in (getattr(r, 'methods', None) or set()):
            if m in ('GET', 'HEAD', 'OPTIONS') or path in PUBLIC_OK:
                continue
            url = re.sub(r'\{[^}]+\}', 'x1', path.replace('{player_id}', victim))
            body = {k: (v if v is not None else victim) for k, v in BODY.items()}
            body['actor_id'] = actor
            resp = client.request(m, url, json=body, params={'actor_id': actor, 'player_id': victim}, headers=headers)
            try:
                j = resp.json()
            except Exception:
                j = None
            if resp.status_code < 300 and not (isinstance(j, dict) and j.get('ok') is False):
                leaks.append((m, path, resp.status_code))
    return leaks


def test_no_mutation_without_token():
    _account('sp-kurban', 5_000_000)
    before = _snap('sp-kurban')
    assert _sweep('sp-kurban', 'sp-kurban', {}) == []
    assert _snap('sp-kurban') == before


def test_no_mutation_with_someone_elses_token():
    _account('sp-kurban', 5_000_000)
    _account('sp-saldirgan', 0, token='SALDIRGAN')
    before = _snap('sp-kurban')
    assert _sweep('sp-kurban', 'sp-kurban', {'x-account-token': 'SALDIRGAN'}) == []
    assert _snap('sp-kurban') == before


def test_non_staff_cannot_use_staff_or_admin_endpoints():
    _account('sp-oyuncu', 100, token='OYUNCU')
    _account('sp-hedef', 777)
    before = _snap('sp-oyuncu', 'sp-hedef')
    assert _sweep('sp-oyuncu', 'sp-hedef', {'x-account-token': 'OYUNCU'}, only=('/staff', '/admin', '/owner')) == []
    assert _snap('sp-oyuncu', 'sp-hedef') == before


def test_table_state_hides_other_hands_and_stock():
    r = new_room(variant='non_fold', entry_fee=1000, max_rounds=1, room_name='gizli', waiting=True)
    rid = r.state.room_id
    m = G._ensure_meta(rid)
    m['legacy'] = False
    m['quick_match'] = True
    _account('sp-masa', 1_000_000)
    G._bind_human(rid, 0, 'sp-masa', 'sp-masa')
    assert G._fill_bots_and_start(rid)
    text = json.dumps(G._state(rid, 0), default=str)
    hidden = [t.id for s in (1, 2, 3) for t in r.state.player(s).hand] + [t.id for t in r.state.stock]
    assert hidden and not [i for i in hidden if f'"{i}"' in text]
