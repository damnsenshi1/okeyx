"""Mağaza ürün medyası yükleme (madde 23): görsel, ses ve animasyon dosyaları
yönetim panelinden yüklenir, Supabase Storage'daki herkese açık okunur
'okeyx-store' kovasına sunucu anahtarıyla yazılır; ürün kaydına adresi girer.
Yazma yalnız sunucuda (oyuncular yükleyemez). Boyut ve tür sınırlıdır."""
from __future__ import annotations

import base64
import uuid

import httpx

from app.core.config import settings

BUCKET = 'okeyx-store'
KINDS = {
    'image': ({'png': 'image/png', 'webp': 'image/webp', 'jpg': 'image/jpeg', 'jpeg': 'image/jpeg'}, 1_000_000),
    'sound': ({'ogg': 'audio/ogg', 'mp3': 'audio/mpeg', 'wav': 'audio/wav'}, 1_000_000),
    'animation': ({'json': 'application/json', 'webp': 'image/webp', 'gif': 'image/gif'}, 600_000),
}


class MediaError(Exception):
    def __init__(self, code: str):
        super().__init__(code)
        self.code = code


def configured() -> bool:
    return bool(settings.supabase_url.strip() and settings.supabase_service_role_key.strip())


def upload(kind: str, filename: str, data_b64: str, transport: httpx.BaseTransport | None = None) -> dict:
    if kind not in KINDS:
        raise MediaError('media_kind_invalid')
    types, limit = KINDS[kind]
    ext = (filename.rsplit('.', 1)[-1] if '.' in filename else '').lower()
    if ext not in types:
        raise MediaError('media_type_invalid')
    try:
        raw = base64.b64decode(data_b64, validate=True)
    except Exception:
        raise MediaError('media_data_invalid')
    if not raw:
        raise MediaError('media_data_invalid')
    if len(raw) > limit:
        raise MediaError('media_too_large')
    if kind == 'animation' and ext == 'json':
        import json
        try:
            doc = json.loads(raw.decode('utf-8'))
        except Exception:
            raise MediaError('media_data_invalid')
        if not isinstance(doc, dict) or 'layers' not in doc:  # Lottie dosyası değil
            raise MediaError('media_not_lottie')
    if not configured():
        raise MediaError('media_storage_not_configured')
    path = f'{kind}/{uuid.uuid4().hex}.{ext}'
    base = settings.supabase_url.strip().rstrip('/')
    key = settings.supabase_service_role_key.strip()
    with httpx.Client(timeout=20.0, transport=transport) as c:
        r = c.post(f'{base}/storage/v1/object/{BUCKET}/{path}', content=raw,
                   headers={'Authorization': f'Bearer {key}', 'apikey': key, 'Content-Type': types[ext], 'x-upsert': 'false', 'cache-control': '31536000'})
    if r.status_code not in (200, 201):
        raise MediaError('media_bucket_missing' if r.status_code in (400, 404) and 'not found' in r.text.lower() else 'media_upload_failed')
    return {'url': f'{base}/storage/v1/object/public/{BUCKET}/{path}', 'kind': kind, 'bytes': len(raw)}
