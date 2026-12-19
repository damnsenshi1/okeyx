"""Madde 8: profilden (masa dışı) hediye: kalkan her yerde geçerli, yağmur
sınırı var, hediye alıcının geçmişine yazılır, aynı istek iki kez işlenmez."""
from app.services.account_store import AccountStore


def _store(tmp_path):
    s = AccountStore(tmp_path / 's.json')
    for p in ('a', 'b'):
        s.ensure(p, p.upper(), None, None, is_guest=False)
    return s


def test_profile_gift_recorded_and_idempotent(tmp_path):
    s = _store(tmp_path)
    out = s.send_gift('a', 'b', 'rose', 'r1')
    assert out['ok']
    assert s.send_gift('a', 'b', 'rose', 'r1')['gift']['id'] == out['gift']['id']
    assert s.get('b')['gifts_received'][0]['gift_type'] == 'rose'
    assert len(s.get('b')['gifts_received']) == 1


def test_gift_shield_applies_outside_table(tmp_path):
    s = _store(tmp_path)
    s._data['accounts']['b']['notification_prefs'] = {'gift_shield': 'off'}
    assert s.send_gift('a', 'b', 'rose')['code'] == 'gifts_off'
    s._data['accounts']['b']['notification_prefs'] = {'gift_shield': 'friends'}
    assert s.send_gift('a', 'b', 'rose')['code'] == 'gifts_off'
    s._data['accounts']['b']['friends'] = ['a']
    assert s.send_gift('a', 'b', 'rose')['ok']


def test_profile_gift_rate_limit(tmp_path):
    s = _store(tmp_path)
    assert s.send_gift('a', 'b', 'rose')['ok']
    assert s.send_gift('a', 'b', 'tea')['code'] == 'gift_too_fast'
    # Masa içi hediye (notify=False) profil sınırına takılmaz; masanın kendi sınırı var.
    assert s.send_gift('a', 'b', 'tea', notify=False)['ok']
