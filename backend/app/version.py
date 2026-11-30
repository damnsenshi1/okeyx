"""Sunucu sürüm kimliği: /healthz ile hangi kodun çalıştığı doğrulanır."""
from __future__ import annotations

import os

# Uygulama sürümü (mobil sürümle aynı numara). Ortamdan ezilebilir.
APP_VERSION = os.getenv('OKEYX_VERSION', '20.11.15')


def build_info() -> dict:
    """Render'ın otomatik verdiği ortam değişkenlerinden çalışan kodun kimliği.
    Render dışında (yerel/test) commit 'unknown' döner."""
    commit = (os.getenv('RENDER_GIT_COMMIT') or os.getenv('GIT_COMMIT') or '').strip()
    return {
        'commit': commit or 'unknown',
        'commit_short': commit[:7] if commit else 'unknown',
        'branch': (os.getenv('RENDER_GIT_BRANCH') or '').strip() or 'unknown',
        'service': (os.getenv('RENDER_SERVICE_NAME') or '').strip() or 'local',
        'service_id': (os.getenv('RENDER_SERVICE_ID') or '').strip(),
        'host': (os.getenv('RENDER_EXTERNAL_HOSTNAME') or '').strip(),
        'instance': (os.getenv('RENDER_INSTANCE_ID') or '').strip(),
        'app_version': APP_VERSION,
    }
