"""Madde 10: mağazadaki her hediyenin kendi çizimi ve kendine özgü sesi var mı?"""
import re
from pathlib import Path

from app.services.account_store import GIFT_CATALOG

MOBILE = Path(__file__).resolve().parents[2] / 'mobile'


def _visible():
    return {k for k, r in GIFT_CATALOG.items() if not r.get('hidden')}


def test_every_gift_has_own_vector_art():
    src = (MOBILE / 'lib/widgets/gift_art.dart').read_text(encoding='utf-8')
    ids_block = src[src.index('static const ids = <String>{'):src.index('};', src.index('static const ids'))]
    ids = set(re.findall(r"'([a-z_]+)'", ids_block))
    missing = _visible() - ids
    assert not missing, f'çizimi olmayan hediye: {sorted(missing)}'
    for gid in _visible():
        assert f"case '{gid}'" in src, f'{gid} için çizim dalı yok'


def test_every_gift_has_unique_existing_sound():
    src = (MOBILE / 'lib/features/table/gift_fx.dart').read_text(encoding='utf-8')
    block = src[src.index('giftSoundEffects'):src.index('String giftSoundFor')]
    sounds = dict(re.findall(r"'([a-z_]+)': '([a-z_]+)'", block))
    missing = _visible() - set(sounds)
    assert not missing, f'sesi olmayan hediye: {sorted(missing)}'
    used = [sounds[g] for g in _visible()]
    dup = {s for s in used if used.count(s) > 1}
    assert not dup, f'aynı sesi paylaşan hediyeler: {dup}'
    for g in _visible():
        assert (MOBILE / 'assets/sfx' / f'{sounds[g]}.ogg').is_file(), f'{g}: {sounds[g]}.ogg yok'
