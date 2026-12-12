import asyncio

from app import main


class _Response:
    text = '<h2>Sanatçı</h2><h3>Şarkı</h3>'

    def raise_for_status(self):
        return None


def test_radio_now_playing_reuses_successful_provider_response(monkeypatch):
    calls = []

    class Client:
        def __init__(self, **kwargs):
            pass

        async def __aenter__(self):
            return self

        async def __aexit__(self, *args):
            return None

        async def get(self, url):
            calls.append(url)
            return _Response()

    monkeypatch.setattr(main.httpx, 'AsyncClient', Client)
    main._radio_cache.clear()

    first = asyncio.run(main.radio_now_playing('kral_pop'))
    second = asyncio.run(main.radio_now_playing('kral_pop'))

    assert first == second
    assert first['artist'] == 'Sanatçı'
    assert calls == ['https://www.kralmuzik.com.tr/radyo/kral-pop']


def test_radio_now_playing_briefly_caches_provider_failure(monkeypatch):
    calls = []

    class Client:
        def __init__(self, **kwargs):
            pass

        async def __aenter__(self):
            return self

        async def __aexit__(self, *args):
            return None

        async def get(self, url):
            calls.append(url)
            raise TimeoutError()

    monkeypatch.setattr(main.httpx, 'AsyncClient', Client)
    monkeypatch.setattr(main.time, 'monotonic', lambda: 100.0)
    main._radio_cache.clear()

    first = asyncio.run(main.radio_now_playing('kral_pop'))
    second = asyncio.run(main.radio_now_playing('kral_pop'))

    assert first['ok'] is False
    assert second == first
    assert len(calls) == 1
