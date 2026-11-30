"""Hediye izi: kalıcı hediye yer değiştirir, geçici hediye süre sonunda düşer."""
import time

from app.services.account_store import AccountStore, gift_badges


def test_permanent_replaces_and_temporary_expires(tmp_path):
    s = AccountStore(tmp_path / 'g.json', local_only=True)
    s.ensure('a', 'A', None, None, is_guest=False)
    s.ensure('b', 'B', None, None, is_guest=False)
    s.send_gift('a', 'b', 'crown', notify=False)
    s.send_gift('a', 'b', 'trophy', notify=False)
    badges = gift_badges(s.get('b'))
    assert badges['permanent']['gift_type'] == 'trophy'        # taç yerine kupa
    s.send_gift('a', 'b', 'slipper', notify=False)
    s.send_gift('a', 'b', 'tea', notify=False)
    badges = gift_badges(s.get('b'))
    assert {x['gift_type'] for x in badges['temporary']} == {'slipper', 'tea'}
    assert badges['permanent']['gift_type'] == 'trophy'        # geçici, kalıcıyı silmez
    tea = next(x for x in badges['temporary'] if x['gift_type'] == 'tea')
    slipper = next(x for x in badges['temporary'] if x['gift_type'] == 'slipper')
    # Kullanıcı kararı: yüze atılan hediyenin izi 5 sn sonra silinir; ikram 5 dk kalır.
    assert slipper['expires_at'] - slipper['at'] == 5 and tea['expires_at'] - tea['at'] == 300
    later = gift_badges(s.get('b'), now=time.time() + 10)
    assert [x['gift_type'] for x in later['temporary']] == ['tea']
    assert gift_badges(s.get('b'), now=time.time() + 400)['temporary'] == []
