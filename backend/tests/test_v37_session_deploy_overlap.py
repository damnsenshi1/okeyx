"""Deploy çakışması: yeni sunucu açılışta veriyi yükledikten sonra eski sunucuda
yenilenen oturum anahtarı Supabase'den bir kez doğrulanır; gerçekten başka
cihazdan girilmişse (Supabase'de de farklı) oturum yine reddedilir."""
from copy import deepcopy
from pathlib import Path

from app.services.account_store import AccountStore
from app.services.remote_store import RemoteSync, split_state


class FakeKV:
    def __init__(self):
        self.rows: dict = {}
        self.gets = 0

    def get(self, key):
        self.gets += 1
        return deepcopy(self.rows.get(key))

    def upsert(self, rows):
        self.rows.update(deepcopy(rows))

    def delete(self, keys):
        for k in keys:
            self.rows.pop(k, None)


def _store(tmp_path: Path):
    s = AccountStore(tmp_path / 'a.json', local_only=True)
    s.ensure('pz', 'Zeynep', None, None, is_guest=False)
    kv = FakeKV()
    sync = RemoteSync(kv, s._snapshot_rows)
    rows = split_state(deepcopy(s._data))
    kv.rows.update(deepcopy(rows))
    sync.mark_known(rows)
    sync.loaded = True
    s._sync = sync
    return s, kv


def test_token_rotated_on_old_instance_is_recovered(tmp_path):
    s, kv = _store(tmp_path)
    old = s.rotate_session('pz')['session_token']
    kv.rows['account:pz'] = deepcopy(s._data['accounts']['pz'])
    s._sync.mark_row_known('account:pz', s._data['accounts']['pz'])
    # eski sunucu yeni anahtar verdi ve bakiyeyi değiştirdi; bu sunucu bilmiyor
    fresh = dict(kv.rows['account:pz'], session_token='YENI-ANAHTAR', chips=777)
    kv.rows['account:pz'] = fresh
    assert s.verify('pz', old) is True  # yerelde hâlâ bu var
    assert s.verify('pz', 'YENI-ANAHTAR') is True
    acc = s._data['accounts']['pz']
    assert acc['session_token'] == 'YENI-ANAHTAR' and acc['chips'] == 777
    assert s.verify('pz', 'YENI-ANAHTAR') is True  # artık yerelde, tekrar sorgu yok
    assert kv.gets == 1


def test_local_changes_keep_local_data_take_token_only(tmp_path):
    s, kv = _store(tmp_path)
    kv.rows['account:pz'] = dict(kv.rows['account:pz'], session_token='T2', chips=5)
    s._data['accounts']['pz']['chips'] = 999  # bu sunucuda değişmiş
    assert s.verify('pz', 'T2') is True
    acc = s._data['accounts']['pz']
    assert acc['session_token'] == 'T2' and acc['chips'] == 999


def test_other_device_still_rejected_and_throttled(tmp_path):
    s, kv = _store(tmp_path)
    kv.rows['account:pz'] = dict(kv.rows['account:pz'], session_token='BASKA-CIHAZ')
    assert s.verify('pz', 'ESKI') is False
    assert s.verify('pz', 'ESKI') is False
    assert kv.gets == 1  # 10 sn içinde tekrar Supabase'e gidilmez


def test_no_remote_no_lookup(tmp_path):
    s = AccountStore(tmp_path / 'b.json', local_only=True)
    s.ensure('pq', 'Q', None, None, is_guest=False)
    assert s.verify('pq', 'yanlis') is False
