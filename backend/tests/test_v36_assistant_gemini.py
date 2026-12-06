"""Asistan Gemini desteği: sağlayıcı seçimi, istek biçimi, cevap ayrıştırma ve
hata olduğunda bilgi tabanına sessizce dönüş. Ağ çağrısı yapılmaz (httpx.post taklit)."""
from pathlib import Path
from types import SimpleNamespace

import httpx

from app.core.config import settings
from app.services.account_store import AccountStore
from app.services.assistant import Assistant, assistant_provider, gemini_payload, gemini_text


def _assistant(tmp_path: Path) -> Assistant:
    s = AccountStore(tmp_path / 'a.json')
    s.ensure('pg', 'Ayşe', None, None, is_guest=False)
    return Assistant(s)


class _Resp:
    def __init__(self, code: int, body: dict):
        self.status_code, self._body = code, body

    def json(self):
        return self._body


def test_provider_selection():
    assert assistant_provider(SimpleNamespace(assistant_provider='gemini', assistant_api_key='x')) == 'gemini'
    assert assistant_provider(SimpleNamespace(assistant_provider='', assistant_api_key='AIzaSyTEST')) == 'gemini'
    assert assistant_provider(SimpleNamespace(assistant_provider='', assistant_api_key='sk-ant-x')) == 'anthropic'
    assert assistant_provider(SimpleNamespace(assistant_provider='Anthropic', assistant_api_key='AIza')) == 'anthropic'


def test_payload_and_text():
    p = gemini_payload('SİSTEM', [{'role': 'user', 'content': 'selam'}, {'role': 'assistant', 'content': 'merhaba'},
                                  {'role': 'user', 'content': 'nasıl'}])
    assert p['systemInstruction']['parts'][0]['text'] == 'SİSTEM'
    assert [c['role'] for c in p['contents']] == ['user', 'model', 'user']
    body = {'candidates': [{'content': {'parts': [{'text': 'iç düşünce', 'thought': True}, {'text': 'Cevap burada.'}]}}]}
    assert gemini_text(body) == 'Cevap burada.'
    assert gemini_text({'candidates': [{'finishReason': 'SAFETY'}]}) == ''
    assert gemini_text({}) == ''


def test_gemini_answer_used(tmp_path, monkeypatch):
    seen = {}

    def fake_post(url, timeout=None, headers=None, json=None):
        seen.update(url=url, headers=headers, json=json)
        return _Resp(200, {'candidates': [{'content': {'parts': [{'text': 'Gemini cevabı: masaya Oda Bul ile girebilirsin.'}]}}]})

    monkeypatch.setattr(settings, 'assistant_api_key', 'AIzaSyTEST')
    monkeypatch.setattr(settings, 'assistant_provider', 'gemini')
    monkeypatch.setattr(settings, 'assistant_ai_enabled', True)
    monkeypatch.setattr(httpx, 'post', fake_post)
    out = _assistant(tmp_path).reply('pg', 'gökyüzü neden mavi peki')
    assert out['source'] == 'ai' and out['reply'].startswith('Gemini cevabı')
    assert 'generativelanguage.googleapis.com' in seen['url'] and 'gemini-flash-latest' in seen['url']
    assert seen['headers']['x-goog-api-key'] == 'AIzaSyTEST'
    assert seen['json']['contents'][-1]['role'] == 'user'
    assert 'OkeyX' in seen['json']['systemInstruction']['parts'][0]['text']


def test_gemini_failure_falls_back(tmp_path, monkeypatch):
    monkeypatch.setattr(settings, 'assistant_api_key', 'AIzaSyTEST')
    monkeypatch.setattr(settings, 'assistant_provider', 'gemini')
    monkeypatch.setattr(settings, 'assistant_ai_enabled', True)
    monkeypatch.setattr(httpx, 'post', lambda *a, **k: _Resp(429, {}))
    out = _assistant(tmp_path).reply('pg', 'VIP ne işe yarar')
    assert out['source'] in ('kb', 'faq') and out['reply']

    def boom(*a, **k):
        raise httpx.ConnectTimeout('yavaş')

    monkeypatch.setattr(httpx, 'post', boom)
    out = _assistant(tmp_path).reply('pg', 'VIP ne işe yarar')
    assert out['source'] in ('kb', 'faq') and out['reply']


def test_no_key_no_call(tmp_path, monkeypatch):
    monkeypatch.setattr(settings, 'assistant_api_key', '')

    def never(*a, **k):
        raise AssertionError('anahtar yokken istek atılmamalı')

    monkeypatch.setattr(httpx, 'post', never)
    out = _assistant(tmp_path).reply('pg', 'merhaba')
    assert out['source'] in ('kb', 'faq')


def test_ai_off_by_default(tmp_path, monkeypatch):
    monkeypatch.setattr(settings, 'assistant_api_key', 'AQ.TEST')
    monkeypatch.setattr(settings, 'assistant_ai_enabled', False)

    def never(*a, **k):
        raise AssertionError('yapay zekâ kapalıyken istek atılmamalı')

    monkeypatch.setattr(httpx, 'post', never)
    out = _assistant(tmp_path).reply('pg', 'gökyüzü neden mavi')
    assert out['source'] in ('kb', 'faq')
