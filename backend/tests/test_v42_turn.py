import httpx

from app.services import turn_service


def _reset():
    turn_service._CACHE['at'] = 0.0
    turn_service._CACHE['servers'] = []


def test_no_key_means_no_turn(monkeypatch):
    _reset()
    monkeypatch.delenv('CF_TURN_KEY_ID', raising=False)
    monkeypatch.delenv('CF_TURN_API_TOKEN', raising=False)
    assert turn_service.ice_servers() == []
    assert turn_service.status()['configured'] is False


def test_generates_and_caches_short_lived_credentials(monkeypatch):
    _reset()
    monkeypatch.setenv('CF_TURN_KEY_ID', 'kid')
    monkeypatch.setenv('CF_TURN_API_TOKEN', 'secret')
    calls = []

    def handler(request: httpx.Request):
        calls.append(request)
        assert request.headers['authorization'] == 'Bearer secret'
        assert str(request.url).endswith('/v1/turn/keys/kid/credentials/generate-ice-servers')
        return httpx.Response(201, json={'iceServers': [
            {'urls': ['stun:stun.cloudflare.com:3478']},
            {'urls': ['turn:turn.cloudflare.com:3478?transport=udp'], 'username': 'u', 'credential': 'p'},
        ]})

    t = httpx.MockTransport(handler)
    out = turn_service.ice_servers(transport=t)
    assert out[1] == {'urls': ['turn:turn.cloudflare.com:3478?transport=udp'], 'username': 'u', 'credential': 'p'}
    # Önbellek: ikinci çağrı Cloudflare'e gitmez
    assert turn_service.ice_servers(transport=t) == out
    assert len(calls) == 1


def test_cloudflare_error_keeps_last_good(monkeypatch):
    _reset()
    monkeypatch.setenv('CF_TURN_KEY_ID', 'kid')
    monkeypatch.setenv('CF_TURN_API_TOKEN', 'secret')
    turn_service._CACHE['servers'] = [{'urls': 'turn:x'}]
    turn_service._CACHE['at'] = 1.0  # eski
    t = httpx.MockTransport(lambda r: httpx.Response(500))
    assert turn_service.ice_servers(transport=t) == [{'urls': 'turn:x'}]


def test_metered_provider(monkeypatch):
    _reset()
    monkeypatch.delenv('CF_TURN_KEY_ID', raising=False)
    monkeypatch.delenv('CF_TURN_API_TOKEN', raising=False)
    monkeypatch.setenv('METERED_DOMAIN', 'okeyx.metered.live')
    monkeypatch.setenv('METERED_API_KEY', 'mk')

    def handler(request: httpx.Request):
        assert request.url.host == 'okeyx.metered.live' and request.url.params['apiKey'] == 'mk'
        return httpx.Response(200, json=[{'urls': 'turn:a.relay.metered.ca:80', 'username': 'u', 'credential': 'c'}])

    out = turn_service.ice_servers(transport=httpx.MockTransport(handler))
    assert out == [{'urls': 'turn:a.relay.metered.ca:80', 'username': 'u', 'credential': 'c'}]
    assert turn_service.status()['provider'] == 'metered'
