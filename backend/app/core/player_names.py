"""Oyuncu adı kuralları (sahip isteği 29.12.2026): aynı ad iki hesapta olamaz.

Karşılaştırma anahtarı büyük-küçük harfi, Türkçe harf farkını, aksanı, boşluğu
ve işaretleri yok sayar; Kiril/Yunan benzer harfler Latin karşılığına çevrilir.
"""
from __future__ import annotations
import re
import unicodedata
from functools import lru_cache
from app.core.textfilter import find_profanity_spans

MIN_LEN = 2
MAX_LEN = 24
BOT_NAMES = ('Mert', 'Ayşe', 'Kemal', 'Eylül', 'Deniz', 'Zeynep', 'Emre', 'Elif')
# Numara almamış geçici adlar: kimseye ait sayılmaz.
GENERIC = {'', 'oyuncu', 'misafir', 'guest', 'player', 'silinenoyuncu', 'boskoltuk', 'sen', 'okeyx'}
# Bununla BAŞLAYAN adlar yalnız sahibindedir / hiç verilmez.
_RESERVED_PREFIX = ('senshi', 'okeyx', 'admin', 'moderator', 'yonetici', 'yetkili', 'destek', 'support', 'sistem', 'kurucu')
_LOOKALIKE = str.maketrans('аеорсухіјкмтвнαβειικνορτυχ', 'aeopcyxijkmtbhabeiiknoptux')


@lru_cache(maxsize=50000)
def name_key(name: str) -> str:
    s = (name or '').replace('İ', 'i').replace('I', 'i').casefold().replace('ı', 'i').translate(_LOOKALIKE)
    s = unicodedata.normalize('NFKD', s)
    plain = ''.join(c for c in s if c.isalnum())
    # Yalnız simgeden oluşan ad da kendi içinde karşılaştırılabilsin.
    return plain or re.sub(r'\s+', '', s)


def clean(name: str | None) -> str:
    """Görünmez karakterler ve fazla boşluk atılır."""
    s = ''.join(c for c in (name or '') if unicodedata.category(c) not in ('Cc', 'Cf', 'Cs', 'Co', 'Cn'))
    return ' '.join(s.split())[:MAX_LEN].strip()


def is_generic(name: str | None) -> bool:
    return name_key(name or '') in GENERIC


def is_auto(name: str | None) -> bool:
    """Oyuncunun kendi seçmediği ad: genel ya da numaralı (Misafir4821)."""
    return is_generic(name) or bool(re.fullmatch(r'(misafir|oyuncu)\d+', name_key(name or '')))


def is_reserved(name: str) -> bool:
    key = name_key(name)
    return key.startswith(_RESERVED_PREFIX) or key in {name_key(x) for x in BOT_NAMES}


def problem(name: str, *, owner: bool = False) -> str | None:
    """Ad biçim olarak uygun değilse sebebi."""
    if len(name) < MIN_LEN or sum(c.isalnum() for c in name) < MIN_LEN:
        return 'name_too_short'
    if find_profanity_spans(name):
        return 'name_not_allowed'
    if is_auto(name) or (is_reserved(name) and not owner):
        return 'name_reserved'
    return None
