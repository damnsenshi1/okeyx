"""Masadaki sesli hazır replikler: mobil liste ile sunucu izin listesi aynı."""
import re
from pathlib import Path

from app.api.game import VOICE_LINES


def test_voice_lines_match_mobile_and_assets():
    root = Path(__file__).resolve().parents[2] / 'mobile'
    src = (root / 'lib/core/game_audio.dart').read_text(encoding='utf-8')
    block = src[src.index('static const voiceLines'):src.index('};', src.index('static const voiceLines'))]
    pairs = re.findall(r"'([^']+)': '(voice_[a-z]+)'", block)
    assert len(pairs) == 25
    assert {t for t, _ in pairs} == set(VOICE_LINES)
    for _, sid in pairs:
        assert (root / 'assets/sfx' / f'{sid}.ogg').exists(), sid
    # Eski sürümlerin gönderdiği replikler hâlâ geçerli
    for old in ('Hadi kardeşim, ağaç olduk!', 'Okey bende!', 'Son taş!', 'Eline sağlık!'):
        assert old in VOICE_LINES
