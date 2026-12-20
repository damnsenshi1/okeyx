"""Şans Salonu günlük hakkı istemci hesap anahtarı göndermediği için 401 alıyordu.
Hesap gerektiren her phase4/hesap POST çağrısı istemcide kimlik başlığı taşımalı."""
import re
from pathlib import Path

API = Path(__file__).resolve().parents[2] / 'mobile' / 'lib' / 'features' / 'lobby' / 'lobby_api.dart'


def test_every_phase4_post_sends_auth():
    src = API.read_text(encoding='utf-8')
    missing = []
    for m in re.finditer(r"_(post|put|delete)\(\s*'(/api/(?:phase4|account|social)[^']*)'", src):
        seg = src[m.start():m.start() + 500]
        call = seg[:seg.find(');')]
        if 'headers' not in call and 'account_token' not in call:
            missing.append(m.group(2))
    assert not missing, missing


def test_salon_claim_has_no_tight_timeout():
    src = API.read_text(encoding='utf-8')
    body = src[src.index('claimSalonDaily()'):src.index('claimSalonDaily()') + 500]
    assert 'milliseconds: 900' not in body and '_authHeaders' in body
