"""Small, normalized catalog previews on a dedicated persistent volume."""
import hashlib
import io
import os
from pathlib import Path
import re
import tempfile
import wave

from PIL import Image

TYPES = {'image': 'png', 'animation': 'gif', 'audio': 'wav'}
MAX_BYTES = 1024 * 1024


def root():
    path = Path(os.environ.get('OKEYX_CATALOG_MEDIA_DIR', ''))
    if not path.is_absolute() or not path.is_dir():
        raise RuntimeError('catalog_media_unconfigured')
    return path


def locate(name, kind=None):
    if not isinstance(name, str) or not re.fullmatch(r'[0-9a-f]{64}\.(png|gif|wav)', name):
        return None
    if kind and not name.endswith('.' + TYPES[kind]):
        return None
    path = root() / name
    return path if not path.is_symlink() and path.is_file() else None


def normalize(kind, raw):
    if kind not in TYPES or not 0 < len(raw) <= MAX_BYTES:
        raise ValueError('invalid_media')
    out = io.BytesIO()
    if kind == 'audio':
        with wave.open(io.BytesIO(raw), 'rb') as src:
            n, rate, channels = src.getnframes(), src.getframerate(), src.getnchannels()
            if not (8000 <= rate <= 48000 and 0 < n <= rate * 5 and
                    channels in (1, 2) and src.getsampwidth() == 2):
                raise ValueError('invalid_audio')
            samples = src.readframes(n)
            if len(samples) != n * channels * 2:
                raise ValueError('short_audio')
            with wave.open(out, 'wb') as dst:
                dst.setparams(src.getparams())
                dst.writeframes(samples)
    else:
        with Image.open(io.BytesIO(raw), formats=['PNG'] if kind == 'image' else ['GIF']) as src:
            if max(src.size) > 512:
                raise ValueError('image_size')
            if kind == 'image':
                frame = src.convert('RGBA')
                frame.info.clear()
                frame.save(out, format='PNG')
            else:
                frames, delays = [], []
                for i in range(41):
                    try:
                        src.seek(i)
                    except EOFError:
                        break
                    if i == 40 or max(src.size) > 512:
                        raise ValueError('animation_size')
                    frame = src.convert('RGBA')
                    frame.info.clear()
                    frames.append(frame)
                    delays.append(max(50, min(500, int(src.info.get('duration', 100)))))
                if len(frames) < 2:
                    raise ValueError('still_image')
                frames[0].save(out, format='GIF', save_all=True, append_images=frames[1:],
                               duration=delays, loop=0, disposal=2)
    if out.tell() > MAX_BYTES:
        raise ValueError('media_too_large')
    return out.getvalue()


def put(service, actor, kind, raw):
    service.require_staff(actor, 'economy')
    folder = root()
    try:
        data = normalize(kind, raw)
    except (ValueError, OSError, EOFError, wave.Error, Image.DecompressionBombError, SyntaxError, OverflowError):
        return {'ok': False, 'code': 'invalid_media'}
    name = hashlib.sha256(data).hexdigest() + '.' + TYPES[kind]
    with service.store._lock:
        if not locate(name, kind):
            if sum(f.stat().st_size for f in folder.iterdir() if f.is_file()) + len(data) > 512 * MAX_BYTES:
                return {'ok':False, 'code':'media_quota'}
            with tempfile.NamedTemporaryFile(dir=folder, delete=False) as tmp:
                tmp.write(data)
            os.replace(tmp.name, folder / name)
        service._audit(actor, 'media_upload', media=name, size=len(data))
        service.store._save()
    return {'ok':True, 'media':name}
