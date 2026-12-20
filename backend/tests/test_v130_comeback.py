"""Madde 24C: 10 ve 15 gün sonra dönen oyuncu ödülü. Sahip onayıyla (20.12.2026)
varsayılan açık (10 gün 100K+5, 15 gün 250K+10); 0 verilince kapanır; bir kez, bekleme süresi dolmadan tekrar verilmez."""
import time

from app.services import account_store as A
from app.services.account_store import AccountStore


def _store(tmp_path):
    s = AccountStore(tmp_path / 's.json')
    s.ensure('d', 'D', None, None, is_guest=False)
    s._data['accounts']['d']['chips'] = 1000
    return s


def _away(s, days):
    s._data['accounts']['d']['last_seen'] = time.time() - days * 86400


def test_default_approved_values(tmp_path):
    s = _store(tmp_path)
    _away(s, 20)
    s.rotate_session('d')
    a = s.get('d')
    assert a['chips'] == 1000 + 250_000 and a['comeback']['tier'] == '15' and a['comeback']['diamonds'] == 10


def test_default_tier_10(tmp_path):
    s = _store(tmp_path)
    _away(s, 11)
    s.rotate_session('d')
    a = s.get('d')
    assert a['chips'] == 1000 + 100_000 and a['comeback']['diamonds'] == 5


def test_can_be_disabled(tmp_path):
    s = _store(tmp_path)
    s.update_economy({'comeback_10_chips': 0, 'comeback_10_diamonds': 0, 'comeback_15_chips': 0, 'comeback_15_diamonds': 0})
    _away(s, 20)
    s.rotate_session('d')
    assert s.get('d')['chips'] == 1000 and not s.get('d').get('comeback')


def test_tiers_and_cooldown(tmp_path):
    s = _store(tmp_path)
    s.update_economy({'comeback_10_chips': 50_000, 'comeback_15_chips': 200_000, 'comeback_15_diamonds': 30})
    _away(s, 11)
    s.rotate_session('d')
    a = s.get('d')
    assert a['chips'] == 51_000 and a['comeback']['tier'] == '10'
    # Hemen ikinci kez (bekleme süresi dolmadan) verilmez
    _away(s, 16)
    s.rotate_session('d')
    assert s.get('d')['chips'] == 51_000
    # Bekleme dolunca 15 gün kademesi
    s._data['accounts']['d']['comeback']['last_at'] = time.time() - 31 * 86400
    _away(s, 16)
    before_d = s.get('d')['diamonds']
    s.rotate_session('d')
    a = s.get('d')
    assert a['chips'] == 251_000 and a['diamonds'] == before_d + 30 and a['comeback']['tier'] == '15'


def test_short_absence_and_guest_get_nothing(tmp_path):
    s = _store(tmp_path)
    s.update_economy({'comeback_10_chips': 50_000})
    _away(s, 5)
    s.rotate_session('d')
    assert s.get('d')['chips'] == 1000
    s._data['accounts']['d']['is_guest'] = True
    _away(s, 30)
    s.rotate_session('d')
    assert s.get('d')['chips'] == 1000
