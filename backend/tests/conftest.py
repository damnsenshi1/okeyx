"""Ortak test ayarı: eski etkinlik testleri etkinlikleri AÇIK varsayar.
Üretimde etkinlikler varsayılan olarak kapalıdır (yönetimden açılır);
kapalı varsayılanı ayrıca test_v49_engagement.py doğrular."""
import os

os.environ.setdefault("OKEYX_EVENTS_DEFAULT_PAUSED", "0")
