"""Madde 23: ürün medyası yükleme: tür/boyut/Lottie denetimi, sunucu anahtarıyla
kovaya yazma; personel olmayan yükleyemez."""
import base64
import json

import httpx
import pytest
from fastapi.testclient import TestClient

from app.core.config import settings
from app.main import app
from app.services import store_media as SM
from app.services.account_store import STORE


def _b64(b):
    return base64.b64encode(b).decode()


def test_validation():
    with pytest.raises(SM.MediaError) as e:
        SM.upload('video', 'a.mp4', _b64(b'x'))
    assert e.value.code == 'media_kind_invalid'
    with pytest.raises(SM.MediaError) as e:
        SM.upload('image', 'a.exe', _b64(b'x'))
    assert e.value.code == 'media_type_invalid'
    with pytest.raises(SM.MediaError) as e:
        SM.upload('image', 'a.png', _b64(b'x' * 1_000_001))
    assert e.value.code == 'media_too_large'
    with pytest.raises(SM.MediaError) as e:
        SM.upload('animation', 'a.json', _b64(b'{"x":1}'))
    assert e.value.code == 'media_not_lottie'


def test_upload_uses_service_key(monkeypatch):
    monkeypatch.setattr(settings, 'supabase_url', 'https://proje.supabase.co')
    monkeypatch.setattr(settings, 'supabase_service_role_key', 'SERVIS')
    seen = {}

    def handler(req: httpx.Request):
        seen['url'] = str(req.url)
        seen['auth'] = req.headers['Authorization']
        return httpx.Response(200, json={'Key': 'ok'})
    out = SM.upload('animation', 'kutlama.json', _b64(json.dumps({'layers': []}).encode()), transport=httpx.MockTransport(handler))
    assert seen['auth'] == 'Bearer SERVIS' and '/storage/v1/object/okeyx-store/animation/' in seen['url']
    assert out['url'].startswith('https://proje.supabase.co/storage/v1/object/public/okeyx-store/animation/')


def test_non_staff_cannot_upload():
    client = TestClient(app, raise_server_exceptions=False)
    STORE.ensure('sm-oyuncu', 'O', None, None, is_guest=False)
    STORE._data['accounts']['sm-oyuncu']['session_token'] = 'T'
    r = client.post('/api/phase4/staff/media', json={'actor_id': 'sm-oyuncu', 'kind': 'image', 'filename': 'a.png', 'data_b64': _b64(b'x')}, headers={'x-account-token': 'T'})
    assert r.status_code == 403
