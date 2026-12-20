"""Flutter varlık klasörleri özyinelemeli değildir: assets/fun/ yazmak
assets/fun/mascots/ altını pakete KOYMAZ. Evcil dost pozları bu yüzden hiç
yüklenmiyor, hep yedek resim görünüyordu. Görsel/ses içeren her klasör
pubspec'te tek tek bildirilmiş olmalı."""
from pathlib import Path

MOBILE = Path(__file__).resolve().parents[2] / 'mobile'
MEDIA = {'.webp', '.png', '.jpg', '.jpeg', '.gif', '.ogg', '.mp3', '.wav', '.json', '.riv', '.glb'}
SKIP = {'assets/fonts', 'assets/store/tiles_preview'}


def test_every_media_dir_declared():
    spec = (MOBILE / 'pubspec.yaml').read_text(encoding='utf-8')
    declared = {line.strip()[2:].strip().rstrip('/') for line in spec.splitlines() if line.strip().startswith('- assets/')}
    missing = []
    for d in sorted(p for p in (MOBILE / 'assets').rglob('*') if p.is_dir()):
        rel = d.relative_to(MOBILE).as_posix()
        if rel in SKIP:
            continue
        if any(f.suffix.lower() in MEDIA for f in d.iterdir() if f.is_file()) and rel not in declared:
            missing.append(rel)
    assert not missing, missing
