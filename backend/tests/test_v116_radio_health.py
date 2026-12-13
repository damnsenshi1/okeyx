"""1.1.16: radyo kanal denetimi — sahte yanıtlarla sınıflandırma ve uç."""
from app.services import radio_health as RH


def test_classify_playlist_audio_html():
    assert RH.classify(200, 'application/vnd.apple.mpegurl', b'#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nlow.m3u8\n')[0]
    assert RH.classify(200, 'audio/mpeg', b'\xff\xfb' * 2000)[0]
    assert not RH.classify(200, 'audio/mpeg', b'')[0]
    assert not RH.classify(200, 'text/html', b'<!DOCTYPE html><html>yok</html>')[0]
    assert not RH.classify(404, 'audio/mpeg', b'x' * 5000)[0]
    assert RH.classify(200, '', b'\x00' * 5000)[0]


def test_summary_splits_ids():
    s = RH.summary({'checked_at': 1, 'stations': {'a': {'ok': True}, 'b': {'ok': False}}})
    assert s['ok_ids'] == ['a'] and s['dead_ids'] == ['b']


def test_endpoint_uses_cache(monkeypatch):
    from fastapi.testclient import TestClient
    from app.main import app
    import time
    monkeypatch.setitem(RH._cache, 'at', time.time())
    monkeypatch.setitem(RH._cache, 'result', {'kral_fm': {'ok': True, 'kind': 'playlist', 'ms': 1}, 'x': {'ok': False, 'kind': 'html', 'ms': 1}})
    r = TestClient(app).get('/api/radio/health')
    assert r.status_code == 200 and r.json()['dead_ids'] == ['x']
