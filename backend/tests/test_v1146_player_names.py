"""1.1.46: aynı oyuncu adı iki hesapta olamaz (sahip isteği 29.12.2026)."""
import time
import pytest
from fastapi.testclient import TestClient
from app.core import player_names as pn
from app.core.config import settings
from app.services.account_store import AccountStore


@pytest.fixture
def store(tmp_path):
    return AccountStore(tmp_path / 'a.json')


@pytest.mark.parametrize('other', ['FURKAN', 'furkan ', 'Fur kan', 'Fùrkan', 'F.u.r.k.a.n', 'Furkаn', 'fur\u200bkan'])
def test_lookalikes_are_the_same_name(store, other):
    store.ensure('a', 'Furkan')
    got = store.check_name('b', other)
    assert got['code'] == 'name_taken' and len(got['suggestions']) == 3
    for s in got['suggestions']:
        assert store.check_name('b', s)['ok'], s


def test_turkish_letters_and_different_names():
    assert pn.name_key('IŞIL') == pn.name_key('ışıl') == pn.name_key('Işıl')
    assert pn.name_key('İpek') == pn.name_key('ipek')
    assert len({pn.name_key(x) for x in ('Furkan', 'Furkan53', 'Gökhan', 'Ali', 'Alp')}) == 5


def test_claim_change_and_release(store):
    store.ensure('a', 'Furkan'); store.ensure('b', 'Ali')
    assert store.claim_name('b', 'furkan')['code'] == 'name_taken'
    assert store.get('b')['name'] == 'Ali'
    assert store.claim_name('a', 'FURKAN') == {'ok': True, 'name': 'FURKAN'}  # kendi adının yazımı değişir
    assert store.claim_name('a', 'Volkan')['ok']
    assert store.claim_name('b', 'Furkan')['ok']


def test_login_never_fails_because_of_a_name(store):
    store.ensure('a', 'Furkan')
    b = store.ensure('b', 'Furkan')['name']
    assert b != 'Furkan' and b.startswith('Furkan')
    # Eski sürüm telefon her girişte eski adı yollar: verilen ad sabit kalır.
    assert store.ensure('b', 'Furkan')['name'] == b
    assert store.ensure('b', 'Oyuncu')['name'] == b
    assert store.ensure('a', 'Furkan')['name'] == 'Furkan'


def test_guests_get_numbered_names_and_do_not_hold_names_forever(store):
    names = [store.ensure(f'g{i}', 'Oyuncu', is_guest=True)['name'] for i in range(300)]
    assert len(set(names)) == 300 and all(n.startswith('Misafir') for n in names)
    assert store.ensure('google', 'Oyuncu')['name'].startswith('Oyuncu')
    assert store.claim_name('g1', 'Kartal')['ok']
    assert store.claim_name('google', 'Kartal')['code'] == 'name_taken'
    store._data['accounts']['g1']['last_seen'] = time.time() - 31 * 86400
    assert store.claim_name('google', 'Kartal')['ok']
    assert store.get('g1')['name'].startswith('Misafir')


@pytest.mark.parametrize('name', ['Senshi', 'S E N S H İ', 'SenshiLabs', 'OkeyX Destek', 'Admin', 'Moderatör', 'Kemal', 'Misafir1234', 'Oyuncu'])
def test_reserved_names(store, name):
    assert store.check_name('x', name)['code'] == 'name_reserved'


def test_owner_keeps_senshi(store, monkeypatch):
    monkeypatch.setattr(settings, 'owner_player_ids', 'patron')
    assert store.ensure('patron', 'Senshi')['name'] == 'Senshi'
    assert store.claim_name('patron', 'Senshi')['ok']
    # Kurucu kimliği ayarlı değilse de eldeki ad korunur.
    monkeypatch.setattr(settings, 'owner_player_ids', '')
    assert store.ensure('patron', 'Senshi')['name'] == 'Senshi'


@pytest.mark.parametrize('name,code', [('a', 'name_too_short'), ('😀😀', 'name_too_short'), ('orospu', 'name_not_allowed')])
def test_bad_names(store, name, code):
    assert store.check_name('x', name)['code'] == code


def test_endpoints(monkeypatch, tmp_path):
    from app.api import account
    from app.main import app
    st = AccountStore(tmp_path / 'b.json')
    monkeypatch.setattr(account, 'STORE', st)
    a = st.bootstrap_guest('a', 'Furkan'); b = st.bootstrap_guest('b', 'Ali')
    c = TestClient(app)
    assert c.post('/api/player-name/check', json={'name': 'furkan'}).json()['code'] == 'name_taken'
    assert c.post('/api/player-name/check', json={'name': 'Bambaşka'}).json()['ok']
    assert c.post('/api/account/b/name', json={'name': 'Bora'}).status_code in (401, 403)
    h = {'X-Account-Token': st.rotate_session('b')['session_token']}
    assert c.post('/api/account/b/name', json={'name': 'Furkan'}, headers=h).json()['code'] == 'name_taken'
    assert c.post('/api/account/b/name', json={'name': 'Bora'}, headers=h).json() == {'ok': True, 'name': 'Bora'}
    assert c.patch('/api/account/b', json={'name': 'Furkan'}, headers=h).status_code == 409
