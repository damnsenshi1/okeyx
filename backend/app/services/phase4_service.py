from __future__ import annotations

from copy import deepcopy
from datetime import datetime, timedelta, timezone
import re
import hashlib
import secrets
import time
import uuid
from typing import Any

from app.services.account_store import AccountStore, _day_key, _now
from app.services import cup as cup_mod
from app.services.cup import maybe_drop, vip_daily_tickets
from app.services.chance_engine import (
    VOUCHERS, slot_catalog, spin_slot, horse_catalog, race, circus_catalog, circus_start, circus_finish,
    drop_catalog, play_drop, tower_catalog, tower_start, tower_choose, tower_cashout,
    scratch_catalog, play_scratch, guess_catalog, play_guess, ensure_pools, pools_view,
)


def _tier_curve(max_level: int = 200) -> list[dict[str, int]]:
    """Server-owned VIP curve. VIP 1 is intentionally a low-friction welcome tier."""
    out = [{"level": 0, "spend_minor": 0}]
    if max_level <= 0:
        return out
    out.append({"level": 1, "spend_minor": 499})
    total = 9_900
    if max_level >= 2:
        out.append({"level": 2, "spend_minor": total})
    for level in range(3, max_level + 1):
        step = 2_400 + (level - 2) * 120 + ((level - 1) // 10) * 600
        total += step
        out.append({"level": level, "spend_minor": total})
    return out


RTP_MIN=85.0
RTP_MAX=97.0

COSMETIC_CATEGORIES={"rack","tiles","cloth","music_kit","frame","avatar","title","sound_pack","victory_fx","spawn_fx","emoji_pack","badge","name_color","chat_fx"}
ELITE_MAX_LEVEL=80


def elite_thresholds(elite: dict) -> list[int]:
    """Elite eşikleri: yapılandırmadaki max_level kadar (en fazla 80). Liste kısaysa
    son adımı %18 büyüterek tamamlanır; mevcut 30 seviyenin eşikleri değişmez."""
    th=[int(x) for x in (elite.get("thresholds") or [])][:ELITE_MAX_LEVEL]
    want=max(1,min(ELITE_MAX_LEVEL,int(elite.get("max_level",len(th) or 30) or 30)))
    while len(th)<want:
        prev=th[-1] if th else 0
        step=(th[-1]-th[-2]) if len(th)>=2 else 1000
        th.append(int(round(prev+max(1000,step*1.18),-3)))
    return th[:want]

# VIP seviye hediyesi (sahip isteği 29.12.2026): her seviyede, o basamak için
# yapılan alışverişin kademe oranı kadarı hediye döner. %80'i altın, %20'si elmas.
# Kurlar mağaza paketlerinden: 80-180 TL paketlerinde 1 TL ~ 25.000 altın,
# 250 elmas 129,90 TL olduğundan 1 TL ~ 1,92 elmas.
VIP_GIFT_RATES = (.50, .60, .70, .80, .90, 1.0)
VIP_GOLD_PER_TRY = 25_000
VIP_GEMS_PER_TRY = 1.92
VIP_FIRST_GIFT = (250_000, 5)
# Her seviyenin kendi eşyası (sahip isteği 30.12.2026). Okey Pass'ın aylık
# setlerindeki ürünler burada yoktur; iki yol aynı eşyayı vermez.
VIP_ITEM_GIFTS = dict(enumerate((
    "frame_gold", "rack_walnut", "cloth_antrasit_izgara", "avatar_kahveci", "frame_crystal",
    "tiles_yesil_neon", "rack_ceviz", "frame_defne", "cloth_midnight", "rack_rosegold",
    "frame_neon", "avatar_zumrut_leyla", "cloth_obsidian", "rack_obsidian", "frame_ember",
    "spawn_mor", "frame_night", "victory_101", "cloth_royal", "rack_royal",
    "frame_laurel", "avatar_dede", "tiles_obsidian", "spawn_buz", "frame_royal",
    "badge_tac", "tiles_royal", "title_sultan", "victory_tac", "frame_tac_zumrut",
), start=1))
VIP_FIRST_ITEM_LEVELS = (5, 10)  # 1.1.49'da yalnız bu iki seviye eşya veriyordu
VIP_DAILY_COINS = (5_000, 10_000, 15_000, 20_000, 30_000, 40_000, 60_000, 80_000, 100_000, 150_000,
                   175_000, 200_000, 225_000, 250_000, 300_000, 350_000, 400_000, 450_000, 500_000, 600_000,
                   700_000, 800_000, 900_000, 1_000_000, 1_200_000, 1_400_000, 1_600_000, 1_800_000, 2_000_000, 2_500_000)


def _two_digits(value: float) -> int:
    """Okunaklı ödül: 10.800.000 -> 11.000.000, 346 -> 350."""
    n = int(round(value))
    if n < 100:
        return int(round(n / 10.0) * 10) if n >= 10 else n
    step = 10 ** (len(str(n)) - 2)
    return int((n + step // 2) // step * step)


def vip_daily_coins(level: int) -> int:
    return VIP_DAILY_COINS[min(level, len(VIP_DAILY_COINS)) - 1] if level > 0 else 0


def vip_ladder(elite: dict) -> list[dict[str, Any]]:
    """Her VIP seviyesi: gereken toplam TL, tek seferlik hediye, günlük altın."""
    per_try = max(.01, float(elite.get("points_per_try", 10) or 10))
    th = elite_thresholds(elite)
    rows = []
    for i, need in enumerate(th):
        level = i + 1
        if level == 1:
            coins, gems = VIP_FIRST_GIFT
        else:
            back = (need - th[i - 1]) / per_try * VIP_GIFT_RATES[min(i // 5, len(VIP_GIFT_RATES) - 1)]
            coins, gems = _two_digits(back * .8 * VIP_GOLD_PER_TRY), _two_digits(back * .2 * VIP_GEMS_PER_TRY)
        row = {"level": level, "spend_minor": int(round(need * 100 / per_try)), "coins": coins, "diamonds": gems, "daily_coins": vip_daily_coins(level), "daily_tickets": vip_daily_tickets(level)}
        if level in VIP_ITEM_GIFTS:
            row["item"] = VIP_ITEM_GIFTS[level]
        rows.append(row)
    return rows


def _store_visible(item:dict,now:int|None=None)->bool:
    """Mağazada satılabilir mi? Arşivlenen, pasif, gizli ya da satış
    penceresi dışındaki ürün satılmaz; sahipleri ürünü kullanmaya devam eder."""
    if item.get("store_hidden") or item.get("archived") or item.get("active") is False:return False
    t=int(now or time.time())
    if item.get("sale_starts_at") and int(item["sale_starts_at"])>t:return False
    if item.get("sale_ends_at") and int(item["sale_ends_at"])<=t:return False
    return True

def _effective_price(item:dict)->int:
    """İndirim uygulanmış mağaza fiyatı."""
    price=max(0,int(item.get("price",0) or 0))
    d=max(0,min(90,int(item.get("discount_percent",0) or 0)))
    return int(round(price*(100-d)/100)) if d else price

def _billing_products_view(cfg:dict)->list[dict]:
    """Satıştaki ürünler. ELITE 29.12.2026'da sahibin kararıyla kaldırıldı: iki
    ELITE ürünü de satılmaz, yalnız eski fişlerin doğrulaması için kayıtta durur."""
    products=[deepcopy(x) for x in cfg.get("billing_products",[]) if not str(x.get("sku","")).startswith("okeyx.elite.") and x.get("enabled",True)]
    if not bool((cfg.get("chance_controls") or {}).get("purchasable_tickets",False)):
        for product in products:
            product["slot_vouchers"]={}
    return products


# Aralık 2026 mağaza paketi (sahibin ürettiği görseller; madde 23): her
# kategoriye 5 yeni ürün. Görseller uygulamada assets/store altında.
STORE_PACK_2026_12 = [
    *[{"id": i, "category": "frame", "name": n, "currency": c, "price": p, "rarity": r} for i, n, c, p, r in (
        ("frame_defne", "Altın Defne Çerçeve", "coins", 45000, "rare"),
        ("frame_cini", "Osmanlı Çini Çerçeve", "coins", 60000, "epic"),
        ("frame_buz", "Buz Kristali Çerçeve", "diamonds", 45, "epic"),
        ("frame_alev", "Alev Halkası Çerçeve", "diamonds", 60, "epic"),
        ("frame_tac_zumrut", "Zümrüt Taç Çerçeve", "diamonds", 120, "legendary"))],
    *[{"id": i, "category": "cloth", "name": n, "currency": c, "price": p, "rarity": r} for i, n, c, p, r in (
        ("cloth_zumrut_kadife", "Zümrüt Kadife Örtü", "coins", 40000, "rare"),
        ("cloth_antrasit_izgara", "Antrasit Izgara Örtü", "coins", 40000, "rare"),
        ("cloth_turkuaz_cini", "Turkuaz Çini Örtü", "coins", 65000, "epic"),
        ("cloth_yildizli_gece", "Yıldızlı Gece Örtü", "diamonds", 50, "epic"),
        ("cloth_osmanli_bordo", "Osmanlı Bordo Örtü", "diamonds", 90, "legendary"))],
    *[{"id": i, "category": "rack", "name": n, "currency": c, "price": p, "rarity": r} for i, n, c, p, r in (
        ("rack_mese", "Açık Meşe Istaka", "coins", 30000, "common"),
        ("rack_ceviz", "Oymalı Ceviz Istaka", "coins", 50000, "rare"),
        ("rack_zumrut_kadife", "Zümrüt Kadife Istaka", "coins", 70000, "epic"),
        ("rack_gumus", "Gümüş Işıltı Istaka", "diamonds", 55, "epic"),
        ("rack_ejder", "Kızıl Ejder Istaka", "diamonds", 100, "legendary"))],
    *[{"id": i, "category": "avatar", "name": n, "currency": c, "price": p, "rarity": r} for i, n, c, p, r in (
        ("avatar_kahveci", "Kahvehane Ustası", "coins", 35000, "rare"),
        ("avatar_genc", "Genç Usta", "coins", 35000, "rare"),
        ("avatar_beyefendi", "Beyefendi", "coins", 55000, "epic"),
        ("avatar_zeyna", "Zeyna", "diamonds", 50, "epic"),
        ("avatar_dede", "Bilge Dede", "diamonds", 60, "epic"))],
    *[{"id": i, "category": "title", "name": n, "currency": c, "price": p, "rarity": r} for i, n, c, p, r in (
        ("title_zumrut", "Zümrüt Usta", "coins", 30000, "rare"),
        ("title_turkuaz", "Turkuaz Şah", "coins", 30000, "rare"),
        ("title_lacivert", "Gece Kartalı", "coins", 50000, "epic"),
        ("title_yakut", "Yakut Yürek", "diamonds", 40, "epic"),
        ("title_sultan", "Masa Sultanı", "diamonds", 90, "legendary"))],
    *[{"id": i, "category": "badge", "name": n, "currency": c, "price": p, "rarity": r, "emoji": e} for i, n, c, p, r, e in (
        ("badge_yonca", "Şans Yoncası", "coins", 20000, "common", "🍀"),
        ("badge_yildiz", "Gümüş Yıldız", "coins", 30000, "rare", "⭐"),
        ("badge_simsek", "Alev Kalkan", "coins", 45000, "rare", "⚡"),
        ("badge_okey101", "101 Madalyası", "diamonds", 35, "epic", "🏅"),
        ("badge_tac", "Mor Taç", "diamonds", 70, "legendary", "👑"))],
    *[{"id": i, "category": "spawn_fx", "name": n, "currency": c, "price": p, "rarity": r} for i, n, c, p, r in (
        ("spawn_yesil", "Zümrüt Girdap", "coins", 40000, "rare"),
        ("spawn_altin", "Altın Halka", "coins", 55000, "epic"),
        ("spawn_mor", "Mor Şimşek", "diamonds", 45, "epic"),
        ("spawn_ates", "Ateş Halkası", "diamonds", 60, "epic"),
        ("spawn_buz", "Buz Kristali", "diamonds", 80, "legendary"))],
    *[{"id": i, "category": "victory_fx", "name": n, "currency": c, "price": p, "rarity": r} for i, n, c, p, r in (
        ("victory_kupa", "Altın Kupa", "coins", 50000, "rare"),
        ("victory_kart", "Kart Patlaması", "coins", 50000, "rare"),
        ("victory_101", "101 Işıltısı", "diamonds", 50, "epic"),
        ("victory_tac", "Taç Giyme", "diamonds", 90, "legendary"))],
    *[{"id": i, "category": "chat_fx", "name": n, "currency": c, "price": p, "rarity": r} for i, n, c, p, r in (
        ("chat_fx_kalp", "Kalpli Balon", "coins", 15000, "common"),
        ("chat_fx_parti", "Parti Balonu", "coins", 20000, "common"),
        ("chat_fx_kahkaha", "Kahkaha Balonu", "coins", 25000, "rare"),
        ("chat_fx_simsek", "Şimşek Balonu", "diamonds", 25, "epic"),
        ("chat_fx_okey101", "101 Balonu", "diamonds", 40, "epic"))],
    {"id": "emoji_okx", "category": "emoji_pack", "name": "OkeyX Maskot Çıkartmaları", "currency": "diamonds", "price": 35, "rarity": "epic"},
    *[{"id": i, "category": "sound_pack", "name": n, "currency": c, "price": p, "rarity": r} for i, n, c, p, r in (
        ("sound_zil", "Altın Zil Sesleri", "coins", 25000, "rare"),
        ("sound_davul", "Davul Sesleri", "coins", 25000, "rare"),
        ("sound_hoparlor", "Bas Hoparlör Sesleri", "coins", 35000, "rare"),
        ("sound_gramofon", "Gramofon Sesleri", "diamonds", 30, "epic"),
        ("sound_8bit", "8-Bit Konsol Sesleri", "diamonds", 30, "epic"))],
]


# Okey Pass (sahip kararı 29.12.2026): her ay yeni sezon, 30 seviye, iki sıra ödül.
# Toplam: ücretsiz 1,28 milyon altın + 30 elmas + 3 kupa bileti + 2 kozmetik; Pass
# 10 milyon altın + 200 elmas + 10 kupa bileti + 6 kozmetik. "@x" o ayın kozmetiğidir.
# Hiçbir yerde harcanamayan eski "tickets" 30.12.2026'da kaldırıldı.
def _pass_lane(coins: dict[int, int], gems: dict[int, int], tickets: dict[int, int], items: dict[int, str]) -> dict[str, dict[str, Any]]:
    out: dict[str, dict[str, Any]] = {}
    for level in range(1, 31):
        row: dict[str, Any] = {}
        if level in coins: row["coins"] = coins[level] * 1000
        if level in gems: row["diamonds"] = gems[level]
        if level in tickets: row["cup_tickets"] = tickets[level]
        if level in items: row["item"] = items[level]
        out[str(level)] = row
    return out


_PASS_FREE = _pass_lane(
    dict(zip((1, 2, 4, 6, 7, 8, 9, 11, 12, 14, 16, 17, 18, 19, 21, 22, 24, 26, 27, 29),
             (20, 20, 25, 30, 30, 40, 40, 50, 50, 60, 60, 70, 70, 80, 80, 90, 100, 110, 125, 130))),
    {5: 3, 10: 5, 20: 7, 25: 10, 28: 5}, {3: 1, 13: 1, 23: 1}, {15: "@free2", 30: "@free"})
_PASS_PREMIUM = _pass_lane(
    dict(zip((1, 5, 8, 11, 15, 19, 22, 25, 26, 28), (200, 350, 500, 700, 850, 1000, 1200, 1400, 1600, 2200))),
    {3: 10, 6: 15, 10: 20, 13: 15, 17: 20, 20: 30, 24: 25, 27: 25, 29: 40},
    {2: 2, 9: 2, 12: 2, 16: 2, 23: 2},
    {4: "@fx", 7: "@frame", 14: "@cloth", 18: "@avatar", 21: "@tiles", 30: "@rack"})
_PASS_LEGACY = {  # 2026-S1: açılış sezonunun oynanmış seviyeleri bu tablodan ödenir
    "free_rewards": {
        "1": {"coins": 2_500}, "3": {"coins": 20_000}, "5": {"coins": 6_000}, "8": {"coins": 5000},
        "10": {"diamonds": 8}, "15": {"coins": 12_000}, "20": {"coins": 40_000}, "25": {"diamonds": 15}, "30": {"item": "tiles_marble"},
    },
    "premium_rewards": {
        "1": {"diamonds": 5}, "2": {"coins": 5_000}, "4": {"item": "avatar_fox"}, "6": {"diamonds": 8},
        "10": {"item": "rack_obsidian"}, "12": {"coins": 15_000}, "18": {"diamonds": 15}, "22": {"item": "cloth_bosphorus"},
        "26": {"coins": 100_000}, "30": {"item": "rack_neon", "diamonds": 30},
    },
}
# Her ayın kozmetikleri: (çerçeve, örtü, taş, ıstaka, ücretsiz yolun son ödülü)
_PASS_SETS = (
    ("frame_buz", "cloth_ice", "tiles_ice", "rack_ice", "tiles_marble"),
    ("frame_sakura", "cloth_sakura", "tiles_sakura", "rack_sakura", "cloth_kadife_kirmizi"),
    ("frame_tulip", "cloth_osmanli_bordo", "tiles_sedef", "rack_mese", "rack_cherry"),
    ("frame_emerald", "cloth_zumrut_kadife", "tiles_zumrut_mermer", "rack_zumrut_kadife", "cloth_kadife_yesil"),
    ("frame_cini", "cloth_turkuaz_cini", "tiles_jade", "rack_emerald", "tiles_lavender"),
    ("frame_ocean", "cloth_ocean", "tiles_bosphorus", "rack_ocean", "cloth_kadife_lacivert"),
    ("frame_alev", "cloth_ember", "tiles_ember", "rack_ember", "cloth_desert"),
    ("frame_galaxy", "cloth_yildizli_gece", "tiles_midnight", "rack_bosphorus", "frame_mint"),
    ("frame_wings", "cloth_sunset", "tiles_rosegold", "rack_gumus", "tiles_ceviz"),
    ("frame_crescent", "cloth_bosphorus", "tiles_carbon", "rack_marble", "rack_mese"),
    ("frame_lightning", "cloth_neon", "tiles_neon", "rack_neon", "cloth_kadife_mor"),
    ("frame_dragon", "cloth_wine", "tiles_obsidyen_altin", "rack_ejder", "frame_nazar"),
)
# Aynı ayın üç küçük eşyası: (karakter, efekt/rozet/unvan, ücretsiz yolun 15. seviyesi)
_PASS_EXTRAS = (
    ("avatar_genc", "victory_kupa", "chat_fx_kalp"),
    ("avatar_kalpli_ayla", "spawn_yesil", "chat_fx_parti"),
    ("avatar_beyefendi", "victory_kart", "chat_fx_kahkaha"),
    ("avatar_yoncali_melis", "spawn_altin", "badge_yonca"),
    ("avatar_fesli_dede", "badge_yildiz", "chat_fx_begeni"),
    ("avatar_kulaklikli_baran", "title_turkuaz", "chat_fx_soru"),
    ("avatar_havali_kerem", "spawn_ates", "emoji_ikram"),
    ("avatar_zeyna", "title_yakut", "chat_fx_yaziyor"),
    ("avatar_kasketli_usta", "badge_simsek", "chat_fx_uzgun"),
    ("avatar_kurdeleli_selin", "emoji_okx", "title_lacivert"),
    ("avatar_hayalperest_derya", "badge_okey101", "chat_fx_ofkeli"),
    ("emoji_leylacan", "title_zumrut", "emoji_kemal"),
)
_MONTHS = ("Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık")


def pass_season(now: int | None = None) -> dict[str, Any]:
    """Türkiye saatine göre bu ayın sezonu. İlk sezon Ocak 2027'dir: yayına
    Aralık'ın son günlerinde alındığından iki günlük sezon açılmaz."""
    local = datetime.fromtimestamp(int(now or _now()), timezone(timedelta(hours=3)))
    year, month = max((local.year, local.month), (2027, 1))
    end = datetime(year + month // 12, month % 12 + 1, 1, tzinfo=timezone(timedelta(hours=3)))
    turn = (month - 1 + (year - 2027)) % 12
    names = dict(zip(("@frame", "@cloth", "@tiles", "@rack", "@free", "@avatar", "@fx", "@free2"), _PASS_SETS[turn] + _PASS_EXTRAS[turn]))
    return {"season_id": f"{year}-{month:02d}", "title": f"{_MONTHS[month - 1]} Sezonu", "ends_at": int(end.timestamp()), "items": names}


def _pass_items_of(season_id: str) -> dict[str, str]:
    year, month = (int(x) for x in season_id.split("-"))
    return pass_season(int(datetime(year, month, 15, tzinfo=timezone.utc).timestamp()))["items"]


DEFAULT_PHASE4_CONFIG: dict[str, Any] = {
    "version": 1,
    "economy_test_mode": True,
    "billing_enabled": True,
    "ads_enabled": True,
    "interstitial_every_matches": 3,
    "interstitial_min_seconds": 240,
    "rewarded_daily_limit": 8,
    "rewarded_cooldown_seconds": 180,
    "rewarded_coin_amount": 25_000,  # sahip: "şimdilik 25k altın reklamı" (20.12.2026)
    "rewarded_ticket_amount": 1,
    # Reklam karşılığı elmas (madde 24F). Miktar sahip onayı ve ekonomi
    # analizinden sonra panelden açılır; 0 = kapalı (istemci seçeneği göstermez).
    "rewarded_diamond_amount": 2,  # sahip onayı 20.12.2026
    "rewarded_diamond_daily_limit": 5,
    "vip": {
        "max_level": 200,
        "thresholds": _tier_curve(200),
        "daily_coin_base": 1_000,
        "daily_coin_per_level": 150,
        "daily_ticket_every_levels": 10,
        "extra_wheel_every_levels": 20,
        "extra_task_every_levels": 25,
        "no_rule_advantage": True,
    },
    "chance_controls": {"enabled": True, "purchasable_tickets": False, "chip_multiplier": True},
    # OKEYX ELITE (VIP 1-30): yalnız gerçek para alışverişi puan kazandırır.
    # Ücretsiz ödüller ve oyun içi altın puan vermez; oyun kuralına avantaj yok.
    "elite": {
        "enabled": True,
        "points_per_try": 10,
        "thresholds": [0, 1000, 3000, 6000, 10000, 16000, 25000, 40000, 60000, 85000,
                       115000, 150000, 195000, 250000, 320000, 400000, 500000, 620000, 760000, 920000,
                       1100000, 1320000, 1580000, 1880000, 2250000, 2700000, 3250000, 3900000, 4700000, 5700000],
        "tiers": [
            {"name": "Bronze", "from": 1, "to": 5},
            {"name": "Silver", "from": 6, "to": 10},
            {"name": "Gold", "from": 11, "to": 15},
            {"name": "Platinum", "from": 16, "to": 20},
            {"name": "Diamond", "from": 21, "to": 25},
            {"name": "Legend", "from": 26, "to": 30},
            # 20.11.24: 80 seviyeye kadar genişleyebilir yapı (max_level ile açılır).
            {"name": "Mythic", "from": 31, "to": 40},
            {"name": "Titan", "from": 41, "to": 50},
            {"name": "Immortal", "from": 51, "to": 60},
            {"name": "Celestial", "from": 61, "to": 70},
            {"name": "Eternal", "from": 71, "to": 80},
        ],
        "max_level": 30,
    },
    "billing_products": [
        {"sku":"okeyx.gold.50000","kind":"consumable","title":"750.000 Altın","coins":750000,"diamonds":0,"slot_vouchers":{},"price_hint":"₺39,90","value_label":"BAŞLANGIÇ","first_purchase":False},
        {"sku":"okeyx.gold.180000","kind":"consumable","title":"2.000.000 Altın","coins":2000000,"diamonds":0,"slot_vouchers":{},"price_hint":"₺79,90","value_label":"DAHA ÇOK ALTIN","first_purchase":False},
        {"sku":"okeyx.gold.500000","kind":"consumable","title":"5.000.000 Altın","coins":5000000,"diamonds":0,"slot_vouchers":{},"price_hint":"₺179,90","value_label":"AVANTAJLI","first_purchase":False},
        {"sku":"okeyx.gold.1200000","kind":"consumable","title":"15.000.000 Altın","coins":15000000,"diamonds":0,"slot_vouchers":{},"price_hint":"₺449,90","value_label":"SÜPER DEĞER","first_purchase":False},
        {"sku":"okeyx.gold.3000000","kind":"consumable","title":"50.000.000 Altın","coins":50000000,"diamonds":0,"slot_vouchers":{},"price_hint":"₺999,90","value_label":"EN İYİ DEĞER","first_purchase":False},
        {"sku":"okeyx.diamond.80","kind":"consumable","title":"80 Elmas","coins":0,"diamonds":80,"slot_vouchers":{},"price_hint":"₺49,90","first_purchase":False},
        {"sku":"okeyx.diamond.250","kind":"consumable","title":"250 Elmas","coins":0,"diamonds":250,"slot_vouchers":{},"price_hint":"₺129,90","value_label":"DAHA AVANTAJLI","first_purchase":False},
        {"sku":"okeyx.diamond.600","kind":"consumable","title":"600 Elmas","coins":0,"diamonds":600,"slot_vouchers":{},"price_hint":"₺279,90","value_label":"EN İYİ DEĞER","first_purchase":False},
        {"sku":"okeyx.starter.1","kind":"consumable","title":"Hoş Geldin VIP Paketi","coins":300000,"diamonds":10,"slot_vouchers":{},"inventory":["frame_founder"],"price_hint":"₺9,99","first_purchase":True},
        {"sku":"okeyx.daily.300k","kind":"consumable","title":"Günlük Mini","coins":500000,"diamonds":0,"slot_vouchers":{},"price_hint":"₺19,99","first_purchase":False,"daily_offer":True},
        {"sku":"okeyx.daily.400k","kind":"consumable","title":"Günlük Plus","coins":1000000,"diamonds":15,"slot_vouchers":{},"price_hint":"₺39,99","first_purchase":False,"daily_offer":True},
        {"sku":"okeyx.daily.1m","kind":"consumable","title":"Günlük Mega","coins":2250000,"diamonds":40,"slot_vouchers":{},"price_hint":"₺79,99","first_purchase":False,"daily_offer":True},
        {"sku":"okeyx.elite.monthly","kind":"subscription","title":"ELITE Üyelik • 30 Gün","coins":0,"diamonds":0,"slot_vouchers":{},"elite_days":30,"price_hint":"₺129,90","value_label":"ELITE","first_purchase":False},
        {"sku":"okeyx.elite.month","kind":"consumable","title":"ELITE 30 Gün (eski fiş)","coins":0,"diamonds":0,"slot_vouchers":{},"elite_days":30,"price_hint":"₺99,90","enabled":False,"first_purchase":False},
        {"sku":"okeyx.pass.s1","kind":"consumable","title":"Okey Pass","coins":0,"diamonds":0,"slot_vouchers":{},"premium_pass":True,"price_hint":"₺99,90","first_purchase":False},
        {"sku":"okeyx.ticket.3","kind":"consumable","title":"3 Kupa Bileti","coins":0,"diamonds":0,"cup_tickets":3,"slot_vouchers":{},"price_hint":"₺29,90","first_purchase":False},
        {"sku":"okeyx.ticket.10","kind":"consumable","title":"10 Kupa Bileti","coins":0,"diamonds":0,"cup_tickets":10,"slot_vouchers":{},"price_hint":"₺79,90","value_label":"DAHA UYGUN","first_purchase":False},
        {"sku":"okeyx.ticket.25","kind":"consumable","title":"25 Kupa Bileti","coins":0,"diamonds":0,"cup_tickets":25,"slot_vouchers":{},"price_hint":"₺169,90","value_label":"AVANTAJLI","first_purchase":False},
        {"sku":"okeyx.cosmetic.obsidian","kind":"non_consumable","title":"Obsidyen Kozmetik Seti","coins":0,"diamonds":0,"slot_vouchers":{},"price_hint":"₺79,90","inventory":["rack_obsidian","tiles_obsidian","cloth_obsidian"],"first_purchase":False},
        {"sku":"okeyx.cosmetic.royal","kind":"non_consumable","title":"Kraliyet Kozmetik Seti","coins":0,"diamonds":0,"slot_vouchers":{},"price_hint":"₺129,90","inventory":["rack_royal","tiles_royal","cloth_royal","frame_royal"],"first_purchase":False},
    ],
    "offers": [
        {"id":"welcome_72h","sku":"okeyx.starter.1","title":"VIP'E HOŞ GELDİN","badge":"VIP 1 • TEK SEFER","duration_seconds":72*3600,"enabled":True},
        {"id":"daily_mini","sku":"okeyx.daily.300k","title":"GÜNLÜK MİNİ","badge":"BUGÜNE ÖZEL","daily":True,"enabled":True},
        {"id":"daily_plus","sku":"okeyx.daily.400k","title":"GÜNLÜK PLUS","badge":"GÜNÜN FIRSATI","daily":True,"enabled":True},
        {"id":"daily_mega","sku":"okeyx.daily.1m","title":"GÜNLÜK MEGA","badge":"EN İYİ DEĞER","daily":True,"enabled":True},
    ],
    "cosmetics": [
        {"id": "rack_classic", "category": "rack", "name": "Klasik Gri Kadife", "currency": "coins", "price": 0, "rarity": "common", "default": True},
        {"id": "rack_walnut", "category": "rack", "name": "Anadolu Cevizi", "currency": "coins", "price": 32000, "rarity": "common"},
        {"id": "rack_sakura", "category": "rack", "name": "Sakura Istaka", "currency": "coins", "price": 42000, "rarity": "rare"},
        {"id": "rack_bosphorus", "category": "rack", "name": "Boğaz Turkuazı", "currency": "coins", "price": 58000, "rarity": "rare"},
        {"id": "rack_obsidian", "category": "rack", "name": "Obsidyen Istaka", "currency": "diamonds", "price": 45, "rarity": "epic"},
        {"id": "rack_neon", "category": "rack", "name": "Neon İstanbul", "currency": "diamonds", "price": 65, "rarity": "legendary"},
        {"id": "rack_royal", "category": "rack", "name": "Kraliyet Altını", "currency": "diamonds", "price": 80, "rarity": "legendary"},
        {"id": "rack_ice", "category": "rack", "name": "Buz Kristali", "currency": "coins", "price": 72000, "rarity": "epic"},
        {"id": "rack_ember", "category": "rack", "name": "Kor Ateşi", "currency": "coins", "price": 88000, "rarity": "epic"},
        {"id": "rack_marble", "category": "rack", "name": "Mermer Salon", "currency": "diamonds", "price": 55, "rarity": "epic"},
        {"id": "tiles_classic", "category": "tiles", "name": "Klasik Fildişi", "currency": "coins", "price": 0, "rarity": "common", "default": True},
        {"id": "tiles_marble", "category": "tiles", "name": "Mermer Taşlar", "currency": "coins", "price": 36000, "rarity": "common"},
        {"id": "tiles_neon", "category": "tiles", "name": "Neon Taşlar", "currency": "coins", "price": 52000, "rarity": "rare"},
        {"id": "tiles_royal", "category": "tiles", "name": "Kraliyet Taşları", "currency": "diamonds", "price": 95, "rarity": "legendary"},
        {"id": "tiles_midnight", "category": "tiles", "name": "Gece Taşları", "currency": "diamonds", "price": 55, "rarity": "epic"},
        {"id": "tiles_sakura", "category": "tiles", "name": "Sakura Taşları", "currency": "coins", "price": 61000, "rarity": "rare"},
        {"id": "tiles_ice", "category": "tiles", "name": "Buz Taşları", "currency": "coins", "price": 75000, "rarity": "epic"},
        {"id": "tiles_ember", "category": "tiles", "name": "Kor Taşları", "currency": "diamonds", "price": 70, "rarity": "epic"},
        {"id": "tiles_bosphorus", "category": "tiles", "name": "Boğaz Taşları", "currency": "coins", "price": 68000, "rarity": "epic"},
        {"id": "tiles_carbon", "category": "tiles", "name": "Karbon Taşlar", "currency": "diamonds", "price": 85, "rarity": "legendary"},
        {"id": "cloth_green", "category": "cloth", "name": "Turnuva Yeşili", "currency": "coins", "price": 0, "rarity": "common", "default": True},
        {"id": "cloth_bosphorus", "category": "cloth", "name": "Boğaz Gecesi", "currency": "coins", "price": 45000, "rarity": "rare"},
        {"id": "cloth_midnight", "category": "cloth", "name": "Gece Mavisi", "currency": "coins", "price": 52000, "rarity": "rare"},
        {"id": "cloth_royal", "category": "cloth", "name": "Kraliyet Lacivert", "currency": "diamonds", "price": 70, "rarity": "legendary"},
        {"id": "cloth_sunset", "category": "cloth", "name": "Ege Gün Batımı", "currency": "coins", "price": 60000, "rarity": "rare"},
        {"id": "cloth_sakura", "category": "cloth", "name": "Sakura Bahçesi", "currency": "coins", "price": 68000, "rarity": "epic"},
        {"id": "cloth_obsidian", "category": "cloth", "name": "Obsidyen Salon", "currency": "diamonds", "price": 50, "rarity": "epic"},
        {"id": "cloth_ice", "category": "cloth", "name": "Kutup Işığı", "currency": "coins", "price": 76000, "rarity": "epic"},
        {"id": "cloth_ember", "category": "cloth", "name": "Kor Kırmızısı", "currency": "diamonds", "price": 65, "rarity": "epic"},
        {"id": "cloth_neon", "category": "cloth", "name": "Neon Gece", "currency": "diamonds", "price": 90, "rarity": "legendary"},
        {"id": "frame_none", "category": "frame", "name": "Çerçevesiz", "currency": "coins", "price": 0, "rarity": "common", "default": True},
        {"id": "frame_mint", "category": "frame", "name": "Mint Halka", "currency": "coins", "price": 18000, "rarity": "common"},
        {"id": "frame_gold", "category": "frame", "name": "Altın Çerçeve", "currency": "coins", "price": 35000, "rarity": "rare"},
        {"id": "frame_bosphorus", "category": "frame", "name": "Boğaz Işığı", "currency": "coins", "price": 42000, "rarity": "rare"},
        {"id": "frame_sakura", "category": "frame", "name": "Sakura Çiçeği", "currency": "coins", "price": 52000, "rarity": "epic"},
        {"id": "frame_neon", "category": "frame", "name": "Neon Halo", "currency": "diamonds", "price": 40, "rarity": "epic"},
        {"id": "frame_royal", "category": "frame", "name": "Kraliyet Tacı", "currency": "diamonds", "price": 65, "rarity": "legendary"},
        {"id": "frame_ice", "category": "frame", "name": "Buz Çemberi", "currency": "coins", "price": 58000, "rarity": "epic"},
        {"id": "frame_ember", "category": "frame", "name": "Kor Çemberi", "currency": "diamonds", "price": 50, "rarity": "epic"},
        {"id": "frame_dragon", "category": "frame", "name": "Ejderha Halkası", "currency": "diamonds", "price": 85, "rarity": "legendary"},
        {"id": "frame_veteran", "category": "frame", "name": "101 Veteranı", "currency": "coins", "price": 101000, "rarity": "legendary"},
        # 1.0.2: yeni seçenekler (çerçeveler 3D, temalar, isim renkleri, unvanlar)
        {"id": "frame_tulip", "category": "frame", "name": "Lale Bahçesi", "currency": "coins", "price": 46000, "rarity": "rare"},
        {"id": "frame_nazar", "category": "frame", "name": "Nazar Boncuğu", "currency": "coins", "price": 38000, "rarity": "rare"},
        {"id": "frame_emerald", "category": "frame", "name": "Zümrüt Taç", "currency": "diamonds", "price": 60, "rarity": "epic"},
        {"id": "frame_ocean", "category": "frame", "name": "Okyanus İncisi", "currency": "coins", "price": 54000, "rarity": "epic"},
        {"id": "frame_night", "category": "frame", "name": "Yıldızlı Gece", "currency": "coins", "price": 50000, "rarity": "epic"},
        {"id": "frame_crystal", "category": "frame", "name": "Kristal Saray", "currency": "diamonds", "price": 70, "rarity": "epic"},
        {"id": "frame_laurel", "category": "frame", "name": "Zafer Defnesi", "currency": "coins", "price": 64000, "rarity": "epic"},
        {"id": "frame_lightning", "category": "frame", "name": "Şimşek Halkası", "currency": "diamonds", "price": 55, "rarity": "epic"},
        {"id": "frame_crescent", "category": "frame", "name": "Ay Yıldız", "currency": "coins", "price": 19230, "rarity": "rare"},
        {"id": "frame_cini", "category": "frame", "name": "İznik Çinisi", "currency": "diamonds", "price": 75, "rarity": "legendary"},
        {"id": "frame_galaxy", "category": "frame", "name": "Galaksi", "currency": "diamonds", "price": 90, "rarity": "legendary"},
        {"id": "frame_wings", "category": "frame", "name": "Altın Kanatlar", "currency": "diamonds", "price": 120, "rarity": "legendary"},
        {"id": "rack_emerald", "category": "rack", "name": "Zümrüt Istaka", "currency": "coins", "price": 56000, "rarity": "rare"},
        {"id": "rack_rosegold", "category": "rack", "name": "Pembe Altın", "currency": "diamonds", "price": 60, "rarity": "epic"},
        {"id": "rack_ocean", "category": "rack", "name": "Okyanus Istaka", "currency": "coins", "price": 62000, "rarity": "epic"},
        {"id": "rack_cherry", "category": "rack", "name": "Vişne Ağacı", "currency": "coins", "price": 38000, "rarity": "common"},
        {"id": "tiles_jade", "category": "tiles", "name": "Yeşim Taşlar", "currency": "coins", "price": 64000, "rarity": "epic"},
        {"id": "tiles_rosegold", "category": "tiles", "name": "Pembe Altın Taşlar", "currency": "diamonds", "price": 65, "rarity": "epic"},
        {"id": "tiles_lavender", "category": "tiles", "name": "Lavanta Taşlar", "currency": "coins", "price": 48000, "rarity": "rare"},
        {"id": "tiles_obsidian", "category": "tiles", "name": "Obsidyen Taşlar", "currency": "diamonds", "price": 90, "rarity": "legendary"},
        {"id": "cloth_emerald", "category": "cloth", "name": "Zümrüt Kadife", "currency": "coins", "price": 54000, "rarity": "rare"},
        {"id": "cloth_wine", "category": "cloth", "name": "Şarap Bordosu", "currency": "coins", "price": 58000, "rarity": "rare"},
        {"id": "cloth_ocean", "category": "cloth", "name": "Derin Okyanus", "currency": "diamonds", "price": 55, "rarity": "epic"},
        {"id": "cloth_desert", "category": "cloth", "name": "Çöl Kumu", "currency": "coins", "price": 46000, "rarity": "rare"},
        {"id": "name_turquoise", "category": "name_color", "name": "Turkuaz", "color": "#2EE6D6", "currency": "coins", "price": 40000, "rarity": "rare"},
        {"id": "name_orange", "category": "name_color", "name": "Portakal", "color": "#FF9A3C", "currency": "coins", "price": 40000, "rarity": "rare"},
        {"id": "name_lime", "category": "name_color", "name": "Fıstık Yeşili", "color": "#B6F24A", "currency": "coins", "price": 40000, "rarity": "rare"},
        {"id": "name_ice", "category": "name_color", "name": "Buz Mavisi", "color": "#A8ECFF", "currency": "coins", "price": 50000, "rarity": "rare"},
        {"id": "name_lavender", "category": "name_color", "name": "Lavanta", "color": "#C9A7FF", "currency": "coins", "price": 50000, "rarity": "rare"},
        {"id": "name_coral", "category": "name_color", "name": "Mercan", "color": "#FF7F6E", "currency": "diamonds", "price": 25, "rarity": "epic"},
        {"id": "title_canak", "category": "title", "name": "Çanak Kırıcı", "currency": "coins", "price": 45000, "rarity": "epic"},
        {"id": "title_indicator", "category": "title", "name": "Gösterge Avcısı", "currency": "coins", "price": 22000, "rarity": "common"},
        {"id": "title_kahvehane", "category": "title", "name": "Kahvehane Ağası", "currency": "coins", "price": 36000, "rarity": "rare"},
        {"id": "title_patient", "category": "title", "name": "Sabırlı Usta", "currency": "coins", "price": 20000, "rarity": "common"},
        {"id": "title_fast", "category": "title", "name": "Şimşek Eller", "currency": "coins", "price": 30000, "rarity": "rare"},
        {"id": "title_dove", "category": "title", "name": "Çift Kumrusu", "currency": "coins", "price": 28000, "rarity": "rare"},
        {"id": "title_king", "category": "title", "name": "Okey Kralı", "currency": "diamonds", "price": 80, "rarity": "legendary"},
        {"id": "title_sultan", "category": "title", "name": "Masanın Sultanı", "currency": "diamonds", "price": 100, "rarity": "legendary"},
        {"id": "frame_founder", "category": "frame", "name": "Kurucu Çerçevesi", "currency": "diamonds", "price": 9999, "rarity": "legendary", "store_hidden": True},
        {"id": "avatar_fox", "category": "avatar", "name": "Tilki", "currency": "coins", "price": 35000, "rarity": "common"},
        {"id": "avatar_samurai", "category": "avatar", "name": "Samuray", "currency": "diamonds", "price": 40, "rarity": "epic"},
        {"id": "avatar_cat", "category": "avatar", "name": "Masa Kedisi", "currency": "coins", "price": 42000, "rarity": "rare"},
        {"id": "avatar_phoenix", "category": "avatar", "name": "Anka", "currency": "diamonds", "price": 55, "rarity": "epic"},
        # Emoji packs are a standard entitlement, not store products. Every player
        # owns all four and can choose the active set from inventory.
        {"id": "emoji_cafe", "category": "emoji_pack", "name": "Kahvehane Klasikleri", "currency": "coins", "price": 0, "rarity": "common", "default": True, "standard_entitlement": True, "store_hidden": True},
        {"id": "emoji_party", "category": "emoji_pack", "name": "Kutlama Paketi", "currency": "coins", "price": 0, "rarity": "common", "standard_entitlement": True, "store_hidden": True},
        {"id": "emoji_troll", "category": "emoji_pack", "name": "Tatlı Troll Paketi", "currency": "coins", "price": 0, "rarity": "common", "standard_entitlement": True, "store_hidden": True},
        {"id": "emoji_neon", "category": "emoji_pack", "name": "Neon Reaksiyonlar", "currency": "coins", "price": 0, "rarity": "common", "standard_entitlement": True, "store_hidden": True},

        {"id": "sound_classic", "category": "sound_pack", "name": "Klasik Masa Sesleri", "currency": "coins", "price": 0, "rarity": "common", "default": True},
        {"id": "sound_retro", "category": "sound_pack", "name": "Retro Masa Sesleri", "currency": "diamonds", "price": 35, "rarity": "rare"},
        {"id": "sound_wood", "category": "sound_pack", "name": "Ahşap Taş Sesleri", "currency": "coins", "price": 48000, "rarity": "rare"},
        {"id": "sound_soft", "category": "sound_pack", "name": "Soft Studio Sesleri", "currency": "coins", "price": 52000, "rarity": "epic"},
        {"id": "music_kit_classic", "category": "music_kit", "name": "OkeyX Klasik", "currency": "coins", "price": 0, "rarity": "common", "default": True},
        {"id": "music_kit_istanbul", "category": "music_kit", "name": "Gece İstanbul", "currency": "diamonds", "price": 95, "rarity": "epic"},
        {"id": "music_kit_anadolu", "category": "music_kit", "name": "Anadolu Synth", "currency": "coins", "price": 88000, "rarity": "epic"},
        {"id": "music_kit_retro", "category": "music_kit", "name": "Retro Okey", "currency": "coins", "price": 62000, "rarity": "rare"},
        {"id": "music_kit_tokyo", "category": "music_kit", "name": "Tokyo Night", "currency": "diamonds", "price": 120, "rarity": "legendary"},
        {"id": "music_kit_ege", "category": "music_kit", "name": "Ege Akşamı", "currency": "coins", "price": 72000, "rarity": "rare"},
        {"id": "music_kit_bosphorus", "category": "music_kit", "name": "Boğaz Neon", "currency": "diamonds", "price": 75, "rarity": "epic"},
        {"id": "music_kit_arcade", "category": "music_kit", "name": "Arcade 101", "currency": "coins", "price": 68000, "rarity": "rare"},
        {"id": "music_kit_sakura", "category": "music_kit", "name": "Sakura Beat", "currency": "diamonds", "price": 90, "rarity": "epic"},
        {"id": "music_kit_finalboss", "category": "music_kit", "name": "Final Boss", "currency": "diamonds", "price": 140, "rarity": "legendary"},
        {"id": "music_kit_karadeniz", "category": "music_kit", "name": "Karadeniz Horonu", "currency": "coins", "price": 64000, "rarity": "rare"},
        {"id": "music_kit_arabesk", "category": "music_kit", "name": "Arabesk Gece", "currency": "coins", "price": 70000, "rarity": "rare"},
        {"id": "music_kit_rumeli", "category": "music_kit", "name": "Rumeli Bandosu", "currency": "coins", "price": 66000, "rarity": "rare"},
        {"id": "music_kit_kahvehane", "category": "music_kit", "name": "Kahvehane Sazı", "currency": "coins", "price": 52000, "rarity": "common"},
        {"id": "music_kit_lounge", "category": "music_kit", "name": "Lounge Caz", "currency": "diamonds", "price": 70, "rarity": "epic"},
        {"id": "music_kit_epic", "category": "music_kit", "name": "Destansı Zafer", "currency": "diamonds", "price": 110, "rarity": "legendary"},
        {"id": "music_kit_lofi", "category": "music_kit", "name": "Lo-fi Kahve", "currency": "coins", "price": 58000, "rarity": "rare"},
        {"id": "victory_fx_classic", "category": "victory_fx", "name": "Klasik Parıltı", "currency": "coins", "price": 0, "rarity": "common", "default": True},
        {"id": "victory_fx_gold", "category": "victory_fx", "name": "Altın Yağmuru", "currency": "diamonds", "price": 70, "rarity": "epic"},
        {"id": "victory_fx_mint", "category": "victory_fx", "name": "Mint Patlama", "currency": "coins", "price": 42000, "rarity": "rare"},
        {"id": "victory_fx_neon", "category": "victory_fx", "name": "Neon Dalga", "currency": "diamonds", "price": 55, "rarity": "epic"},
        {"id": "victory_fx_rose", "category": "victory_fx", "name": "Gül Yaprakları", "currency": "coins", "price": 65000, "rarity": "epic"},
        {"id": "victory_fx_ice", "category": "victory_fx", "name": "Buz Kırılması", "currency": "coins", "price": 72000, "rarity": "epic"},
        {"id": "victory_fx_ember", "category": "victory_fx", "name": "Kor Patlaması", "currency": "diamonds", "price": 80, "rarity": "legendary"},
        {"id": "victory_fx_crown", "category": "victory_fx", "name": "Şampiyon Tacı", "currency": "diamonds", "price": 110, "rarity": "legendary"},
        {"id": "spawn_classic", "category": "spawn_fx", "name": "Klasik Oturuş", "currency": "coins", "price": 0, "rarity": "common", "default": True},
        {"id": "spawn_lightning", "category": "spawn_fx", "name": "Şimşek Girişi", "currency": "coins", "price": 68000, "rarity": "epic"},
        {"id": "spawn_fire", "category": "spawn_fx", "name": "Alevler İçinde", "currency": "diamonds", "price": 70, "rarity": "legendary"},
        {"id": "spawn_royal", "category": "spawn_fx", "name": "Kraliyet Sahnesi", "currency": "diamonds", "price": 95, "rarity": "legendary"},
        {"id": "title_none", "category": "title", "name": "Unvansız", "currency": "coins", "price": 0, "rarity": "common", "default": True},
        {"id": "title_bogaz_sampiyonu", "category": "title", "name": "Boğaz Şampiyonu", "currency": "diamonds", "price": 9999, "rarity": "legendary", "store_hidden": True},
        {"id": "title_bogaz_ustasi", "category": "title", "name": "Boğaz Ustası", "currency": "diamonds", "price": 9999, "rarity": "epic", "store_hidden": True},
        {"id": "title_okey_hunter", "category": "title", "name": "Okey Avcısı", "currency": "coins", "price": 25000, "rarity": "rare"},
        {"id": "title_pair_master", "category": "title", "name": "Çift Ustası", "currency": "coins", "price": 25000, "rarity": "rare"},
        {"id": "title_series_master", "category": "title", "name": "Seri Ustası", "currency": "coins", "price": 32000, "rarity": "rare"},
        {"id": "title_night_owl", "category": "title", "name": "Gece Kuşu", "currency": "coins", "price": 18000, "rarity": "common"},
        {"id": "title_table_legend", "category": "title", "name": "Masa Efsanesi", "currency": "diamonds", "price": 45, "rarity": "epic"},
        {"id": "title_comeback", "category": "title", "name": "Geri Dönüş Ustası", "currency": "coins", "price": 40000, "rarity": "epic"},
        {"id": "title_veteran", "category": "title", "name": "101 Veteranı", "currency": "coins", "price": 101000, "rarity": "legendary"},
        {"id": "title_lucky", "category": "title", "name": "Şanslı Taş", "currency": "coins", "price": 33000, "rarity": "rare"},
        {"id": "title_bosphorus", "category": "title", "name": "Boğazın Kralı", "currency": "diamonds", "price": 60, "rarity": "legendary"},
        # 20.11.24: sohbette ve profilde görünen kozmetikler. min_vip: VIP seviye ödülü.
        {"id": "badge_none", "category": "badge", "name": "Rozetsiz", "currency": "coins", "price": 0, "rarity": "common", "default": True},
        {"id": "badge_star", "category": "badge", "name": "Yıldız", "emoji": "⭐", "currency": "coins", "price": 25000, "rarity": "common"},
        {"id": "badge_joker", "category": "badge", "name": "Okey Taşı", "emoji": "🃏", "currency": "coins", "price": 45000, "rarity": "rare"},
        {"id": "badge_101", "category": "badge", "name": "101 Ustası", "emoji": "💯", "currency": "coins", "price": 101000, "rarity": "epic"},
        {"id": "badge_crown", "category": "badge", "name": "Taç", "emoji": "👑", "currency": "diamonds", "price": 35, "rarity": "epic"},
        {"id": "badge_diamond", "category": "badge", "name": "Elmas", "emoji": "💎", "currency": "diamonds", "price": 70, "rarity": "legendary"},
        {"id": "badge_vip", "category": "badge", "name": "VIP Madalyası", "emoji": "🏅", "currency": "coins", "price": 0, "rarity": "legendary", "min_vip": 5},
        {"id": "name_default", "category": "name_color", "name": "Standart", "currency": "coins", "price": 0, "rarity": "common", "default": True},
        {"id": "name_emerald", "category": "name_color", "name": "Zümrüt", "color": "#34E7A0", "currency": "coins", "price": 45000, "rarity": "rare"},
        {"id": "name_sky", "category": "name_color", "name": "Gökyüzü", "color": "#6EC6FF", "currency": "coins", "price": 45000, "rarity": "rare"},
        {"id": "name_rose", "category": "name_color", "name": "Gül", "color": "#FF7AB6", "currency": "coins", "price": 45000, "rarity": "rare"},
        {"id": "name_gold", "category": "name_color", "name": "Altın", "color": "#FFD45A", "currency": "coins", "price": 60000, "rarity": "epic"},
        {"id": "name_violet", "category": "name_color", "name": "Mor", "color": "#B48CFF", "currency": "diamonds", "price": 30, "rarity": "epic"},
        {"id": "name_ruby", "category": "name_color", "name": "Yakut", "color": "#FF5A5A", "currency": "diamonds", "price": 30, "rarity": "epic"},
        {"id": "name_rainbow", "category": "name_color", "name": "Gökkuşağı", "color": "rainbow", "currency": "diamonds", "price": 90, "rarity": "legendary"},
        {"id": "name_vip", "category": "name_color", "name": "VIP Altını", "color": "#FFE08A", "currency": "coins", "price": 0, "rarity": "legendary", "min_vip": 10},
        {"id": "chat_fx_none", "category": "chat_fx", "name": "Efektsiz", "currency": "coins", "price": 0, "rarity": "common", "default": True},
        {"id": "chat_fx_hearts", "category": "chat_fx", "name": "Kalpler", "currency": "coins", "price": 55000, "rarity": "rare"},
        {"id": "chat_fx_sparkle", "category": "chat_fx", "name": "Pırıltı", "currency": "coins", "price": 68000, "rarity": "epic"},
        {"id": "chat_fx_glow", "category": "chat_fx", "name": "Altın Işıltı", "currency": "diamonds", "price": 40, "rarity": "epic"},
        {"id": "chat_fx_fire", "category": "chat_fx", "name": "Alev", "currency": "diamonds", "price": 70, "rarity": "legendary"},
        {"id": "chat_fx_royal", "category": "chat_fx", "name": "Kraliyet", "currency": "coins", "price": 0, "rarity": "legendary", "min_vip": 20},
    ],
    "pass": {
        # Sezon takvim ayıdır (Türkiye saati); kimliği, adı ve kozmetikleri pass_season() verir.
        "season_id": "monthly",
        "title": "Okey Pass",
        "duration_days": 30,
        "level_points": 500,
        "max_level": 30,
        "free_rewards": _PASS_FREE,
        "premium_rewards": _PASS_PREMIUM,
        "tasks": [
            {"id": "pass_play_3", "title": "3 oyun oyna", "metric": "games", "target": 3, "points": 220},
            {"id": "pass_win_2", "title": "2 oyun kazan", "metric": "wins", "target": 2, "points": 260},
            {"id": "pass_round_10", "title": "10 el tamamla", "metric": "rounds", "target": 10, "points": 180},
        ],
    },
    "side_games": {
        "slot":{"title":"OkeyX Gold Reels","bet_options":[100,500,1000,2500,5000,10000,25000,50000,100000,250000],"rtp_percent":94.0,"volatility":"high","max_multiplier":5000},
        "horse":{"title":"OkeyX Hipodrom","bet_options":[500,1000,2500,5000,10000,25000,50000,100000,250000],"rtp_percent":90.0,"horses":[{"id":1,"name":"Şimşek","probability":38,"base_multiplier":2.4,"tag":"Favori"},{"id":2,"name":"Rüzgâr","probability":29,"base_multiplier":3.15,"tag":"Dengeli"},{"id":3,"name":"Kuzgun","probability":20,"base_multiplier":4.45,"tag":"Riskli"},{"id":4,"name":"Yıldırım","probability":13,"base_multiplier":6.85,"tag":"Sürpriz"}]},
        "circus":{"title":"Sirk Işıkları","bet_options":[500,1000,2500,5000,10000,25000,50000,100000,250000],"rtp_percent":90.0,"lamp_count":12,"speed_ms":185,"exact_multiplier":2.55,"near_multiplier":1.15},
        "drop":{"title":"Okey Drop","bet_options":[500,1000,2500,5000,10000,25000,50000,100000,250000],"rtp_percent":91.0,"max_multiplier":50},
        "tower":{"title":"Kasa Kulesi","bet_options":[1000,2500,5000,10000,25000,50000,100000,250000],"floors":6,"doors_per_floor":3,"rtp_percent":92.0},
        "scratch":{"title":"Kazı Kazan","bet_options":[500,1000,2500,5000,10000,25000,50000],"rtp_percent":90.0},
        "guess":{"title":"Taş Tahmin","bet_options":[500,1000,2500,5000,10000,25000,50000,100000],"rtp_percent":92.0},
    },
}



def _slim_old_rng(events:list)->None:
    """Son 50 kayıt dışındakilerde ayrıntılı sonucu (makara/kart dökümü) at; yalnız
    RTP hesabının ihtiyacı olan 'action' kalır. Kayıt başına ~1 KB → ~0,15 KB."""
    for ev in events[:-50]:
        out=ev.get("outcome")
        if isinstance(out,dict) and len(out)>1:
            ev["outcome"]={"action":out.get("action")} if out.get("action") else {}

DEFAULT_PHASE4_CONFIG.setdefault("cosmetics", []).extend(x for x in STORE_PACK_2026_12 if x["id"] not in {c["id"] for c in DEFAULT_PHASE4_CONFIG.get("cosmetics", [])})

# Canlı karakterler (sahip isteği 20.12.2026: oyun içi hareket eden karakterler).
# Uygulamada vektör olarak çizilir ve masada sıraya/galibiyete/yenilgiye tepki verir.
LIVE_CHARACTERS_2026_12 = [
    {"id": i, "category": "avatar", "name": n, "currency": c, "price": p, "rarity": r, "description": d} for i, n, c, p, r, d in (
        ("avatar_canli_kahveci", "Canlı Karakter • Kahveci Rıza", "coins", 35000, "rare", "Fesli, bıyıklı kahvehane ustası. Sırası gelince düşünür, kazanınca kollarını kaldırır."),
        ("avatar_canli_genc", "Canlı Karakter • Genç Usta Emre", "coins", 35000, "rare", "Genç ve iddialı. Göz kırpar, etrafa bakar, okeyde sevinir."),
        ("avatar_canli_beyefendi", "Canlı Karakter • Beyefendi Nihat", "coins", 55000, "epic", "Gözlüklü, kravatlı beyefendi. Masada ağırbaşlı, kazanınca coşkulu."),
        ("avatar_canli_zeyna", "Canlı Karakter • Zeyna", "diamonds", 50, "epic", "Altın küpeli Zeyna. Tepkileri canlı, galibiyette konfeti saçar."),
        ("avatar_canli_dede", "Canlı Karakter • Bilge Dede", "diamonds", 60, "epic", "Kasketli, ak sakallı bilge dede. Düşünürken eli çenesinde."),
    )
]
DEFAULT_PHASE4_CONFIG["cosmetics"].extend(x for x in LIVE_CHARACTERS_2026_12 if x["id"] not in {c["id"] for c in DEFAULT_PHASE4_CONFIG["cosmetics"]})

# Aralık 2026 taş kaplamaları (sahibin gönderdiği görsellerden; rakamı temizlenmiş gövdeler).
TILES_2026_12 = [
    {"id": i, "category": "tiles", "name": n, "currency": c, "price": p, "rarity": r} for i, n, c, p, r in (
        ("tiles_ceviz", "Oymalı Ceviz Taşlar", "coins", 45000, "rare"),
        ("tiles_sedef", "Sedef Taşlar", "coins", 60000, "epic"),
        ("tiles_yesil_neon", "Yeşil Neon Taşlar", "coins", 65000, "epic"),
        ("tiles_zumrut_mermer", "Zümrüt Mermer Taşlar", "diamonds", 70, "epic"),
        ("tiles_obsidyen_altin", "Altın Damarlı Obsidyen Taşlar", "diamonds", 90, "legendary"),
    )
]
DEFAULT_PHASE4_CONFIG["cosmetics"].extend(x for x in TILES_2026_12 if x["id"] not in {c["id"] for c in DEFAULT_PHASE4_CONFIG["cosmetics"]})

# Aralık 2026 ek paket: sahibin gönderdiği kalan görseller (avatarlar, kadife örtüler).
EXTRA_PACK_2026_12 = [
    {"id": i, "category": c, "name": n, "currency": cur, "price": p, "rarity": r} for i, c, n, cur, p, r in (
        ("avatar_fesli_dede", "avatar", "Fesli Dede", "coins", 40000, "rare"),
        ("avatar_kurdeleli_selin", "avatar", "Kurdeleli Selin", "coins", 45000, "rare"),
        ("avatar_zumrut_leyla", "avatar", "Zümrüt Leyla", "diamonds", 45, "epic"),
        ("avatar_kasketli_usta", "avatar", "Kasketli Usta", "coins", 40000, "rare"),
        ("avatar_hayalperest_derya", "avatar", "Hayalperest Derya", "diamonds", 55, "epic"),
        ("cloth_kadife_kirmizi", "cloth", "Kırmızı Kadife", "coins", 30000, "common"),
        ("cloth_kadife_lacivert", "cloth", "Lacivert Kadife", "coins", 30000, "common"),
        ("cloth_kadife_yesil", "cloth", "Yeşil Kadife", "coins", 30000, "common"),
        ("cloth_kadife_mor", "cloth", "Mor Kadife", "coins", 35000, "common"),
    )
]
DEFAULT_PHASE4_CONFIG["cosmetics"].extend(x for x in EXTRA_PACK_2026_12 if x["id"] not in {c["id"] for c in DEFAULT_PHASE4_CONFIG["cosmetics"]})

# Sahibin 20.12.2026 sabah gönderdiği görseller: resimli canlı karakterler,
# avatarlar, çıkartma paketleri ve sohbet efektleri.
EXTRA_PACK2_2026_12 = [
    {"id": i, "category": c, "name": n, "currency": cur, "price": p, "rarity": r, **({"description": d} if d else {})} for i, c, n, cur, p, r, d in (
        ("avatar_canli_leyla", "avatar", "Canlı Karakter • Leyla", "diamonds", 75, "legendary", "8 ifadeli Leyla: masada güler, düşünür, şaşırır; yumruk yiyince sinirlenir, kazanınca coşar."),
        ("avatar_canli_can", "avatar", "Canlı Karakter • Can", "diamonds", 75, "legendary", "8 ifadeli Can: göz kırpar, kahkaha atar, kaybedince başını tutar."),
        ("avatar_kalpli_ayla", "avatar", "Kalpli Ayla", "coins", 45000, "rare", ""),
        ("avatar_havali_kerem", "avatar", "Havalı Kerem", "coins", 45000, "rare", ""),
        ("avatar_kulaklikli_baran", "avatar", "Kulaklıklı Baran", "diamonds", 40, "epic", ""),
        ("avatar_yoncali_melis", "avatar", "Yoncalı Melis", "diamonds", 50, "epic", ""),
        ("emoji_kemal", "emoji_pack", "Garson Kemal Çıkartmaları", "diamonds", 30, "epic", "5 canlı çıkartma: sevinç, göz kırpma, sinir, ağlama, sevgi."),
        ("emoji_ikram", "emoji_pack", "Kahvehane İkram Çıkartmaları", "coins", 40000, "rare", "Alkış, kalp, çay, parti ve taç: zıplayarak gelen canlı çıkartmalar."),
        ("emoji_leylacan", "emoji_pack", "Leyla & Can İfadeleri", "diamonds", 45, "epic", "Leyla ile Can'ın 10 canlı ifadesi."),
        ("chat_fx_yaziyor", "chat_fx", "Neon Balon", "coins", 30000, "rare", ""),
        ("chat_fx_kral_parti", "chat_fx", "Kral Parti", "diamonds", 40, "epic", ""),
        ("chat_fx_ofkeli", "chat_fx", "Öfke Balonu", "coins", 35000, "rare", ""),
        ("chat_fx_begeni", "chat_fx", "Beğeni Balonu", "coins", 30000, "rare", ""),
        ("chat_fx_soru", "chat_fx", "Şaşkın Balon", "coins", 30000, "rare", ""),
        ("chat_fx_uzgun", "chat_fx", "Hüzün Balonu", "coins", 30000, "rare", ""),
    )
]
DEFAULT_PHASE4_CONFIG["cosmetics"].extend(x for x in EXTRA_PACK2_2026_12 if x["id"] not in {c["id"] for c in DEFAULT_PHASE4_CONFIG["cosmetics"]})

class Phase4Service:
    def __init__(self, store: AccountStore):
        self.store = store

    def _global(self) -> dict[str, Any]:
        root = self.store._data.setdefault("phase4", {})
        root.setdefault("config", deepcopy(DEFAULT_PHASE4_CONFIG))
        cfg=root["config"]
        if int(cfg.get("chance_schema_version", 0)) < 4:
            cfg["billing_products"] = deepcopy(DEFAULT_PHASE4_CONFIG["billing_products"])
            cfg["offers"] = deepcopy(DEFAULT_PHASE4_CONFIG["offers"])
            cfg["side_games"] = deepcopy(DEFAULT_PHASE4_CONFIG["side_games"])
            cfg["vip"] = deepcopy(DEFAULT_PHASE4_CONFIG["vip"])
            cfg["chance_schema_version"] = 4
            cfg["version"] = max(4, int(cfg.get("version", 1)) + 1)
        if int(cfg.get("pricing_schema_version", 0)) < 2:
            pricing={
                "okeyx.gold.50000":("750.000 Altın",750000,"₺39,90","BAŞLANGIÇ"),
                "okeyx.gold.180000":("2.000.000 Altın",2000000,"₺79,90","POPÜLER"),
                "okeyx.gold.500000":("5.000.000 Altın",5000000,"₺159,90","AVANTAJLI"),
                "okeyx.gold.1200000":("15.000.000 Altın",15000000,"₺349,90","SÜPER DEĞER"),
                "okeyx.gold.3000000":("40.000.000 Altın",40000000,"₺699,90","EN İYİ DEĞER"),
            }
            for product in cfg.get("billing_products",[]):
                if not isinstance(product,dict):continue
                row=pricing.get(str(product.get("sku") or ""))
                if row:
                    product["title"],product["coins"],product["price_hint"],product["value_label"]=row
                elif str(product.get("sku") or "")=="okeyx.diamond.250":
                    product["price_hint"],product["value_label"]="₺119,90","DAHA AVANTAJLI"
            cfg["pricing_schema_version"]=2
            cfg["version"]=max(7,int(cfg.get("version",1))+1)
        if int(cfg.get("living_schema_version", 0)) < 2:
            existing={str(x.get("id")) for x in cfg.get("cosmetics",[]) if isinstance(x,dict)}
            for item in DEFAULT_PHASE4_CONFIG.get("cosmetics",[]):
                if str(item.get("id")) not in existing:cfg.setdefault("cosmetics",[]).append(deepcopy(item))
            cfg.setdefault("chance_controls",deepcopy(DEFAULT_PHASE4_CONFIG.get("chance_controls",{})))
            cfg["living_schema_version"]=2
            cfg["version"]=max(5,int(cfg.get("version",1))+1)
        if int(cfg.get("kits_schema_version", 0)) < 1:
            # Yeni müzik kitleri mevcut mağazaya eklenir (mevcut ürünlere dokunulmaz).
            existing={str(x.get("id")) for x in cfg.get("cosmetics",[]) if isinstance(x,dict)}
            for item in DEFAULT_PHASE4_CONFIG.get("cosmetics",[]):
                if item.get("category")=="music_kit" and str(item.get("id")) not in existing:cfg.setdefault("cosmetics",[]).append(deepcopy(item))
            cfg["kits_schema_version"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("cosmetics_v102", 0)) < 1:
            # 1.0.2 seçenekleri mevcut mağazaya eklenir (mevcut ürünlere ve fiyatlara dokunulmaz).
            existing={str(x.get("id")) for x in cfg.get("cosmetics",[]) if isinstance(x,dict)}
            for item in DEFAULT_PHASE4_CONFIG.get("cosmetics",[]):
                if str(item.get("id")) not in existing:cfg.setdefault("cosmetics",[]).append(deepcopy(item))
            cfg["cosmetics_v102"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("store_pack_2026_12", 0)) < 1:
            # Aralık 2026 mağaza paketi mevcut mağazaya eklenir (mevcut ürünlere/fiyatlara dokunulmaz).
            existing={str(x.get("id")) for x in cfg.get("cosmetics",[]) if isinstance(x,dict)}
            for item in STORE_PACK_2026_12:
                if str(item.get("id")) not in existing:cfg.setdefault("cosmetics",[]).append(deepcopy(item))
            cfg["store_pack_2026_12"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("extra_pack2_2026_12", 0)) < 1:
            existing={str(x.get("id")) for x in cfg.get("cosmetics",[]) if isinstance(x,dict)}
            for item in EXTRA_PACK2_2026_12:
                if str(item.get("id")) not in existing:cfg.setdefault("cosmetics",[]).append(deepcopy(item))
            cfg["extra_pack2_2026_12"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("extra_pack_2026_12", 0)) < 1:
            existing={str(x.get("id")) for x in cfg.get("cosmetics",[]) if isinstance(x,dict)}
            for item in EXTRA_PACK_2026_12:
                if str(item.get("id")) not in existing:cfg.setdefault("cosmetics",[]).append(deepcopy(item))
            cfg["extra_pack_2026_12"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("tiles_2026_12", 0)) < 1:
            existing={str(x.get("id")) for x in cfg.get("cosmetics",[]) if isinstance(x,dict)}
            for item in TILES_2026_12:
                if str(item.get("id")) not in existing:cfg.setdefault("cosmetics",[]).append(deepcopy(item))
            cfg["tiles_2026_12"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("ad_coin_25k_2026_12", 0)) < 1:
            # Sahip kararı (20.12.2026): altın reklamı şimdilik 25.000 altın.
            cfg["rewarded_coin_amount"]=25_000
            cfg["ad_coin_25k_2026_12"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("live_characters_2026_12", 0)) < 1:
            existing={str(x.get("id")) for x in cfg.get("cosmetics",[]) if isinstance(x,dict)}
            for item in LIVE_CHARACTERS_2026_12:
                if str(item.get("id")) not in existing:cfg.setdefault("cosmetics",[]).append(deepcopy(item))
            cfg["live_characters_2026_12"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("salon_games_version", 0)) < 1:
            for gid in ("scratch","guess"):
                cfg.setdefault("side_games",{}).setdefault(gid,deepcopy(DEFAULT_PHASE4_CONFIG["side_games"][gid]))
            cfg["salon_games_version"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("elite_member_version", 0)) < 1:
            skus={str(x.get("sku")) for x in cfg.get("billing_products",[]) if isinstance(x,dict)}
            for prod in DEFAULT_PHASE4_CONFIG["billing_products"]:
                if prod.get("sku")=="okeyx.elite.month" and "okeyx.elite.month" not in skus:
                    cfg.setdefault("billing_products",[]).append(deepcopy(prod))
            cfg["elite_member_version"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("billing_cosmetics_version", 0)) < 1:
            # Existing persisted catalogs are upgraded additively: staff edits and
            # players' ownership are preserved while the Play one-time products land.
            skus={str(x.get("sku")) for x in cfg.get("billing_products",[]) if isinstance(x,dict)}
            for product in DEFAULT_PHASE4_CONFIG["billing_products"]:
                if str(product.get("sku", "")).startswith("okeyx.cosmetic.") and product["sku"] not in skus:
                    cfg.setdefault("billing_products",[]).append(deepcopy(product))
            cfg["billing_cosmetics_version"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("billing_catalog_2026_12", 0)) < 1:
            # Canlı mağazada Pass ve Günlük Mini kayıtlı listede olmadığından telefon
            # onları Google'a hiç sormuyordu (sahip bildirimi 29.12.2026). Eksikler
            # eklenir; var olanların fiyatına ve adına dokunulmaz.
            rows={str(x.get("sku")):x for x in cfg.get("billing_products",[]) if isinstance(x,dict)}
            for product in DEFAULT_PHASE4_CONFIG["billing_products"]:
                if product["sku"] not in rows and product.get("enabled",True):
                    cfg.setdefault("billing_products",[]).append(deepcopy(product))
                elif product["sku"] in ("okeyx.pass.s1","okeyx.daily.300k"):
                    rows[product["sku"]]["enabled"]=True
            cfg["billing_catalog_2026_12"]=1
            # Sahip fiyatları (29.12.2026). Ödenen tutarı Google belirler; bu kayıt
            # ekrandaki yedek yazı ve VIP harcama hesabı içindir.
            hints={x["sku"]:x.get("price_hint") for x in DEFAULT_PHASE4_CONFIG["billing_products"]}
            for x in cfg.get("billing_products",[]):
                if isinstance(x,dict) and hints.get(x.get("sku")):x["price_hint"]=hints[x["sku"]]
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("daily_offers_version", 0)) < 2:
            # Günlük paketler büyüdü (sahip onayı 30.12.2026). Eski fişler kendi
            # içeriğiyle kayıtlıdır, iade hesabı değişmez.
            fresh={x["sku"]:x for x in DEFAULT_PHASE4_CONFIG["billing_products"] if x.get("daily_offer")}
            for x in cfg.get("billing_products",[]):
                if isinstance(x,dict) and x.get("sku") in fresh:
                    for key in ("title","coins","diamonds","price_hint"):x[key]=fresh[x["sku"]][key]
            for offer in cfg.get("offers",[]):
                if isinstance(offer,dict):offer.pop("normal_price_hint",None)
            cfg["daily_offers_version"]=2
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("store_cleanup_version", 0)) < 1:
            # Oyunda görünür etkisi olmayan ürünler (avatar rozetleri, unvanlar)
            # mağazadan çekilir. SATIN ALANLARIN ENVANTERİNE DOKUNULMAZ.
            for item in cfg.get("cosmetics",[]):
                if isinstance(item,dict) and item.get("category") in ("avatar","title","emoji_pack") and not item.get("default"):
                    item["store_hidden"]=True
            cfg["store_cleanup_version"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("social_cosmetics_version", 0)) < 1:
            # Sohbet kozmetikleri eklenir; unvanlar artık sohbette/profilde göründüğü için
            # yeniden satışa açılır (satın alanların envanterine dokunulmaz).
            existing={str(x.get("id")) for x in cfg.get("cosmetics",[]) if isinstance(x,dict)}
            for item in DEFAULT_PHASE4_CONFIG.get("cosmetics",[]):
                if item.get("category") in ("badge","name_color","chat_fx") and str(item.get("id")) not in existing:
                    cfg.setdefault("cosmetics",[]).append(deepcopy(item))
            for item in cfg.get("cosmetics",[]):
                if isinstance(item,dict) and item.get("category")=="title" and not item.get("default") and item.get("id")!="title_none":
                    item.pop("store_hidden",None)
            cfg["social_cosmetics_version"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("elite_schema_version", 0)) < 1:
            cfg["elite"]=deepcopy(DEFAULT_PHASE4_CONFIG["elite"])
            cfg["elite_schema_version"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("pass_monthly_version", 0)) < 1:
            # Aylık Okey Pass: ödül tabloları yenilenir, ürün her sezon yeniden alınabilir.
            cfg["pass"]=deepcopy(DEFAULT_PHASE4_CONFIG["pass"])
            for x in cfg.get("billing_products",[]):
                if isinstance(x,dict) and x.get("sku")=="okeyx.pass.s1":
                    x["kind"]="consumable"
                    x["title"]=next(y["title"] for y in DEFAULT_PHASE4_CONFIG["billing_products"] if y["sku"]=="okeyx.pass.s1")
            cfg["pass_monthly_version"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("pass_monthly_version", 0)) < 3:
            # Bilet kalktı, yeni kozmetikler geldi (1.1.50).
            cfg["pass"]["free_rewards"]=deepcopy(_PASS_FREE)
            cfg["pass"]["premium_rewards"]=deepcopy(_PASS_PREMIUM)
        if int(cfg.get("pass_monthly_version", 0)) < 2:
            # "Furkan Okey Pass • Bu Sezon aldı" duyurusu düzgün okunsun.
            for x in cfg.get("billing_products",[]):
                if isinstance(x,dict) and x.get("sku")=="okeyx.pass.s1":
                    x["title"]="Okey Pass"
        if int(cfg.get("pass_monthly_version", 0)) < 3:
            cfg["pass_monthly_version"]=3
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("cup_version", 0)) < 1:
            # Boğaz Kupası (30.12.2026): bilet ürünleri ve kupa unvanları eklenir.
            skus={str(x.get("sku")) for x in cfg.get("billing_products",[]) if isinstance(x,dict)}
            cfg["billing_products"]=list(cfg.get("billing_products",[]))+[deepcopy(x) for x in DEFAULT_PHASE4_CONFIG["billing_products"] if x.get("cup_tickets") and x["sku"] not in skus]
            have={str(x.get("id")) for x in cfg.get("cosmetics",[]) if isinstance(x,dict)}
            cfg["cosmetics"]=list(cfg.get("cosmetics",[]))+[deepcopy(x) for x in DEFAULT_PHASE4_CONFIG["cosmetics"] if str(x.get("id")).startswith("title_bogaz_") and x["id"] not in have]
            cfg.setdefault("cup",{"enabled":True})
            cfg["cup_version"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        if int(cfg.get("store_value_version", 0)) < 1:
            # Sahip onayı 31.12.2026: en büyük altın paketi 50 milyon (5 milyonluk
            # turbo masanın alt sınırı), 600 elmas paketi, satışa dayanmayan
            # "popüler" yazıları kalkar. Panelden değiştirilmiş değer ezilmez.
            rows={str(x.get("sku")):x for x in cfg.get("billing_products",[]) if isinstance(x,dict)}
            big=rows.get("okeyx.gold.3000000")
            if big and big.get("coins")==40_000_000:big["coins"],big["title"]=50_000_000,"50.000.000 Altın"
            for sku,label in (("okeyx.gold.180000","DAHA ÇOK ALTIN"),("okeyx.ticket.10","DAHA UYGUN")):
                if sku in rows and rows[sku].get("value_label")=="POPÜLER":rows[sku]["value_label"]=label
            for offer in cfg.get("offers",[]):
                if isinstance(offer,dict) and offer.get("badge")=="EN ÇOK TERCİH":offer["badge"]="GÜNÜN FIRSATI"
            if "okeyx.diamond.600" not in rows:
                cfg.setdefault("billing_products",[]).append(deepcopy(next(x for x in DEFAULT_PHASE4_CONFIG["billing_products"] if x["sku"]=="okeyx.diamond.600")))
            cfg["store_value_version"]=1
            cfg["version"]=int(cfg.get("version",1))+1
        root.setdefault("receipts", {})
        root.setdefault("refund_events", [])
        root.setdefault("rng_events", [])
        root.setdefault("ad_sessions", {})
        root.setdefault("moderation_events", [])
        root.setdefault("admin_audit", [])
        root.setdefault("live_events", [])
        root.setdefault("circus_challenges", {})
        root.setdefault("tower_challenges", {})
        root.setdefault("staff_roles", {})
        root.setdefault("sanctions", [])
        root.setdefault("wallet_adjustments", [])
        return root

    def config(self) -> dict[str, Any]:
        with self.store._lock:
            return deepcopy(self._global()["config"])

    def update_config(self, patch: dict[str, Any], actor: str = "admin") -> dict[str, Any]:
        allowed = {
            "economy_test_mode", "billing_enabled", "ads_enabled", "interstitial_every_matches",
            "interstitial_min_seconds", "rewarded_daily_limit", "rewarded_cooldown_seconds",
            "rewarded_coin_amount", "rewarded_ticket_amount", "rewarded_diamond_amount", "rewarded_diamond_daily_limit", "vip", "billing_products", "offers",
            "cosmetics", "pass", "cup", "side_games", "voice_chat_enabled", "chance_controls",
        }
        clean = {k: deepcopy(v) for k, v in patch.items() if k in allowed}
        with self.store._lock:
            g = self._global()
            before_version = int(g["config"].get("version", 1))
            g["config"].update(clean)
            g["config"]["version"] = before_version + 1
            g["admin_audit"].append({"id": uuid.uuid4().hex[:12], "actor": actor[:64], "action": "config_update", "keys": sorted(clean), "created_at": _now()})
            g["admin_audit"] = g["admin_audit"][-300:]
            self.store._save()
            return deepcopy(g["config"])

    def _ensure_account(self, player_id: str) -> dict[str, Any]:
        a = self.store._data["accounts"][player_id]
        a.setdefault("diamonds", 0)
        a.setdefault("tickets", 3)
        a.setdefault("cup_tickets", 0)
        a.setdefault("slot_vouchers", {str(x):0 for x in VOUCHERS})
        for _v in VOUCHERS:a["slot_vouchers"].setdefault(str(_v),0)
        a.setdefault("economy_debt_coins",0)
        a.setdefault("economy_debt_minor", 0)
        a.setdefault("inventory", [])
        a.setdefault("equipped", {})
        a.setdefault("vip", {"level": 0, "lifetime_spend_minor": 0, "claimed_daily": None, "claimed_levels": []})
        a.setdefault("okey_pass", {
            "season_id": pass_season()["season_id"], "points": 0, "premium": False,
            "claimed_free": [], "claimed_premium": [], "task_claims": [], "baseline": {
                "games": 0,
                "wins": 0,
                "rounds": 0,
            }
        })
        a.setdefault("ads", {"day": _day_key(), "rewarded_claims": 0, "last_rewarded_at": 0, "match_transitions": 0, "last_interstitial_at": 0})
        a.setdefault("voice", {"enabled": False, "muted_player_ids": []})
        a.setdefault("live_event_claims", [])
        defaults = [x for x in self._global()["config"].get("cosmetics", []) if x.get("default")]
        for item in defaults:
            if item["id"] not in a["inventory"]:
                a["inventory"].append(item["id"])
            a["equipped"].setdefault(item["category"], item["id"])
        # Standard entitlements are owned by everyone but only one default per
        # category is equipped. This is used for free selectable emoji packs.
        for item in self._global()["config"].get("cosmetics", []):
            if item.get("standard_entitlement") and item["id"] not in a["inventory"]:
                a["inventory"].append(item["id"])
        self._sync_pass(a, player_id)
        self._recompute_vip(a)
        return a

    def _recompute_vip(self, a: dict[str, Any]) -> int:
        vip = a.setdefault("vip", {"level": 0, "lifetime_spend_minor": 0, "claimed_daily": None, "claimed_levels": []})
        spend = max(0, int(vip.get("lifetime_spend_minor", 0)))
        elite = self._global()["config"].get("elite") or {}
        if elite.get("enabled"):
            # Gerçekte ödenen tutar (kuruş) → Elite puanı. Hiç alışveriş yoksa 0.
            points = int(spend * float(elite.get("points_per_try", 10)) / 100)
            th = elite_thresholds(elite)
            level = 0
            if spend > 0:
                for i, need in enumerate(th):
                    if points >= need:
                        level = i + 1
            vip["elite_points"] = points
            vip["level"] = level
            return level
        thresholds = self._global()["config"].get("vip", {}).get("thresholds", [])
        level = 0
        for row in thresholds:
            if spend >= int(row.get("spend_minor", 0)):
                level = max(level, int(row.get("level", 0)))
        vip["level"] = min(level, int(self._global()["config"].get("vip", {}).get("max_level", 200)))
        return vip["level"]

    def _elite_view(self, a: dict[str, Any], elite: dict[str, Any]) -> dict[str, Any]:
        vip = a["vip"]
        self._recompute_vip(a)
        level = int(vip.get("level", 0))
        points = int(vip.get("elite_points", 0))
        th = elite_thresholds(elite)
        cur = th[level - 1] if 1 <= level <= len(th) else 0
        nxt = th[level] if level < len(th) else None
        tier = next((t["name"] for t in elite.get("tiers", []) if int(t["from"]) <= max(1, level) <= int(t["to"])), "")
        return {
            "system": "vip",
            "level": level,
            "max_level": len(th),
            "elite_points": points,
            "points_per_try": float(elite.get("points_per_try", 10)),
            "tier": tier if level > 0 else "",
            "current_threshold_points": cur,
            "next_threshold_points": nxt,
            "points_to_next": (nxt - points) if nxt is not None else 0,
            "progress": 1.0 if nxt is None else max(0.0, min(1.0, (points - cur) / max(1, nxt - cur))) if level > 0 else 0.0,
            "lifetime_spend_minor": int(vip.get("lifetime_spend_minor", 0)),
            "ladder": self._vip_ladder_view(elite),
            "gifts_claimed": sorted(int(x) for x in (vip.get("gifts") or {})),
            "gifts_waiting": [n for n in range(1, level + 1) if str(n) not in (vip.get("gifts") or {})],
            "badge": f"VIP {level}" if level > 0 else "",
            "name_color": "gold" if level >= 11 else "mint",
            "frame_tier": min(5, level // 5),
            "tiers": deepcopy(elite.get("tiers", [])),
            "no_rule_advantage": True,
            "daily_claimed": vip.get("claimed_daily") == _day_key(),
        }

    def _cosmetic(self, item_id: str) -> dict[str, Any] | None:
        return next((x for x in self._global()["config"].get("cosmetics", []) if x.get("id") == item_id), None)

    def _vip_ladder_view(self, elite: dict[str, Any]) -> list[dict[str, Any]]:
        rows = vip_ladder(elite)
        for row in rows:
            item = self._cosmetic(row["item"]) if row.get("item") else None
            if item:
                row["item_name"], row["item_category"] = str(item.get("name") or ""), str(item.get("category") or "")
            else:
                row.pop("item", None)
        return rows

    def _vip_view(self, a: dict[str, Any]) -> dict[str, Any]:
        elite = self._global()["config"].get("elite") or {}
        if elite.get("enabled"):
            self._backfill_vip_items(a, elite)
            return self._elite_view(a, elite)
        vip = a["vip"]
        thresholds = self._global()["config"]["vip"]["thresholds"]
        level = int(vip["level"])
        current_min = next((int(x["spend_minor"]) for x in thresholds if int(x["level"]) == level), 0)
        next_row = next((x for x in thresholds if int(x["level"]) == level + 1), None)
        next_min = int(next_row["spend_minor"]) if next_row else current_min
        span = max(1, next_min - current_min)
        progress = 1.0 if next_row is None else max(0.0, min(1.0, (int(vip["lifetime_spend_minor"]) - current_min) / span))
        color = "mint" if level < 10 else "gold" if level < 50 else "diamond" if level < 100 else "royal"
        return {
            "level": level,
            "lifetime_spend_minor": int(vip["lifetime_spend_minor"]),
            "current_threshold_minor": current_min,
            "next_threshold_minor": next_min,
            "progress": progress,
            "badge": f"VIP {level}",
            "name_color": color,
            "frame_tier": min(5, level // 20),
            "no_rule_advantage": True,
            "daily_claimed": vip.get("claimed_daily") == _day_key(),
            "extra_wheel": level // max(1, int(self._global()["config"]["vip"].get("extra_wheel_every_levels", 20))),
            "extra_tasks": level // max(1, int(self._global()["config"]["vip"].get("extra_task_every_levels", 25))),
        }

    def _sync_pass(self, a: dict[str, Any], player_id: str) -> None:
        season = pass_season()
        p = a.setdefault("okey_pass", {})
        if p.get("season_id") != season["season_id"]:
            if p.get("season_id"):
                self._close_pass_season(a, player_id, p)
            # Önceden ödenmiş sezon; oyuncu o ay hiç girmediyse döndüğü sezona sayılır.
            ahead = bool(p.get("premium_next")) and str(p["premium_next"]) <= season["season_id"]
            previous = {"season_id": p.get("season_id"), "paid": p.get("premium_paid") or {}} if p.get("premium") else None
            p.clear()
            p.update({"season_id": season["season_id"], "points": 0, "premium": ahead, "claimed_free": [], "claimed_premium": [], "task_claims": [], "rewards_v": 3, "baseline": {
                "games": int(a["stats"].get("games", 0)), "wins": int(a["stats"].get("wins", 0)), "rounds": int(a["stats"].get("rounds", 0)),
            }})
            if previous:
                p["previous"] = previous
            if ahead:
                self._extend_pass_perks(a, season["ends_at"])
        base = p.setdefault("baseline", {"games": 0, "wins": 0, "rounds": 0})
        self._count_pass_points(a, p, base)
        if int(p.get("rewards_v", 1)) < 3:
            p["rewards_v"] = 3
            if p["season_id"] == "2027-01":
                self._top_up_first_season(a, p)

    def _top_up_first_season(self, a: dict[str, Any], p: dict[str, Any]) -> None:
        """1.1.49'da işe yaramayan bileti ya da eşyasız ödülü alanlara yenisi de verilir."""
        free, premium = self._pass_rewards(p["season_id"])
        for level in set(p.get("claimed_free") or []) & {3, 8, 13, 18, 23, 28}:
            self._grant_reward(a, free[str(level)])
        for level in set(p.get("claimed_premium") or []) & {4, 18}:
            paid = p.setdefault("premium_paid", {}).setdefault(str(level), {})
            extra: dict[str, Any] = {}
            self._item_or_price(a, premium[str(level)].get("item"), extra)
            self._grant_reward(a, extra)
            for k in ("coins", "diamonds"):
                paid[k] = int(paid.get(k, 0)) + int(extra.get(k, 0))
            if extra.get("item"):
                paid["item"] = extra["item"]

    @staticmethod
    def _count_pass_points(a: dict[str, Any], p: dict[str, Any], base: dict[str, Any]) -> None:
        stats = a.get("stats", {})
        auto_points = max(0, int(stats.get("games", 0)) - int(base.get("games", 0))) * 80
        auto_points += max(0, int(stats.get("wins", 0)) - int(base.get("wins", 0))) * 70
        auto_points += max(0, int(stats.get("rounds", 0)) - int(base.get("rounds", 0))) * 10
        p["points"] = max(int(p.get("points", 0)), auto_points)

    @staticmethod
    def _extend_pass_perks(a: dict[str, Any], until: int) -> None:
        """Pass ayrıcalıkları (%25 XP, reklamsız maç arası, hızlı çiftlik, evcil hayvan
        ödülü) eski ELITE haklarıyla aynı yerde uygulanır; sezon sonuna kadar açıktır."""
        em = a.setdefault("elite_member", {"until": 0, "since": _now(), "months": 0})
        em["until"] = max(int(em.get("until", 0) or 0), int(until))

    def _pass_rewards(self, season_id: str) -> tuple[dict[str, Any], dict[str, Any]]:
        """Sezonun iki ödül sırası; "@frame" gibi yer tutucular o ayın ürününe çevrilir."""
        if season_id == "2026-S1":
            return _PASS_LEGACY["free_rewards"], _PASS_LEGACY["premium_rewards"]
        cfg = self._global()["config"]["pass"]
        items = _pass_items_of(season_id)
        lanes = []
        for key in ("free_rewards", "premium_rewards"):
            lane = {}
            for level, reward in (cfg.get(key) or {}).items():
                row = dict(reward)
                item = items.get(str(row.get("item")), row.get("item"))
                if item:
                    row["item"] = item
                    cosmetic = self._cosmetic(item) or {}
                    row["item_name"], row["item_category"] = str(cosmetic.get("name") or ""), str(cosmetic.get("category") or "")
                lane[level] = row
            lanes.append(lane)
        return lanes[0], lanes[1]

    def _pass_level(self, p: dict[str, Any]) -> int:
        cfg = self._global()["config"]["pass"]
        return min(int(cfg["max_level"]), int(p.get("points", 0)) // max(1, int(cfg["level_points"])) + 1)

    def _pay_pass(self, a: dict[str, Any], p: dict[str, Any], level: int, premium: bool, reward: dict[str, Any]) -> dict[str, Any]:
        """Bir seviye ödülünü verir. Kozmetik zaten varsa mağaza fiyatı ödenir."""
        paid = {k: int(reward.get(k, 0)) for k in ("coins", "diamonds", "tickets", "cup_tickets")}
        self._item_or_price(a, reward.get("item"), paid)
        self._grant_reward(a, paid)
        bucket = "claimed_premium" if premium else "claimed_free"
        p.setdefault(bucket, []).append(level)
        if premium:
            p.setdefault("premium_paid", {})[str(level)] = paid
        return paid

    def _pay_waiting_pass(self, a: dict[str, Any], p: dict[str, Any]) -> dict[str, Any]:
        """Ulaşılmış ve alınmamış bütün Pass ödüllerini verir."""
        free, premium = self._pass_rewards(p["season_id"])
        total: dict[str, Any] = {"coins": 0, "diamonds": 0, "tickets": 0, "cup_tickets": 0, "items": [], "count": 0}
        for is_premium, lane in ((False, free), (True, premium)):
            if is_premium and not p.get("premium"):
                continue
            done = p.get("claimed_premium" if is_premium else "claimed_free") or []
            for level in range(1, self._pass_level(p) + 1):
                reward = lane.get(str(level))
                if not reward or level in done:
                    continue
                paid = self._pay_pass(a, p, level, is_premium, reward)
                for k in ("coins", "diamonds", "tickets", "cup_tickets"):
                    total[k] += paid[k]
                if paid.get("item"):
                    total["items"].append(paid["item"])
                total["count"] += 1
        return total

    def _close_pass_season(self, a: dict[str, Any], player_id: str, p: dict[str, Any]) -> None:
        """Sezon bitince unutulan ödüller kendiliğinden hesaba geçer."""
        self._count_pass_points(a, p, p.get("baseline") or {"games": 0, "wins": 0, "rounds": 0})
        total = self._pay_waiting_pass(a, p)
        if total["count"]:
            self.store.add_notification(player_id, "Okey Pass sezonu bitti", f"Almadığın {total['count']} ödül hesabına eklendi. Yeni sezon başladı!", "season")

    def _pass_view(self, a: dict[str, Any], player_id: str) -> dict[str, Any]:
        self._sync_pass(a, player_id)
        cfg = deepcopy(self._global()["config"]["pass"])
        p = a["okey_pass"]
        season = pass_season()
        lp = max(1, int(cfg["level_points"]))
        level = self._pass_level(p)
        free, premium = self._pass_rewards(p["season_id"])
        tasks = []
        for task in cfg.get("tasks", []):
            metric = task["metric"]
            base = int(p.get("baseline", {}).get(metric, 0))
            progress = max(0, int(a.get("stats", {}).get(metric, 0)) - base)
            tasks.append({**task, "progress": min(progress, int(task["target"])), "complete": progress >= int(task["target"]), "claimed": task["id"] in p.get("task_claims", [])})
        top = level >= int(cfg["max_level"])
        waiting = sum(1 for n in range(1, level + 1) if free.get(str(n)) and n not in p.get("claimed_free", []))
        if p.get("premium"):
            waiting += sum(1 for n in range(1, level + 1) if premium.get(str(n)) and n not in p.get("claimed_premium", []))
        return {"season_id": p["season_id"], "title": season["title"], "ends_at": season["ends_at"], "seconds_left": max(0, season["ends_at"] - _now()),
                "points": int(p["points"]), "level": level, "max_level": int(cfg["max_level"]), "level_points": lp,
                "level_progress": 1.0 if top else (int(p["points"]) % lp) / lp, "points_to_next": 0 if top else lp - int(p["points"]) % lp,
                "premium": bool(p.get("premium")), "next_season_paid": bool(p.get("premium_next")), "sku": "okeyx.pass.s1", "waiting": waiting,
                "claimed_free": list(p.get("claimed_free", [])), "claimed_premium": list(p.get("claimed_premium", [])),
                "free_rewards": free, "premium_rewards": premium, "tasks": tasks,
                "perks": [{"id": "xp", "title": "%25 fazla XP", "detail": "Her maçta"}, {"id": "ads", "title": "Reklamsız geçiş", "detail": "Maç aralarında"},
                          {"id": "farm", "title": "Hızlı çiftlik", "detail": "%20 erken olgunlaşır"}, {"id": "pet", "title": "Mutlu dostlar", "detail": "Evcil hayvan ödülü 1,5 kat"}]}

    def _auto_events(self, now: int | None = None) -> list[dict[str, Any]]:
        """Kendiliğinden dönen etkinlikler (yönetici eklemese de oyun canlı kalsın):
        hafta sonu 2x XP, Cuma çanak 2x, her akşam 20-23 Akşam Şenliği. Saatler
        Türkiye saatiyle. Yönetim panelinden `auto_events_enabled=False` ile kapanır."""
        if not bool(self._global()["config"].get("auto_events_enabled", True)):
            return []
        from app.services.account_store import GAME_UTC_OFFSET_SECONDS
        stamp = int(now or _now())
        local = stamp + GAME_UTC_OFFSET_SECONDS
        day0 = local - local % 86_400  # yerel gece yarısı (yerel zaman ekseninde)
        wd = time.gmtime(local).tm_wday  # 0=Pazartesi
        to_utc = lambda t: int(t - GAME_UTC_OFFSET_SECONDS)
        rows: list[dict[str, Any]] = []
        if wd in (5, 6):
            sat = day0 - (wd - 5) * 86_400
            rows.append({"id": f"auto-weekend-{_day_key(to_utc(sat))}", "title": "HAFTA SONU 2X XP", "description": "Hafta sonu boyunca her maçta iki kat XP ve şans salonunda %10 ek kazanç.",
                         "kind": "weekend", "starts_at": to_utc(sat), "ends_at": to_utc(sat + 2 * 86_400), "enabled": True, "auto": True,
                         "config": {"xp_multiplier": 2.0, "side_game_bonus_percent": 10, "reward_coins": 20_000, "reward_diamonds": 2}})
        if wd == 4:
            rows.append({"id": f"auto-friday-{_day_key(stamp)}", "title": "CUMA ÇANAK 2X", "description": "Bugün okeyle ya da çiftten bitirip çanağı kırana iki katı.",
                         "kind": "canak", "starts_at": to_utc(day0), "ends_at": to_utc(day0 + 86_400), "enabled": True, "auto": True,
                         "config": {"canak_multiplier": 2.0, "xp_multiplier": 1.25, "reward_coins": 10_000, "side_game_bonus_percent": 0}})
        ev_start, ev_end = day0 + 20 * 3600, day0 + 23 * 3600
        if ev_start <= local < ev_end:
            rows.append({"id": f"auto-evening-{_day_key(stamp)}", "title": "AKŞAM ŞENLİĞİ", "description": "20:00–23:00 arası 1,5 kat XP ve küçük bir hediye.",
                         "kind": "evening", "starts_at": to_utc(ev_start), "ends_at": to_utc(ev_end), "enabled": True, "auto": True,
                         "config": {"xp_multiplier": 1.5, "reward_coins": 5_000, "side_game_bonus_percent": 5}})
        for r in rows:
            r.setdefault("subtitle", r.get("description", ""))
        return rows

    def upcoming_auto_events(self, now: int | None = None, days: int = 7) -> list[dict[str, Any]]:
        """Önümüzdeki günlerde kendiliğinden başlayacak etkinlikler (geri sayım için)."""
        stamp = int(now or _now())
        seen: dict[str, dict[str, Any]] = {}
        for h in range(0, days * 24):
            for ev in self._auto_events(stamp + h * 3600):
                if int(ev["ends_at"]) <= stamp or ev["id"] in seen:
                    continue
                seen[ev["id"]] = {**ev, "active": int(ev["starts_at"]) <= stamp, "starts_in": max(0, int(ev["starts_at"]) - stamp)}
        first: dict[str, dict[str, Any]] = {}
        for ev in sorted(seen.values(), key=lambda e: int(e["starts_at"])):
            first.setdefault(str(ev.get("kind")), ev)  # her türden yalnız en yakını
        return sorted(first.values(), key=lambda e: int(e["starts_at"]))

    def _active_events(self, now: int | None = None) -> list[dict[str, Any]]:
        stamp = int(now or _now())
        return [
            ev for ev in list(self._global().get("live_events", [])) + self._auto_events(stamp)
            if ev.get("enabled", True)
            and int(ev.get("starts_at", 0) or 0) <= stamp
            and int(ev.get("ends_at", 0) or 0) > stamp
        ]

    def _event_player_view(self, a: dict[str, Any], ev: dict[str, Any]) -> dict[str, Any]:
        row = deepcopy(ev)
        cfg = deepcopy(row.get("config") if isinstance(row.get("config"), dict) else {})
        # A staff member only typing a title/description still publishes a real
        # event: claimable bonus + side-game bonus. Advanced values can be
        # overridden from Operations Center.
        cfg.setdefault("reward_coins", 25_000)
        cfg.setdefault("reward_diamonds", 0)
        cfg.setdefault("side_game_bonus_percent", 10)
        cfg.setdefault("xp_multiplier", 1.25)
        row["config"] = cfg
        claimed = str(row.get("id")) in set(str(x) for x in a.get("live_event_claims", []))
        row["claimed"] = claimed
        row["claimable"] = not claimed and int(row.get("starts_at", 0) or 0) <= _now() < int(row.get("ends_at", 0) or 0)
        return row

    def claim_live_event(self, player_id: str, event_id: str) -> dict[str, Any]:
        with self.store._lock:
            a = self._ensure_account(player_id)
            ev = next((x for x in self._active_events() if str(x.get("id")) == str(event_id)), None)
            if not ev:
                return {"ok": False, "code": "event_not_active"}
            claims = a.setdefault("live_event_claims", [])
            if str(event_id) in set(str(x) for x in claims):
                return {"ok": False, "code": "event_already_claimed"}
            req = ev.get("requirements") or {}
            if int(a.get("level", 1) or 1) < int(req.get("min_level", 0) or 0):
                return {"ok": False, "code": "event_level_required", "required": int(req.get("min_level", 0))}
            if int((a.get("vip") or {}).get("level", 0) or 0) < int(req.get("min_vip", 0) or 0):
                return {"ok": False, "code": "event_vip_required", "required": int(req.get("min_vip", 0))}
            stats = self._global().setdefault("event_stats", {}).setdefault(str(event_id), {"claims": 0, "coins": 0, "diamonds": 0})
            if int(ev.get("max_claims", 0) or 0) and stats["claims"] >= int(ev["max_claims"]):
                return {"ok": False, "code": "event_claims_full"}
            cfg = ev.get("config") if isinstance(ev.get("config"), dict) else {}
            coins = max(0, min(2_000_000, int(cfg.get("reward_coins", 25_000) if cfg.get("reward_coins") is not None else 25_000)))
            diamonds = max(0, min(100, int(cfg.get("reward_diamonds", 0) or 0)))
            a["chips"] = int(a.get("chips", 0)) + coins
            a["diamonds"] = int(a.get("diamonds", 0)) + diamonds
            a.setdefault("stats", {})["chips_won"] = int(a.get("stats", {}).get("chips_won", 0)) + coins
            claims.append(str(event_id)); a["live_event_claims"] = claims[-100:]
            stats["claims"] += 1; stats["coins"] += coins; stats["diamonds"] += diamonds; stats["last_at"] = _now()
            self.store.record_activity("event_reward", player_id, f"{a.get('name','Oyuncu')} etkinlik ödülünü aldı", {"event_id": str(event_id), "coins": coins, "diamonds": diamonds})
            self.store._save()
            return {"ok": True, "reward_coins": coins, "reward_diamonds": diamonds, "wallet": {"coins": a["chips"], "diamonds": a["diamonds"], "tickets": a.get("tickets", 0), "slot_vouchers": deepcopy(a.get("slot_vouchers", {}))}}

    def hub(self, player_id: str) -> dict[str, Any]:
        with self.store._lock:
            a = self._ensure_account(player_id)
            cfg = self._global()["config"]
            inventory = set(a["inventory"])
            cosmetics = [{**deepcopy(item), "price": _effective_price(item), "original_price": int(item.get("price", 0) or 0), "discount_percent": int(item.get("discount_percent", 0) or 0), "owned": item["id"] in inventory, "equipped": a["equipped"].get(item["category"]) == item["id"]} for item in sorted(cfg.get("cosmetics", []), key=lambda x: (not x.get("featured"), int(x.get("sort_order", 500) or 500))) if (_store_visible(item) or item["id"] in inventory)]
            first_purchase_done = any(r.get("player_id") == player_id and r.get("status") == "verified" for r in self._global()["receipts"].values())
            offers = []
            for offer in cfg.get("offers", []):
                if not offer.get("enabled", True):
                    continue
                if offer.get("id") == "welcome_72h":
                    if first_purchase_done:
                        continue
                    ends_at = int(a.get("created_at", _now())) + int(offer.get("duration_seconds", 0))
                    if _now() >= ends_at:
                        continue
                    offers.append({**deepcopy(offer), "ends_at": ends_at})
                elif offer.get("daily"):
                    now = int(_now())
                    ends_at = ((now // 86_400) + 1) * 86_400
                    # Günlük paket günde bir kez alınır; hak sayaçla birlikte yenilenir.
                    # Ödenmiş alım yine de her zaman teslim edilir, yalnız düğme kapanır.
                    bought = any(
                        r.get("player_id") == player_id and r.get("sku") == offer.get("sku") and r.get("status") == "verified"
                        and int(r.get("created_at", 0) or 0) >= ends_at - 86_400
                        for r in self._global()["receipts"].values()
                    )
                    offers.append({**deepcopy(offer), "ends_at": ends_at, "bought_today": bought})
                else:
                    offers.append(deepcopy(offer))
            return {
                "ok": True,
                "config_version": int(cfg.get("version", 1)),
                "wallet": {"salon_chips": int(self._salon_ensure(a)["salon_chips"]), "coins": int(a["chips"]), "diamonds": int(a["diamonds"]), "cup_tickets": int(a["cup_tickets"]), "tickets": int(a["tickets"]), "slot_vouchers":deepcopy(a.get("slot_vouchers",{})), "debt_minor": int(a.get("economy_debt_minor", 0)), "debt_coins":int(a.get("economy_debt_coins",0))},
                "vip": self._vip_view(a),
                "elite_member": __import__("app.services.fun_world", fromlist=["FunWorld"]).FunWorld(self.store).elite_view(a),
                "pass": self._pass_view(a, player_id),
                "billing_products": _billing_products_view(cfg),
                "cup": cup_mod.store_view(a, cfg),
                "offers": offers,
                "first_purchase_done": first_purchase_done,
                "cosmetics": cosmetics,
                "equipped": deepcopy(a["equipped"]),
                "ads": self.ad_state(player_id, _locked=True),
                "side_games": self.side_game_catalog(),
                "voice": deepcopy(a["voice"]),
                # Player-facing live events. Staff-created events used to live
                # only inside the operations snapshot, so a published event
                # was impossible to find from the actual game UI. Keep active
                # and upcoming rows in the normal hub; expired/disabled rows
                # remain available only to staff/audit screens.
                "live_events": [
                    self._event_player_view(a, ev)
                    for ev in sorted(
                        (
                            ev for ev in list(self._global().get("live_events", [])) + self.upcoming_auto_events()
                            if ev.get("enabled", True)
                            and int(ev.get("ends_at", 0) or 0) > _now()
                        ),
                        key=lambda ev: (0 if int(ev.get("starts_at", 0) or 0) <= _now() else 1, int(ev.get("starts_at", 0) or 0)),
                    )[:12]
                ],
                "staff": self.staff_me(player_id),
                "sanctions": self.active_sanctions(player_id),
            }

    def buy_cosmetic(self, player_id: str, item_id: str) -> dict[str, Any]:
        with self.store._lock:
            a = self._ensure_account(player_id)
            item = next((x for x in self._global()["config"].get("cosmetics", []) if x["id"] == item_id), None)
            if not item:
                return {"ok": False, "code": "item_not_found"}
            # Kalıcı ürün ikinci kez satın alınamaz (para çekilmez).
            if item_id in a["inventory"]:
                return {"ok": True, "already_owned": True, "item": deepcopy(item)}
            if not _store_visible(item):
                return {"ok": False, "code": "item_not_on_sale"}
            need_vip = int(item.get("min_vip", 0) or 0)
            if need_vip and int((a.get("vip") or {}).get("level", 0) or 0) < need_vip:
                return {"ok": False, "code": "vip_required", "required": need_vip}
            price = _effective_price(item)
            currency = item.get("currency", "coins")
            key = "chips" if currency == "coins" else "diamonds"
            from app.services.account_store import spendable_chips
            if (spendable_chips(a) if key == "chips" else int(a.get(key, 0))) < price:
                return {"ok": False, "code": f"insufficient_{currency}"}
            a[key] = int(a.get(key, 0)) - price
            if key == "chips":
                a["stats"]["chips_spent"] = int(a["stats"].get("chips_spent", 0)) + price
            a["inventory"].append(item_id)
            hist = a.setdefault("purchase_history", [])
            hist.append({"item_id": item_id, "name": item.get("name"), "category": item.get("category"), "price": price, "currency": currency, "at": _now()})
            a["purchase_history"] = hist[-200:]
            sales = self._global().setdefault("cosmetic_sales", {}).setdefault(item_id, {"count": 0, "coins": 0, "diamonds": 0})
            sales["count"] += 1
            sales["coins" if currency == "coins" else "diamonds"] += price
            sales["last_at"] = _now()
            self.store._save()
            return {"ok": True, "item": deepcopy(item), "wallet": {"coins": a["chips"], "diamonds": a["diamonds"], "tickets": a["tickets"]}}

    def unequip(self, player_id: str, category: str) -> dict[str, Any]:
        """Kategoriyi varsayılana döndürür (ör. müzik → OkeyX varsayılan müziği)."""
        with self.store._lock:
            a = self._ensure_account(player_id)
            if category not in COSMETIC_CATEGORIES:
                return {"ok": False, "code": "invalid_category"}
            default = next((x["id"] for x in self._global()["config"].get("cosmetics", []) if x.get("category") == category and x.get("default")), None)
            if default:
                if default not in a["inventory"]:
                    a["inventory"].append(default)
                a["equipped"][category] = default
            else:
                a["equipped"].pop(category, None)
            self.store._save()
            return {"ok": True, "equipped": deepcopy(a["equipped"])}

    def inventory_view(self, player_id: str) -> dict[str, Any]:
        with self.store._lock:
            a = self._ensure_account(player_id)
            cat = {x["id"]: x for x in self._global()["config"].get("cosmetics", [])}
            owned = []
            for iid in a["inventory"]:
                item = cat.get(iid)
                if not item:
                    continue
                owned.append({**deepcopy(item), "equipped": a["equipped"].get(item["category"]) == iid, "on_sale": _store_visible(item)})
            return {"ok": True, "items": owned, "equipped": deepcopy(a["equipped"]), "history": list(reversed(a.get("purchase_history", [])))[:100]}

    # ───────── Mağaza yönetimi (CRUD) ─────────
    def _require_store(self, actor: str) -> None:
        from app.services.community import Community
        if "store.manage" not in Community(self.store).perms_of(actor):
            raise PermissionError("staff_permission_denied")

    def staff_store_list(self, actor: str) -> dict[str, Any]:
        self._require_store(actor)
        with self.store._lock:
            sales = self._global().get("cosmetic_sales", {})
            owners: dict[str, int] = {}
            for acc in self.store._data.get("accounts", {}).values():
                for iid in acc.get("inventory", []) or []:
                    owners[iid] = owners.get(iid, 0) + 1
            items = []
            for it in self._global()["config"].get("cosmetics", []):
                items.append({**deepcopy(it), "on_sale": _store_visible(it), "sales": deepcopy(sales.get(it["id"], {"count": 0, "coins": 0, "diamonds": 0})), "owners": owners.get(it["id"], 0)})
            items.sort(key=lambda x: (x.get("category", ""), not x.get("featured"), int(x.get("sort_order", 500) or 500)))
            return {"ok": True, "items": items, "categories": sorted(COSMETIC_CATEGORIES)}

    def staff_store_upsert(self, actor: str, payload: dict[str, Any]) -> dict[str, Any]:
        self._require_store(actor)
        cat = str(payload.get("category") or "")
        item_id = str(payload.get("id") or "").strip()[:48]
        with self.store._lock:
            rows = self._global()["config"].setdefault("cosmetics", [])
            item = next((x for x in rows if x.get("id") == item_id), None) if item_id else None
            creating = item is None
            if creating:
                if cat not in COSMETIC_CATEGORIES:
                    return {"ok": False, "code": "invalid_category"}
                name = str(payload.get("name") or "").strip()
                if len(name) < 2:
                    return {"ok": False, "code": "name_required"}
                item = {"id": item_id or f"{cat}_{uuid.uuid4().hex[:6]}", "category": cat, "name": name[:40], "currency": "coins", "price": 0, "rarity": "common", "created_at": _now()}
                if any(x.get("id") == item["id"] for x in rows):
                    return {"ok": False, "code": "id_taken"}
            before = deepcopy(item)
            if "name" in payload and str(payload["name"]).strip():
                item["name"] = str(payload["name"]).strip()[:40]
            for k, n in (("description", 240), ("image_url", 400), ("preview_url", 400), ("track_url", 400), ("sound_url", 400), ("anim_url", 400), ("campaign_url", 400), ("badge", 16)):
                if k in payload:
                    v = str(payload.get(k) or "").strip()[:n]
                    if k.endswith("_url") and v and not v.startswith("https://"):
                        return {"ok": False, "code": f"{k}_must_be_https"}
                    item[k] = v
            if "price" in payload:
                item["price"] = max(0, min(1_000_000_000, int(payload["price"])))
            if payload.get("currency") in ("coins", "diamonds"):
                item["currency"] = payload["currency"]
            if payload.get("rarity") in ("common", "rare", "epic", "legendary"):
                item["rarity"] = payload["rarity"]
            if "discount_percent" in payload:
                item["discount_percent"] = max(0, min(90, int(payload["discount_percent"])))
            for k in ("sale_starts_at", "sale_ends_at"):
                if k in payload:
                    item[k] = int(payload[k]) if payload[k] else None
            if item.get("sale_starts_at") and item.get("sale_ends_at") and item["sale_ends_at"] <= item["sale_starts_at"]:
                return {"ok": False, "code": "invalid_sale_window"}
            for k in ("active", "featured", "store_hidden"):
                if k in payload:
                    item[k] = bool(payload[k])
            if "sort_order" in payload:
                item["sort_order"] = max(0, min(9999, int(payload["sort_order"])))
            item["updated_at"] = _now()
            if creating:
                rows.append(item)
            self._global()["config"]["version"] = int(self._global()["config"].get("version", 1)) + 1
            self._audit(actor, "store_create" if creating else "store_update", item_id=item["id"], before=None if creating else before, after=deepcopy(item))
            self.store._save()
            return {"ok": True, "item": deepcopy(item), "created": creating}

    def staff_store_archive(self, actor: str, item_id: str, archived: bool = True) -> dict[str, Any]:
        """Arşiv: ürün satıştan kalkar, kimsenin envanterinden silinmez;
        sahipleri kuşanmaya devam eder. Varsayılan ürün arşivlenemez."""
        self._require_store(actor)
        with self.store._lock:
            item = next((x for x in self._global()["config"].get("cosmetics", []) if x.get("id") == item_id), None)
            if not item:
                return {"ok": False, "code": "item_not_found"}
            if item.get("default") and archived:
                return {"ok": False, "code": "cannot_archive_default"}
            item["archived"] = bool(archived)
            item["archived_at"] = _now() if archived else None
            self._audit(actor, "store_archive" if archived else "store_unarchive", item_id=item_id)
            self.store._save()
            return {"ok": True, "item": deepcopy(item)}

    def equip(self, player_id: str, item_id: str) -> dict[str, Any]:
        with self.store._lock:
            a = self._ensure_account(player_id)
            item = next((x for x in self._global()["config"].get("cosmetics", []) if x["id"] == item_id), None)
            if not item:
                return {"ok": False, "code": "item_not_found"}
            if item_id not in a["inventory"]:
                return {"ok": False, "code": "item_not_owned"}
            a["equipped"][item["category"]] = item_id
            self.store._save()
            return {"ok": True, "equipped": deepcopy(a["equipped"])}

    def grant_verified_purchase(self, player_id: str, sku: str, receipt_id: str, amount_minor: int, currency: str = "TRY", provider: str = "test", elite_expiry_epoch: int | None = None) -> dict[str, Any]:
        with self.store._lock:
            a = self._ensure_account(player_id)
            cfg = self._global()["config"]
            product = next((x for x in cfg.get("billing_products", []) if x["sku"] == sku), None)
            if not product:
                product = next((x for x in DEFAULT_PHASE4_CONFIG.get("billing_products", []) if x["sku"] == sku), None)
            if not product:
                return {"ok": False, "code": "sku_not_found"}
            key = f"{provider}:{receipt_id}"
            receipts = self._global()["receipts"]
            if key in receipts:
                prior = receipts[key]
                return {"ok": prior.get("status") == "verified", "code": "already_processed", "receipt": deepcopy(prior), "hub": self.hub(player_id)}
            if product.get("first_purchase") and any(r.get("player_id") == player_id and r.get("status") == "verified" for r in receipts.values()):
                return {"ok": False, "code": "first_purchase_only"}
            grant = {"coins": int(product.get("coins", 0)), "diamonds": int(product.get("diamonds", 0)), "tickets": int(product.get("tickets", 0)), "cup_tickets": int(product.get("cup_tickets", 0)), "slot_vouchers":{str(k):int(v) for k,v in (product.get("slot_vouchers") or {}).items()}, "inventory": list(product.get("inventory", [])), "premium_pass": bool(product.get("premium_pass"))}
            inventory_before = set(a.get("inventory") or [])
            grant["inventory_preowned"] = [item for item in grant["inventory"] if item in inventory_before]
            grant["inventory_added"] = [item for item in grant["inventory"] if item not in inventory_before]
            if grant["coins"] > 0:
                from app.services.account_store import CHIPS_CAP
                if int(a.get("chips", 0) or 0) + grant["coins"] > CHIPS_CAP:
                    # Do not acknowledge/consume a verified Play purchase until
                    # its full catalog grant can be delivered without clipping.
                    return {"ok": False, "code": "wallet_capacity_reached"}
            a["chips"] += grant["coins"]
            a["diamonds"] += grant["diamonds"]
            a["tickets"] += grant["tickets"]
            a["cup_tickets"] += grant["cup_tickets"]
            for _d,_n in grant["slot_vouchers"].items():a["slot_vouchers"][_d]=int(a["slot_vouchers"].get(_d,0))+_n
            a["stats"]["chips_won"] += grant["coins"]
            for item in grant["inventory"]:
                if item not in a["inventory"]:
                    a["inventory"].append(item)
            if grant["premium_pass"]:
                season, p = pass_season(), a["okey_pass"]
                if p.get("premium"):
                    # Bu sezon zaten açık: ikinci ödeme boşa gitmez, sonraki sezona yazılır.
                    p["premium_next"] = grant["pass_season"] = pass_season(season["ends_at"] + 60)["season_id"]
                else:
                    p["premium"] = True
                    grant["pass_season"] = season["season_id"]
                    self._extend_pass_perks(a, season["ends_at"])
            if int(product.get("elite_days", 0) or 0) > 0:
                from app.services.fun_world import FunWorld
                grant["elite_days"] = int(product["elite_days"])
                if elite_expiry_epoch is not None:
                    now = _now()
                    em = a.setdefault("elite_member", {"until": 0, "since": now, "months": 0})
                    em["until"] = max(int(em.get("until", 0) or 0), int(elite_expiry_epoch))
                    em["months"] = int(em.get("months", 0) or 0) + max(1, grant["elite_days"] // 30)
                    em.setdefault("since", now)
                    grant["elite_expiry_epoch"] = int(elite_expiry_epoch)
                else:
                    FunWorld(self.store).grant_elite(a, grant["elite_days"])
            vip = a["vip"]
            vip["lifetime_spend_minor"] = int(vip.get("lifetime_spend_minor", 0)) + max(0, int(amount_minor))
            old_level = int(vip.get("level", 0))
            new_level = self._recompute_vip(a)
            receipt = {"player_id": player_id, "sku": sku, "provider": provider, "receipt_id": receipt_id, "amount_minor": max(0, int(amount_minor)), "currency": currency[:3].upper(), "status": "verified", "grant": grant, "created_at": _now()}
            receipts[key] = receipt
            product_title=str(product.get('title') or 'paket')
            self.store.record_activity('purchase',player_id,f'{a["name"]} {product_title} aldı',{'sku':sku,'coins':grant['coins'],'diamonds':grant['diamonds']})
            if new_level > old_level:
                self.store.add_notification(player_id, "VIP yükseldi!", f"VIP {new_level} seviyesine ulaştın.", "vip")
            self.store._save()
            return {"ok": True, "receipt": deepcopy(receipt), "vip_level_up": new_level > old_level, "hub": self.hub(player_id)}

    def refund_purchase(self, provider: str, receipt_id: str, reason: str = "refund") -> dict[str, Any]:
        with self.store._lock:
            key = f"{provider}:{receipt_id}"
            r = self._global()["receipts"].get(key)
            if not r:
                return {"ok": False, "code": "receipt_not_found"}
            if r.get("status") in {"refunded", "chargeback"}:
                return {"ok": True, "already_reversed": True}
            a = self._ensure_account(r["player_id"])
            grant = r.get("grant", {})
            a["chips"] = max(0, int(a["chips"]) - int(grant.get("coins", 0)))
            a["diamonds"] = max(0, int(a["diamonds"]) - int(grant.get("diamonds", 0)))
            a["tickets"] = max(0, int(a["tickets"]) - int(grant.get("tickets", 0)))
            # Kullanılmış bilet geri alınamaz: karşılığı (200.000 altın) borca yazılır.
            _bought=int(grant.get("cup_tickets",0));_take=min(int(a["cup_tickets"]),_bought);a["cup_tickets"]-=_take
            _claw=(_bought-_take)*200_000
            for _d,_n in (grant.get("slot_vouchers") or {}).items():
                _cur=int(a["slot_vouchers"].get(str(_d),0));_take=min(_cur,int(_n));a["slot_vouchers"][str(_d)]=_cur-_take;_claw+=(int(_n)-_take)*int(_d)
            if _claw>0:
                _take=min(int(a["chips"]),_claw);a["chips"]-= _take;a["economy_debt_coins"]=int(a.get("economy_debt_coins",0))+(_claw-_take)
            if int(grant.get("elite_days", 0) or 0) > 0:
                em = a.get("elite_member") or {}
                if em.get("until"):
                    em["until"] = max(_now(), int(em["until"]) - int(grant["elite_days"]) * 86_400)
            if grant.get("premium_pass"):
                self._refund_pass(a, r)
            # Kalıcı kozmetik paketleri de Google iadesiyle geri alınır. Daha önce
            # envanterde olan veya başka geçerli bir satın almanın verdiği ürün korunur.
            other_receipt_items = {
                item
                for other in self._global()["receipts"].values()
                if other is not r and other.get("player_id") == r["player_id"] and other.get("status") == "verified"
                for item in (other.get("grant") or {}).get("inventory", [])
            }
            preowned = set(grant.get("inventory_preowned") or [])
            for item_id in grant.get("inventory_added") or []:
                if item_id in preowned or item_id in other_receipt_items or item_id not in a["inventory"]:
                    continue
                a["inventory"].remove(item_id)
                cosmetic = next((x for x in self._global()["config"].get("cosmetics", []) if x.get("id") == item_id), None)
                if cosmetic and a.get("equipped", {}).get(cosmetic.get("category")) == item_id:
                    category = cosmetic.get("category")
                    default = next((x.get("id") for x in self._global()["config"].get("cosmetics", []) if x.get("category") == category and x.get("default")), None)
                    if default:
                        if default not in a["inventory"]:
                            a["inventory"].append(default)
                        a["equipped"][category] = default
                    else:
                        a["equipped"].pop(category, None)
            vip = a["vip"]
            vip["lifetime_spend_minor"] = max(0, int(vip.get("lifetime_spend_minor", 0)) - int(r.get("amount_minor", 0)))
            self._reverse_vip_gifts(r["player_id"], a, self._recompute_vip(a))
            r["status"] = "chargeback" if reason == "chargeback" else "refunded"
            r["reversed_at"] = _now()
            r["reverse_reason"] = reason[:64]
            if reason == "chargeback":
                flags = a.setdefault("security", {}).setdefault("risk_flags", [])
                if "chargeback" not in flags:
                    flags.append("chargeback")
            self._global()["refund_events"].append({"receipt_id": receipt_id, "provider": provider, "reason": reason, "player_id": r["player_id"], "created_at": _now()})
            self._global()["refund_events"] = self._global()["refund_events"][-500:]
            self.store._save()
            return {"ok": True, "status": r["status"], "vip": self._vip_view(a)}

    def claim_vip_daily(self, player_id: str) -> dict[str, Any]:
        with self.store._lock:
            a = self._ensure_account(player_id)
            vip = a["vip"]
            if vip.get("claimed_daily") == _day_key():
                return {"ok": False, "code": "already_claimed"}
            level = self._recompute_vip(a)
            if level < 1:
                return {"ok": False, "code": "vip_required"}
            cfg = self._global()["config"]["vip"]
            if (self._global()["config"].get("elite") or {}).get("enabled"):
                coins = vip_daily_coins(level)
            else:
                coins = int(cfg.get("daily_coin_base", 1000)) + level * int(cfg.get("daily_coin_per_level", 150))
            tickets = vip_daily_tickets(level)
            a["chips"] += coins
            a["cup_tickets"] += tickets
            a["stats"]["chips_won"] += coins
            vip["claimed_daily"] = _day_key()
            self.store._save()
            return {"ok": True, "coins": coins, "cup_tickets": tickets, "vip": self._vip_view(a)}

    def _item_or_price(self, a: dict[str, Any], item_id: str | None, grant: dict[str, Any]) -> None:
        """Eşyayı ödüle yazar; oyuncuda zaten varsa yerine mağaza fiyatını ekler."""
        if not item_id:
            return
        if item_id in a["inventory"]:
            cosmetic = self._cosmetic(item_id) or {}
            key = "diamonds" if cosmetic.get("currency") == "diamonds" else "coins"
            grant[key] = int(grant.get(key, 0)) + int(cosmetic.get("price", 0))
        else:
            grant["item"] = item_id

    def _backfill_vip_items(self, a: dict[str, Any], elite: dict[str, Any]) -> None:
        """1.1.49'da hediyesini alanlar, o seviyelere sonradan eklenen eşyayı da alır."""
        gifts = a["vip"].get("gifts") or {}
        old = [k for k, g in gifts.items() if int(g.get("items_v", 1)) < 2]
        if not old:
            return
        items = {str(r["level"]): r.get("item") for r in self._vip_ladder_view(elite)}
        for key in old:
            grant = gifts[key]
            grant["items_v"] = 2
            if int(key) in VIP_FIRST_ITEM_LEVELS:
                continue
            extra: dict[str, Any] = {}
            self._item_or_price(a, items.get(key), extra)
            self._grant_reward(a, extra)
            for k in ("coins", "diamonds"):
                grant[k] = int(grant.get(k, 0)) + int(extra.get(k, 0))
            if extra.get("item"):
                grant["item"] = extra["item"]
        self.store._save()

    def claim_vip_gifts(self, player_id: str) -> dict[str, Any]:
        """Ulaşılan ve henüz alınmamış bütün seviye hediyelerini tek seferde verir.
        Tek alışverişte birkaç seviye atlayan oyuncu aradakileri de alır."""
        from app.services.account_store import CHIPS_CAP
        with self.store._lock:
            a = self._ensure_account(player_id)
            vip = a["vip"]
            level = self._recompute_vip(a)
            elite = self._global()["config"].get("elite") or {}
            if not elite.get("enabled"):
                return {"ok": False, "code": "disabled"}
            done = vip.setdefault("gifts", {})
            rows = [x for x in self._vip_ladder_view(elite) if x["level"] <= level and str(x["level"]) not in done]
            if not rows:
                return {"ok": False, "code": "already_claimed" if level else "vip_required"}
            grants: dict[str, dict[str, Any]] = {}
            for row in rows:
                grant: dict[str, Any] = {"coins": row["coins"], "diamonds": row["diamonds"], "at": _now()}
                grant["items_v"] = 2
                self._item_or_price(a, row.get("item"), grant)
                grants[str(row["level"])] = grant
            coins = sum(g["coins"] for g in grants.values())
            if int(a.get("chips", 0) or 0) + coins > CHIPS_CAP:
                return {"ok": False, "code": "wallet_capacity_reached"}
            diamonds = sum(g["diamonds"] for g in grants.values())
            items = [g["item"] for g in grants.values() if g.get("item")]
            a["chips"] += coins
            a["diamonds"] += diamonds
            a["inventory"].extend(items)
            a["stats"]["chips_won"] += coins
            done.update(grants)
            self.store._save()
            return {"ok": True, "coins": coins, "diamonds": diamonds, "items": items, "levels": [int(x) for x in grants], "vip": self._vip_view(a)}

    def _refund_pass(self, a: dict[str, Any], receipt: dict[str, Any]) -> None:
        """Pass iadesi: yalnız o sezonun hakkı ve o sezondan alınan Pass ödülleri geri alınır."""
        p, season_id = a["okey_pass"], (receipt.get("grant") or {}).get("pass_season")
        if season_id and p.get("premium_next") == season_id:
            p.pop("premium_next")
            return
        if season_id and p.get("season_id") != season_id:
            # Geçen sezonun iadesi: o sezonda alınan Pass ödülleri geri alınır.
            if (p.get("previous") or {}).get("season_id") == season_id:
                for paid in p.pop("previous")["paid"].values():
                    self._take_back(a, receipt["player_id"], paid)
            return
        if p.get("premium_next"):
            # Sonraki sezon için ödenmiş Pass bu sezona kayar; oyuncu açıkta kalmaz.
            p.pop("premium_next")
            for x in self._global()["receipts"].values():
                if x is not receipt and x.get("player_id") == receipt["player_id"] and x.get("sku") == receipt["sku"] and x.get("status") == "verified" and (x.get("grant") or {}).get("pass_season", "") > str(season_id):
                    x["grant"]["pass_season"] = season_id
            return
        p["premium"] = False
        em = a.get("elite_member") or {}
        if em.get("until"):
            em["until"] = min(int(em["until"]), _now())
        for paid in (p.pop("premium_paid", {}) or {}).values():
            self._take_back(a, receipt["player_id"], paid)
        p["claimed_premium"] = []

    def _take_back(self, a: dict[str, Any], player_id: str, grant: dict[str, Any]) -> None:
        """Verilmiş ödülü geri alır; harcanmış altın borç yazılır, bakiye eksiye düşmez."""
        coins = int(grant.get("coins", 0))
        taken = min(max(0, int(a["chips"])), coins)
        a["chips"] = int(a["chips"]) - taken
        if coins > taken:
            a["economy_debt_coins"] = int(a.get("economy_debt_coins", 0)) + coins - taken
        a["diamonds"] = max(0, int(a["diamonds"]) - int(grant.get("diamonds", 0)))
        a["tickets"] = max(0, int(a["tickets"]) - int(grant.get("tickets", 0)))
        a["cup_tickets"] = max(0, int(a["cup_tickets"]) - int(grant.get("cup_tickets", 0)))
        item_id = grant.get("item")
        if not item_id or item_id not in a["inventory"]:
            return
        if any(x.get("player_id") == player_id and x.get("status") == "verified" and item_id in ((x.get("grant") or {}).get("inventory") or [])
               for x in self._global()["receipts"].values()):
            return
        a["inventory"].remove(item_id)
        category = (self._cosmetic(item_id) or {}).get("category")
        if category and a["equipped"].get(category) == item_id:
            default = next((x["id"] for x in self._global()["config"].get("cosmetics", []) if x.get("category") == category and x.get("default")), None)
            if default:
                a["equipped"][category] = default
            else:
                a["equipped"].pop(category, None)

    def _reverse_vip_gifts(self, player_id: str, a: dict[str, Any], level: int) -> None:
        """İadeyle seviye düşerse o seviyenin hediyesi de geri alınır."""
        gifts = a["vip"].get("gifts") or {}
        for key in [x for x in gifts if int(x) > level]:
            self._take_back(a, player_id, gifts.pop(key))

    def claim_pass_task(self, player_id: str, task_id: str) -> dict[str, Any]:
        with self.store._lock:
            a = self._ensure_account(player_id)
            view = self._pass_view(a, player_id)
            task = next((x for x in view["tasks"] if x["id"] == task_id), None)
            if not task:
                return {"ok": False, "code": "task_not_found"}
            if task["claimed"]:
                return {"ok": False, "code": "already_claimed"}
            if not task["complete"]:
                return {"ok": False, "code": "not_complete"}
            a["okey_pass"].setdefault("task_claims", []).append(task_id)
            a["okey_pass"]["points"] = int(a["okey_pass"].get("points", 0)) + int(task.get("points", 0))
            self.store._save()
            return {"ok": True, "points": int(task["points"]), "pass": self._pass_view(a, player_id)}

    def _grant_reward(self, a: dict[str, Any], reward: dict[str, Any]) -> None:
        coins = int(reward.get("coins", 0)); diamonds = int(reward.get("diamonds", 0)); tickets = int(reward.get("tickets", 0))
        a["chips"] += coins; a["diamonds"] += diamonds; a["tickets"] += tickets
        a["cup_tickets"] += int(reward.get("cup_tickets", 0))
        a["stats"]["chips_won"] += coins
        item = reward.get("item")
        if item and item not in a["inventory"]:
            a["inventory"].append(item)

    def claim_pass_level(self, player_id: str, level: int, premium: bool = False) -> dict[str, Any]:
        with self.store._lock:
            a = self._ensure_account(player_id)
            view = self._pass_view(a, player_id)
            if level < 1 or level > int(view["max_level"]):
                return {"ok": False, "code": "level_invalid"}
            if level > int(view["level"]):
                return {"ok": False, "code": "level_locked"}
            bucket = "claimed_premium" if premium else "claimed_free"
            if premium and not a["okey_pass"].get("premium"):
                return {"ok": False, "code": "premium_required"}
            if level in a["okey_pass"].get(bucket, []):
                return {"ok": False, "code": "already_claimed"}
            reward = self._pass_rewards(a["okey_pass"]["season_id"])[1 if premium else 0].get(str(level))
            if not reward:
                return {"ok": False, "code": "no_reward_at_level"}
            paid = self._pay_pass(a, a["okey_pass"], level, premium, reward)
            self.store._save()
            return {"ok": True, "reward": paid, "pass": self._pass_view(a, player_id)}

    def claim_pass_all(self, player_id: str) -> dict[str, Any]:
        with self.store._lock:
            a = self._ensure_account(player_id)
            self._sync_pass(a, player_id)
            total = self._pay_waiting_pass(a, a["okey_pass"])
            if not total["count"]:
                return {"ok": False, "code": "already_claimed"}
            self.store._save()
            return {"ok": True, **total, "pass": self._pass_view(a, player_id)}

    def ad_state(self, player_id: str, _locked: bool = False) -> dict[str, Any]:
        def body() -> dict[str, Any]:
            a = self._ensure_account(player_id)
            ads = a["ads"]
            if ads.get("day") != _day_key():
                ads.update({"day": _day_key(), "rewarded_claims": 0, "last_rewarded_at": 0})
            cfg = self._global()["config"]
            cooldown = max(0, int(cfg.get("rewarded_cooldown_seconds", 180)))
            next_at = int(ads.get("last_rewarded_at", 0)) + cooldown
            return {"enabled": bool(cfg.get("ads_enabled", True)), "rewarded_claims": int(ads.get("rewarded_claims", 0)), "rewarded_daily_limit": int(cfg.get("rewarded_daily_limit", 8)), "next_rewarded_at": next_at, "can_rewarded": int(ads.get("rewarded_claims", 0)) < int(cfg.get("rewarded_daily_limit", 8)) and _now() >= next_at, "coin_amount": int(cfg.get("rewarded_coin_amount", 3500)), "ticket_amount": int(cfg.get("rewarded_ticket_amount", 1)), "diamond_amount": int(cfg.get("rewarded_diamond_amount", 0) or 0), "interstitial_every_matches": int(cfg.get("interstitial_every_matches", 3)), "interstitial_min_seconds": int(cfg.get("interstitial_min_seconds", 240))}
        if _locked:
            return body()
        with self.store._lock:
            out = body(); self.store._save(); return out

    def match_transition_ad(self, player_id: str) -> dict[str, Any]:
        with self.store._lock:
            a = self._ensure_account(player_id)
            cfg = self._global()["config"]
            ads = a["ads"]
            ads["match_transitions"] = int(ads.get("match_transitions", 0)) + 1
            vip_level = int(a.get("vip", {}).get("level", 0))
            if not bool(cfg.get("ads_enabled", True)):
                self.store._save(); return {"ok": True, "show_interstitial": False, "reason": "ads_disabled"}
            if vip_level > 0:
                self.store._save(); return {"ok": True, "show_interstitial": False, "reason": "vip_ad_free"}
            if int((a.get("elite_member") or {}).get("until", 0) or 0) > _now():
                self.store._save(); return {"ok": True, "show_interstitial": False, "reason": "elite_ad_free"}
            every = max(1, int(cfg.get("interstitial_every_matches", 3)))
            min_seconds = max(0, int(cfg.get("interstitial_min_seconds", 240)))
            due_by_count = int(ads["match_transitions"]) % every == 0
            due_by_time = _now() - int(ads.get("last_interstitial_at", 0)) >= min_seconds
            show = due_by_count and due_by_time
            if show:
                ads["last_interstitial_at"] = _now()
            self.store._save()
            return {"ok": True, "show_interstitial": show, "reason": "due" if show else "rate_limited", "transitions": int(ads["match_transitions"]), "every": every, "min_seconds": min_seconds}

    def start_ad_session(self, player_id: str, reward_kind: str) -> dict[str, Any]:
        if reward_kind not in {"coins", "ticket", "diamonds"}:
            return {"ok": False, "code": "reward_kind_invalid"}
        if reward_kind == "diamonds" and int(self._global()["config"].get("rewarded_diamond_amount", 0) or 0) <= 0:
            return {"ok": False, "code": "reward_kind_disabled"}
        with self.store._lock:
            a = self._ensure_account(player_id)
            state = self.ad_state(player_id, _locked=True)
            if not state["can_rewarded"]:
                return {"ok": False, "code": "ad_rate_limited", "ads": state}
            token = secrets.token_urlsafe(24)
            self._global()["ad_sessions"][token] = {"player_id": player_id, "reward_kind": reward_kind, "created_at": _now(), "used": False}
            self.store._save()
            return {"ok": True, "token": token, "expires_at": _now() + 15 * 60}

    def claim_ad_reward(self, player_id: str, token: str) -> dict[str, Any]:
        with self.store._lock:
            a = self._ensure_account(player_id)
            s = self._global()["ad_sessions"].get(token)
            if not s or s.get("player_id") != player_id:
                return {"ok": False, "code": "ad_session_invalid"}
            if s.get("used"):
                return {"ok": False, "code": "ad_session_used"}
            if _now() - int(s.get("created_at", 0)) > 15 * 60:
                return {"ok": False, "code": "ad_session_expired"}
            # Ödül YALNIZ Google AdMob'un imzalı sunucu doğrulaması (SSV) geldikten
            # sonra verilir. İmza yoksa reklam izlenmiş sayılmaz (istemci yanıtına güvenilmez).
            if not s.get("ssv_verified"):
                return {"ok": False, "code": "ad_not_verified_yet", "retry_after": 3}
            state = self.ad_state(player_id, _locked=True)
            if not state["can_rewarded"]:
                return {"ok": False, "code": "ad_rate_limited", "ads": state}
            s["used"] = True; s["used_at"] = _now()
            kind = s["reward_kind"]
            cfg = self._global()["config"]
            reward = {"coins": int(cfg.get("rewarded_coin_amount", 3500)), "diamonds": int(cfg.get("rewarded_diamond_amount", 0) or 0)}.get(kind, int(cfg.get("rewarded_ticket_amount", 1)))
            if kind == "coins":
                a["chips"] += reward; a["stats"]["chips_won"] += reward
            elif kind == "diamonds":
                # Panelden kapatıldıysa (0) oturum açıkken bile elmas verilmez.
                if reward <= 0:
                    return {"ok": False, "code": "reward_kind_disabled"}
                # Elmaslı reklamın kendi günlük sınırı (altınlı reklamdan ayrı).
                day = _day_key()
                ads = a.setdefault("ads", {})
                if ads.get("diamond_day") != day:
                    ads["diamond_day"], ads["diamond_claims"] = day, 0
                if int(ads.get("diamond_claims", 0)) >= int(cfg.get("rewarded_diamond_daily_limit", 5) or 5):
                    return {"ok": False, "code": "ad_rate_limited"}
                ads["diamond_claims"] = int(ads.get("diamond_claims", 0)) + 1
                a["diamonds"] += reward
                a.setdefault("ads", {})["diamonds_earned"] = int(a["ads"].get("diamonds_earned", 0) or 0) + reward
            else:
                a["tickets"] += reward
            a["ads"]["rewarded_claims"] = int(a["ads"].get("rewarded_claims", 0)) + 1
            a["ads"]["last_rewarded_at"] = _now()
            self.store._save()
            return {"ok": True, "kind": kind, "reward": reward, "wallet": {"coins": a["chips"], "diamonds": a["diamonds"], "tickets": a["tickets"]}, "ads": self.ad_state(player_id, _locked=True)}

    def mark_ad_ssv(self, token: str, transaction_id: str, reward_item: str = "", user_id: str = "") -> dict[str, Any]:
        with self.store._lock:
            sessions = self._global()["ad_sessions"]
            s = sessions.get(token)
            if not s:
                return {"ok": False, "code": "ad_session_invalid"}
            # Uygulama SSV'ye oyuncu kimliğini (user_id) yollar: başka oyuncunun
            # oturumunu doğrulatmak mümkün olmasın.
            if user_id and user_id != s.get("player_id"):
                return {"ok": False, "code": "ad_user_mismatch"}
            if not transaction_id:
                return {"ok": False, "code": "ad_transaction_missing"}
            seen = self._global().setdefault("ad_ssv_tx", [])
            if transaction_id in seen:
                # Aynı Google işlemi ikinci kez gelirse yeni bir oturumu doğrulamaz.
                return {"ok": True, "duplicate": True}
            if s.get("ssv_verified"):
                return {"ok": True, "duplicate": True}
            s["ssv_verified"] = True; s["ssv_tx"] = transaction_id; s["ssv_at"] = _now()
            if transaction_id:
                seen.append(transaction_id); del seen[:-2000]
            self.store._save()
            return {"ok": True}

    SALON_START=20_000
    SALON_DAILY=15_000

    def _salon_ensure(self,a):
        if "salon_chips" not in a:a["salon_chips"]=self.SALON_START
        return a

    def salon_claim(self,player_id:str)->dict[str,Any]:
        """Günlük Salon hakkı: satın alınmaz, yalnız oynayarak/giriş yaparak kazanılır."""
        with self.store._lock:
            a=self._salon_ensure(self._ensure_account(player_id));today=_day_key()
            if a.get("salon_daily_day")==today:return {"ok":False,"code":"already_claimed","salon_chips":int(a["salon_chips"])}
            a["salon_daily_day"]=today;a["salon_chips"]=int(a["salon_chips"])+self.SALON_DAILY
            self.store._save();return {"ok":True,"granted":self.SALON_DAILY,"salon_chips":int(a["salon_chips"])}

    def side_game_catalog(self) -> dict[str, Any]:
        root=self._global()["config"];controls=root.get("chance_controls") or {}
        if not bool(controls.get("enabled",True)):return {"disabled":True,"cash_or_withdrawal":False,"real_money_prizes":False}
        cfg=deepcopy(root.get("side_games",{}))
        return {"slot":{**slot_catalog(cfg.get("slot",{})),"pools":pools_view(ensure_pools(self._global()))},"horse":horse_catalog(cfg.get("horse",{})),"circus":circus_catalog(cfg.get("circus",{})),"drop":drop_catalog(cfg.get("drop",{})),"tower":tower_catalog(cfg.get("tower",{})),"scratch":scratch_catalog(cfg.get("scratch",{})),"guess":guess_catalog(cfg.get("guess",{})),"cash_or_withdrawal":False,"real_money_prizes":False,"currency":"salon_chips","purchasable_tickets":False,"earned_only":True}

    def play_side_game(self,player_id:str,game:str,choice:int|None=None,wager:int|None=None,use_voucher:bool=False,action:str|None=None,challenge_id:str|None=None,active_lines:list[int]|None=None)->dict[str,Any]:
        with self.store._lock:
            a=self._ensure_account(player_id);cfg=self._global()["config"].get("side_games",{}).get(game)
            if not cfg:return {"ok":False,"code":"game_not_found"}
            if use_voucher:return {"ok":False,"code":"vouchers_disabled"}
            # Salon yalnız kazanılmış bakiye ile oynanır: gerçek altın havuzu ayrılır,
            # motor salon bakiyesi üzerinde çalışır, bitince gerçek altın geri konur.
            self._salon_ensure(a);_real_chips=int(a.get("chips",0));a["chips"]=int(a["salon_chips"])
            # Salon ve masa bakiyeleri birbirinden bağımsızdır. Motor geçici olarak
            # salon bakiyesini "chips" alanında kullanırken masa giriş ücretleri için
            # ayrılmış kilitler bu geçici bakiyeye uygulanmamalıdır. Kilitleri yalnızca
            # bu işlem süresince devre dışı bırak; işlem sonunda aynen geri yükle.
            _match_locks=a.get("match_locks")
            a["match_locks"]={}
            # Geçici takas sırasında diske/Supabase'e yazılmasın: _save sonda tek sefer çağrılır.
            _orig_save=self.store._save;self.store._save=lambda:None
            try:
                out=self._play_side_game_inner(a,player_id,game,cfg,choice,wager,use_voucher,action,challenge_id,active_lines)
            finally:
                self.store._save=_orig_save
                a["salon_chips"]=max(0,int(a.get("chips",0)));a["chips"]=_real_chips
                if _match_locks is None:
                    a.pop("match_locks",None)
                else:
                    a["match_locks"]=_match_locks
            if game=="slot" and isinstance(out,dict) and out.get("ok",True) is not False and "multiplier" in out:
                try:
                    from .food import on_slot as _food_on_slot
                    drop=_food_on_slot(a,float(out.get("multiplier",0) or 0),int(time.time()))
                    if drop:out["food_drop"]=drop
                    from .food import chest as _food_chest
                    out["food_chest"]=_food_chest(a)
                    if maybe_drop(a,"slot"):out["cup_ticket_drop"]=1
                except Exception:
                    pass
                # Sosyal salon: odaya kazanç, büyük kazanç duyurusu, günlük sıralama.
                try:
                    from . import slot_rooms
                    slot_rooms.on_spin(player_id,a,out,self._global())
                except Exception:
                    pass
            if isinstance(out,dict) and isinstance(out.get("wallet"),dict):
                out["wallet"]["coins"]=_real_chips;out["wallet"]["salon_chips"]=int(a["salon_chips"])
            elif isinstance(out,dict):out["salon_chips"]=int(a["salon_chips"])
            self.store._save();return out

    def _play_side_game_inner(self,a,player_id,game,cfg,choice,wager,use_voucher,action,challenge_id,active_lines):
        if True:
            try:
                if game=="slot":out=spin_slot(a,cfg,int(wager or 100),use_voucher,active_lines,jackpots=ensure_pools(self._global()),player_name=str(a.get("name") or "Oyuncu"))
                elif game=="horse":out=race(a,cfg,int(wager or 500),int(choice or 1))
                elif game=="circus":
                    ch=self._global().setdefault("circus_challenges",{})
                    if action=="finish":
                        # Beceri oyunu: oyuncuların gerçekleşen ortalaması ayarlı
                        # RTP'den saparsa ödeme katsayısı kendini düzeltir.
                        # Düzeltme yavaş (her 50 oyunda bir, en fazla %5) ve sınırlı.
                        real=self.realized_rtp().get("circus") or {}
                        rounds=int(real.get("rounds",0) or 0)
                        if rounds>=200 and real.get("realized_percent") and rounds%50==0:
                            prev=float(cfg.get("skill_correction",1.0) or 1.0)
                            ratio=float(cfg.get("rtp_percent",90))/max(1.0,float(real["realized_percent"]))
                            cfg["skill_correction"]=round(max(.6,min(1.25,prev*max(.95,min(1.05,ratio)))),4)
                        out=circus_finish(a,cfg,str(challenge_id or ""),ch)
                    else:
                        out=circus_start(a,cfg,int(wager or 500),ch);self.store._save();out["wallet"]={"coins":a["chips"],"diamonds":a["diamonds"],"slot_vouchers":deepcopy(a["slot_vouchers"])};return out
                elif game=="drop":out=play_drop(a,cfg,int(wager or 500))
                elif game=="tower":
                    ch=self._global().setdefault("tower_challenges",{})
                    if action=="choose":out=tower_choose(a,cfg,str(challenge_id or ""),int(choice if choice is not None else -1),ch)
                    elif action=="cashout":out=tower_cashout(a,cfg,str(challenge_id or ""),ch)
                    else:
                        out=tower_start(a,cfg,int(wager or 1000),ch);self.store._save();out["wallet"]={"coins":a["chips"],"diamonds":a["diamonds"],"slot_vouchers":deepcopy(a["slot_vouchers"])};return out
                elif game=="scratch":out=play_scratch(a,cfg,int(wager or 500))
                elif game=="guess":
                    mode,_,pick=str(action or "color:red").partition(":")
                    out=play_guess(a,cfg,int(wager or 500),mode,pick)
                else:return {"ok":False,"code":"game_not_supported"}
            except ValueError as e:return {"ok":False,"code":str(e)}
            payout=int(out.get("payout_coins",0))
            event_bonus=0
            active_events=self._active_events()
            if payout>0 and active_events:
                bonus_percent=max(
                    0,
                    min(100, max(int((ev.get("config") or {}).get("side_game_bonus_percent",0) or 0) for ev in active_events)),
                )
                # Etkinlik bonusu oyunun RTP'si ile birlikte %99'u aşamaz: salon
                # hiçbir ayarda kalıcı olarak para dağıtmaz.
                game_rtp=float(cfg.get("rtp_percent",92) or 92)
                bonus_percent=min(bonus_percent,max(0,int((99.0/max(1.0,game_rtp)-1.0)*100)))
                if bonus_percent>0:
                    event_bonus=int(round(payout*bonus_percent/100.0))
                    a["chips"]=int(a.get("chips",0))+event_bonus
                    a.setdefault("stats",{})["chips_won"]=int(a.get("stats",{}).get("chips_won",0))+event_bonus
                    out["event_bonus_coins"]=event_bonus
                    out["event_bonus_percent"]=bonus_percent
                    out["event_title"]=str(active_events[0].get("title") or "Canlı Etkinlik")
            ev={"id":uuid.uuid4().hex[:14],"player_id":player_id,"game":game,"wager_coins":int(out.get("wager",0)),"payout_coins":payout,"event_bonus_coins":event_bonus,"outcome":deepcopy(out),"created_at":_now()};self._global()["rng_events"].append(ev);self._global()["rng_events"]=self._global()["rng_events"][-2000:];_slim_old_rng(self._global()["rng_events"])
            if payout+event_bonus>=100000:self.store.record_activity('big_win',player_id,f'{a["name"]} Şans Salonu’nda {payout+event_bonus:,} altın kazandı'.replace(',', '.'),{'game':game,'coins':payout+event_bonus})
            self.store._save();out.update({"ok":True,"wallet":{"coins":a["chips"],"diamonds":a["diamonds"],"tickets":a["tickets"],"slot_vouchers":deepcopy(a["slot_vouchers"] )}});return out

    def set_voice(self, player_id: str, enabled: bool | None = None, mute_player_id: str | None = None, muted: bool | None = None) -> dict[str, Any]:
        with self.store._lock:
            a = self._ensure_account(player_id)
            v = a["voice"]
            if enabled is not None:
                v["enabled"] = bool(enabled)
            if mute_player_id:
                ids = v.setdefault("muted_player_ids", [])
                if muted is not False and mute_player_id not in ids:
                    ids.append(mute_player_id)
                if muted is False and mute_player_id in ids:
                    ids.remove(mute_player_id)
            self.store._save(); return {"ok": True, "voice": deepcopy(v), "transport_enabled": bool(self._global()["config"].get("voice_chat_enabled", False))}

    def moderate_report(self, player_id: str, target_id: str, reason: str, room_id: str | None = None, source: str = "voice") -> dict[str, Any]:
        with self.store._lock:
            event = {"id": uuid.uuid4().hex[:14], "player_id": player_id, "target_id": target_id, "reason": (reason or "other")[:80], "room_id": room_id, "source": source[:24], "created_at": _now()}
            self._global()["moderation_events"].append(event); self._global()["moderation_events"] = self._global()["moderation_events"][-1000:]
            self.store._save(); return {"ok": True, "report_id": event["id"]}

    _STAFF_PERMISSIONS={"owner":{"moderate","wallet","events","rtp","economy","staff"},"admin":{"moderate","wallet","events","rtp","economy"},"moderator":{"moderate"},"event_manager":{"events","rtp"},"support":{"moderate"}}
    def _staff_role(self,pid):
        roles=self._global().setdefault("staff_roles",{})
        role=roles.get(pid)
        if role:return str(role)
        try:
            from app.core.config import settings
            if pid in settings.owner_ids:return "owner"
        except Exception:pass
        return None
    def staff_me(self,pid):
        # Yetkiler tek kaynaktan (topluluk merkezi) gelir: ayrıntılı yetkiler
        # ve eski kaba yetkiler (moderate, wallet…) birlikte döner.
        from app.services.community import Community
        me=Community(self.store).me(pid)
        return {"enabled":me["enabled"],"role":me["role"],"role_name":me["role_name"],"rank":me["rank"],"permissions":sorted(set(me["legacy"])|set(me["permissions"]))}
    def require_staff(self,pid,permission):
        me=self.staff_me(pid)
        if not me["enabled"] or permission not in me["permissions"]:raise PermissionError("staff_permission_denied")
        return me
    def staff_search_players(self,actor,q):
        self.require_staff(actor,"moderate");q=(q or "").strip().lower();rows=[]
        for pid,a in self.store._data.get("accounts",{}).items():
            public_id=str(a.get("public_id") or "").lower()
            if q and q not in pid.lower() and q not in public_id and q not in str(a.get("name","")).lower():continue
            rows.append({"id":pid,"public_id":a.get("public_id"),"name":a.get("name","Oyuncu"),"coins":int(a.get("chips",0)),"diamonds":int(a.get("diamonds",0)),"vip_level":int((a.get("vip") or {}).get("level",0)),"level":int(a.get("level",1)),"sanctions":[deepcopy(x) for x in self._global().get("sanctions",[]) if x.get("player_id")==pid and x.get("active",True)]})
            if len(rows)>=30:break
        return rows
    def active_sanctions(self,pid):
        from app.services.community import Community
        return Community(self.store).active_sanctions(pid)
    def staff_delete_account(self,actor,pid,reason=""):
        """Yönetici bir oyuncu hesabını kalıcı siler (yalnız sahip yetkisi).
        Satın alma makbuzları ve denetim kayıtları ayrı tutulur, silinmez."""
        self.require_staff(actor,"staff")
        if pid==actor:return {"ok":False,"code":"cannot_delete_self"}
        if self._staff_role(pid):return {"ok":False,"code":"cannot_delete_staff"}
        a=self.store._data.get("accounts",{}).get(pid)
        if not a:return {"ok":False,"code":"user_not_found"}
        snapshot={"name":a.get("name"),"public_id":a.get("public_id"),"chips":int(a.get("chips",0) or 0),"diamonds":int(a.get("diamonds",0) or 0),"level":int(a.get("level",1) or 1)}
        ok=self.store.purge_account(pid)
        self._audit(actor,"account_delete",player_id=pid,reason=str(reason or "")[:160],before=snapshot)
        self.store._save()
        return {"ok":bool(ok),"deleted":pid}

    def staff_sanction(self,actor,pid,typ,duration_minutes=0,reason=""):
        from app.services.community import Community, CommunityError
        try:
            return Community(self.store).sanction(actor,pid,typ,int(duration_minutes or 0),reason or "Yönetim kararı")
        except CommunityError as e:
            if e.code=="staff_permission_denied":raise PermissionError(e.code)
            return {"ok":False,"code":e.code}
    def staff_adjust_wallet(self,actor,pid,currency,amount,reason):
        self.require_staff(actor,"wallet")
        if pid not in self.store._data.get("accounts",{}):return {"ok":False,"code":"user_not_found"}
        if currency not in {"coins","diamonds"}:return {"ok":False,"code":"invalid_currency"}
        a=self._ensure_account(pid);key="chips" if currency=="coins" else "diamonds";before=int(a.get(key,0));amount=max(-9_000_000_000_000,min(9_000_000_000_000,int(amount)));after=max(0,min(before+amount,1_000_000_000_000_000));a[key]=after;row={"actor":actor,"player_id":pid,"currency":currency,"actual":after-before,"before":before,"after":after,"reason":reason[:120],"created_at":_now()};self._global()["wallet_adjustments"].append(row);self._global()["admin_audit"].append({"actor":actor,"action":"wallet_adjust","player_id":pid,"amount":after-before,"created_at":_now()});unit='altın' if currency=='coins' else 'elmas';self.store.add_notification(pid,'Hesabın güncellendi',f"Yönetim hesabına {after-before:+,} {unit} uyguladı. {reason[:60]}".replace(',','.'),'admin');self.store._save();return {"ok":True,"wallet":{"coins":a["chips"],"diamonds":a["diamonds"]},"actual":after-before}
    def staff_set_rtp(self,actor,game,percent,event_title=""):
        self.require_staff(actor,"rtp")
        # Oran sınırlı aralıkta değişir ve oyunculara gösterilen oran her zaman
        # gerçekte kullanılan orandır (katalogda active_rtp_percent).
        if game not in {"slot","horse","circus","drop","tower"}:return {"ok":False,"code":"invalid_game"}
        p=round(max(RTP_MIN,min(RTP_MAX,float(percent))),2);cfg=self._global()["config"]["side_games"][game];before=float(cfg.get("rtp_percent",90));cfg["rtp_percent"]=p;self._global()["config"]["version"]=int(self._global()["config"].get("version",1))+1;self._global()["admin_audit"].append({"actor":actor,"action":"rtp_update","game":game,"before":before,"after":p,"event_title":event_title[:80],"created_at":_now()});self.store._save();return {"ok":True,"rtp_percent":p}
    # ───────── Yönetici paneli: market, ekonomi, RTP raporu, kayıt ─────────
    def _audit(self,actor,action,**data):
        g=self._global();g.setdefault("admin_audit",[]).append({"actor":actor,"action":action,"created_at":_now(),**data});g["admin_audit"]=g["admin_audit"][-500:]
    def realized_rtp(self)->dict:
        out={}
        for ev in self._global().get("rng_events",[]):
            row=out.setdefault(ev.get("game","?"),{"rounds":0,"wagered":0,"paid":0})
            action=str((ev.get("outcome") or {}).get("action") or "")
            # Çok adımlı oyunlarda bahis yalnız başlangıçta sayılır (Sirk'in
            # bitiş kaydı da bahsi taşıyordu; iki kez sayılıp RTP yarıya düşüyordu).
            if action not in ("finish","choose","cashout"):row["rounds"]+=1;row["wagered"]+=int(ev.get("wager_coins",0) or 0)
            row["paid"]+=int(ev.get("payout_coins",0) or 0)+int(ev.get("event_bonus_coins",0) or 0)
        for row in out.values():row["realized_percent"]=round(100.0*row["paid"]/row["wagered"],2) if row["wagered"]>0 else None
        return out
    def staff_market(self,actor):
        self.require_staff(actor,"economy")
        with self.store._lock:
            cfg=self._global()["config"]
            games={k:{"title":v.get("title",k),"rtp_percent":float(v.get("rtp_percent",90))} for k,v in cfg.get("side_games",{}).items() if "rtp_percent" in v}
            return {"ok":True,"cosmetics":deepcopy(cfg.get("cosmetics",[])),"products":deepcopy(cfg.get("billing_products",[])),"offers":deepcopy(cfg.get("offers",[])),
                    "economy":self.store.economy(),"side_games":games,"realized_rtp":self.realized_rtp(),"rtp_bounds":[RTP_MIN,RTP_MAX],
                    # Kesin RTP raporu: ayar • matematik • simülasyon • gerçek oyunlar.
                    "rtp_lab":__import__("app.services.rtp_lab",fromlist=["report"]).report(cfg.get("side_games",{}),self.realized_rtp(),6000),
                    "audit":deepcopy(list(reversed(self._global().get("admin_audit",[])[-80:])))}
    COSMETIC_CATEGORIES=("frame","tiles","rack","cloth","name_color","title","badge","avatar","victory_fx","spawn_fx","music_kit","sound_pack","emoji_pack","chat_fx")
    def staff_cosmetics(self,actor):
        """Yönetim: mağazadaki tüm kozmetikler (gizliler dahil)."""
        self.require_staff(actor,"economy")
        with self.store._lock:
            return {"ok":True,"items":deepcopy(self._global()["config"].get("cosmetics",[])),"categories":list(self.COSMETIC_CATEGORIES)}
    def staff_update_cosmetic(self,actor,item_id,patch):
        self.require_staff(actor,"economy")
        patch=patch if isinstance(patch,dict) else {}
        with self.store._lock:
            items=self._global()["config"].setdefault("cosmetics",[])
            item=next((x for x in items if x.get("id")==item_id),None)
            created=False
            if not item:
                if not patch.get("create"):return {"ok":False,"code":"item_not_found"}
                # Yeni ürün: kimlik küçük harf/rakam/alt çizgi; kategori bilinen biri; ad zorunlu.
                if not re.fullmatch(r"[a-z0-9_]{3,40}",str(item_id or "")):return {"ok":False,"code":"invalid_item_id"}
                if patch.get("category") not in self.COSMETIC_CATEGORIES:return {"ok":False,"code":"invalid_category"}
                if not str(patch.get("name") or "").strip():return {"ok":False,"code":"name_required"}
                item={"id":item_id,"category":patch["category"],"name":"","currency":"coins","price":0,"rarity":"common"}
                items.append(item);created=True
            keys=("price","currency","discount_percent","store_hidden","name","rarity","featured","sort_order","color","emoji","image_url","sound_url","anim_url","description")
            before={k:item.get(k) for k in keys}
            # Madde 23: panelden yüklenen medya adresleri (yalnız https) ve açıklama.
            for k in ("image_url","sound_url","anim_url"):
                if k in patch:
                    v=str(patch.get(k) or "").strip()[:400]
                    if v and not v.startswith("https://"):return {"ok":False,"code":f"{k}_must_be_https"}
                    item[k]=v
            if "description" in patch:item["description"]=str(patch.get("description") or "").strip()[:240]
            if "price" in patch:item["price"]=max(0,min(1_000_000_000,int(patch["price"])))
            if patch.get("currency") in ("coins","diamonds"):item["currency"]=patch["currency"]
            if "discount_percent" in patch:item["discount_percent"]=max(0,min(90,int(patch["discount_percent"])))
            if "store_hidden" in patch:item["store_hidden"]=bool(patch["store_hidden"])
            if "name" in patch and str(patch["name"]).strip():item["name"]=str(patch["name"]).strip()[:40]
            if patch.get("rarity") in ("common","rare","epic","legendary"):item["rarity"]=patch["rarity"]
            if "featured" in patch:item["featured"]=bool(patch["featured"])
            if "sort_order" in patch:item["sort_order"]=max(0,min(9999,int(patch["sort_order"])))
            if "color" in patch and item.get("category")=="name_color":
                c=str(patch["color"] or "").strip()
                if c=="rainbow" or re.fullmatch(r"#[0-9A-Fa-f]{6}",c):item["color"]=c
            if "emoji" in patch and item.get("category")=="badge":item["emoji"]=str(patch["emoji"] or "")[:8]
            self._audit(actor,"cosmetic_create" if created else "cosmetic_update",item_id=item_id,before=before,after={k:item.get(k) for k in keys})
            self.store._save();return {"ok":True,"item":deepcopy(item),"created":created}
    def staff_grant_cosmetic(self,actor,player_id,item_id,reason=""):
        """Yönetim: oyuncuya kozmetik hediye eder (denetim kaydına yazılır, oyuncuya bildirim gider)."""
        self.require_staff(actor,"economy")
        with self.store._lock:
            if player_id not in self.store._data.get("accounts",{}):return {"ok":False,"code":"player_not_found"}
            item=next((x for x in self._global()["config"].get("cosmetics",[]) if x.get("id")==item_id),None)
            if not item:return {"ok":False,"code":"item_not_found"}
            a=self._ensure_account(player_id)
            if item_id in a["inventory"]:return {"ok":False,"code":"already_owned"}
            a["inventory"].append(item_id)
            self._audit(actor,"cosmetic_grant",player_id=player_id,item_id=item_id,reason=str(reason or "")[:120])
            self.store._save()
        try:self.store.add_notification(player_id,"Hediye geldi 🎁",f"{item.get('name','Kozmetik')} envanterine eklendi.","gift",{"item_id":item_id})
        except Exception:pass
        return {"ok":True,"item_id":item_id}
    def staff_update_product(self,actor,sku,patch):
        self.require_staff(actor,"economy")
        with self.store._lock:
            item=next((x for x in self._global()["config"].get("billing_products",[]) if x.get("sku")==sku),None)
            if not item:return {"ok":False,"code":"product_not_found"}
            before={k:item.get(k) for k in ("coins","diamonds","title","value_label","price_hint","enabled")}
            if "coins" in patch:item["coins"]=max(0,min(10_000_000_000,int(patch["coins"])))
            if "diamonds" in patch:item["diamonds"]=max(0,min(1_000_000,int(patch["diamonds"])))
            for k,n in (("title",40),("value_label",24),("price_hint",16)):
                if k in patch:item[k]=str(patch[k] or "").strip()[:n]
            if "enabled" in patch:item["enabled"]=bool(patch["enabled"])
            self._audit(actor,"product_update",sku=sku,before=before,after={k:item.get(k) for k in before})
            self.store._save();return {"ok":True,"product":deepcopy(item)}
    def staff_update_economy(self,actor,patch):
        self.require_staff(actor,"economy")
        with self.store._lock:
            before=self.store.economy();after=self.store.update_economy(patch if isinstance(patch,dict) else {})
            self._audit(actor,"economy_update",before=before,after=after)
            self.store._save();return {"ok":True,"economy":after}

    def staff_set_elite(self,actor,patch):
        self.require_staff(actor,"economy")
        patch=patch if isinstance(patch,dict) else {}
        with self.store._lock:
            elite=self._global()["config"].setdefault("elite",deepcopy(DEFAULT_PHASE4_CONFIG["elite"]))
            before=deepcopy(elite)
            if "points_per_try" in patch:
                elite["points_per_try"]=max(0.0,min(1000.0,float(patch["points_per_try"])))
            if "max_level" in patch:
                # 30'dan 80'e kadar açılabilir; seviyeyi düşürmek kazanılmış seviyeyi silmez,
                # yalnız üstü kapanır (yeniden açılınca geri gelir).
                elite["max_level"]=max(30,min(ELITE_MAX_LEVEL,int(patch["max_level"])))
            if "thresholds" in patch:
                th=[int(x) for x in patch["thresholds"]][:ELITE_MAX_LEVEL]
                if len(th)<30 or th[0]!=0 or any(b<=a for a,b in zip(th,th[1:])):raise ValueError("elite_thresholds_invalid")
                elite["thresholds"]=th
            if "enabled" in patch:elite["enabled"]=bool(patch["enabled"])
            self._audit(actor,"elite_update",before=before,after=deepcopy(elite))
            for acc in self.store._data.get("accounts",{}).values():
                if isinstance(acc.get("vip"),dict):self._recompute_vip(acc)
            self.store._save();return {"ok":True,"elite":deepcopy(elite)}

    def staff_reward_config(self,actor,patch):
        self.require_staff(actor,"rtp")
        cfg=self.store.update_reward_config(patch if isinstance(patch,dict) else {})
        self._global()["admin_audit"].append({"actor":actor,"action":"reward_config_update","created_at":_now()})
        self.store._save();return {"ok":True,"reward_config":cfg}

    def admin_live_events(self) -> list[dict[str, Any]]:
        with self.store._lock:
            return deepcopy(sorted(self._global()["live_events"], key=lambda x: (x.get("starts_at", 0), x.get("id", "")), reverse=True))

    def admin_upsert_live_event(self, payload: dict[str, Any], actor: str = "admin") -> dict[str, Any]:
        title = str(payload.get("title") or "").strip()[:80]
        if not title:
            return {"ok": False, "code": "title_required"}
        now = _now()
        starts_at = int(payload.get("starts_at") or now)
        ends_at = int(payload.get("ends_at") or (starts_at + 86400))
        if ends_at <= starts_at:
            return {"ok": False, "code": "invalid_event_window"}
        event_id = str(payload.get("id") or f"evt-{uuid.uuid4().hex[:10]}")[:48]
        raw_config = deepcopy(payload.get("config") if isinstance(payload.get("config"), dict) else {})
        raw_config.setdefault("reward_coins", 25_000)
        raw_config.setdefault("reward_diamonds", 0)
        raw_config.setdefault("side_game_bonus_percent", 10)
        raw_config.setdefault("xp_multiplier", 1.25)
        event = {
            "id": event_id,
            "title": title,
            "subtitle": str(payload.get("subtitle") or "").strip()[:140],
            "starts_at": starts_at,
            "ends_at": ends_at,
            "enabled": bool(payload.get("enabled", True)),
            "kind": str(payload.get("kind") or "seasonal")[:32],
            "config": raw_config,
            "updated_at": now,
            "image_url": str(payload.get("image_url") or "")[:400] if str(payload.get("image_url") or "").startswith("https://") else "",
            "featured": bool(payload.get("featured", False)),
            "mode": str(payload.get("mode") or "all")[:24],
            "requirements": {"min_level": max(0, int((payload.get("requirements") or {}).get("min_level", 0) or 0)), "min_vip": max(0, int((payload.get("requirements") or {}).get("min_vip", 0) or 0))},
            "max_claims": max(0, int(payload.get("max_claims") or 0)),
            "tasks": [{"title": str((t or {}).get("title") or "")[:80], "target": max(1, int((t or {}).get("target", 1) or 1))} for t in (payload.get("tasks") or [])[:8] if isinstance(t, dict) and (t or {}).get("title")],
        }
        with self.store._lock:
            g = self._global()
            rows = g["live_events"]
            idx = next((i for i, row in enumerate(rows) if row.get("id") == event_id), None)
            if idx is None:
                event["created_at"] = now
                rows.append(event)
            else:
                event["created_at"] = rows[idx].get("created_at", now)
                rows[idx] = event
            g["admin_audit"].append({"id": uuid.uuid4().hex[:12], "actor": actor[:64], "action": "live_event_upsert", "event_id": event_id, "created_at": now})
            g["admin_audit"] = g["admin_audit"][-300:]
            self.store._save()
            # Surface the publication in the compact lobby activity ticker too.
            # record_activity takes the same RLock, so call after the mutation is
            # saved and outside no additional state transformation.
            self.store.record_activity(
                "event",
                None,
                f"ETKİNLİK • {title}" + (f" • {event['subtitle']}" if event.get("subtitle") else ""),
                {"event_id": event_id, "starts_at": starts_at, "ends_at": ends_at},
            )
            return {"ok": True, "event": deepcopy(event)}

    def admin_delete_live_event(self, event_id: str, actor: str = "admin") -> dict[str, Any]:
        with self.store._lock:
            g = self._global()
            before = len(g["live_events"])
            # Silinen etkinlik anında kapanır ama kaydı ve verilen ödüllerin
            # geçmişi korunur (arşive taşınır).
            gone = [x for x in g["live_events"] if x.get("id") == event_id]
            g["live_events"] = [x for x in g["live_events"] if x.get("id") != event_id]
            if len(g["live_events"]) == before:
                return {"ok": False, "code": "event_not_found"}
            for ev in gone:
                ev["deleted_at"] = _now(); ev["deleted_by"] = actor[:64]; ev["enabled"] = False
                ev["stats"] = deepcopy(g.get("event_stats", {}).get(event_id, {}))
                g.setdefault("event_archive", []).append(ev)
            g["event_archive"] = g.get("event_archive", [])[-300:]
            g["admin_audit"].append({"id": uuid.uuid4().hex[:12], "actor": actor[:64], "action": "live_event_delete", "event_id": event_id, "created_at": _now()})
            g["admin_audit"] = g["admin_audit"][-300:]
            self.store._save()
            return {"ok": True}

    def admin_snapshot(self) -> dict[str, Any]:
        with self.store._lock:
            g = self._global()
            accounts = list(self.store._data.get("accounts", {}).values())
            return {
                "config": deepcopy(g["config"]),
                "metrics": {
                    "accounts": len(accounts),
                    "verified_receipts": sum(1 for x in g["receipts"].values() if x.get("status") == "verified"),
                    "refunded_receipts": sum(1 for x in g["receipts"].values() if x.get("status") in {"refunded", "chargeback"}),
                    "rng_events": len(g["rng_events"]),
                    "moderation_events": len(g["moderation_events"]),
                    "vip_users": sum(1 for a in accounts if int(a.get("vip", {}).get("level", 0)) > 0), "active_bans":sum(1 for x in g.get("sanctions",[]) if x.get("active",True) and x.get("type")=="ban"), "active_mutes":sum(1 for x in g.get("sanctions",[]) if x.get("active",True) and x.get("type")=="mute"),
                },
                "recent_refunds": deepcopy(g["refund_events"][-50:]),
                "recent_rng": deepcopy(g["rng_events"][-50:]),
                "recent_moderation": deepcopy(g["moderation_events"][-50:]),
                "live_events": deepcopy(g["live_events"]), "reward_config": self.store.reward_config(),
                "audit": deepcopy(g["admin_audit"][-80:]), "wallet_adjustments":deepcopy(g.get("wallet_adjustments",[])[-50:]), "sanctions":deepcopy(g.get("sanctions",[])[-100:]),
            }
