"""Mama (evcil dost) ve yem (çiftlik hayvanı) ekonomisi.

Kaynaklar:
  • Her gün ücretsiz: 3 mama + 3 yem (oyuncu kendisi alır).
  • Biten her maç: +1 mama, kazanana +1 yem daha (günde en fazla 10 adet).
  • Slot: her çevirmede küçük şans; büyük kazançta (10x ve üstü) 2 adet garanti
    (günde en fazla 15 adet).
  • Mağaza: altınla paket.

Tüketim (besleme mama ister, hayvan üretimi yem ister) yeni Eğlence Köyü
ekranıyla birlikte FOOD_REQUIRED açılınca devreye girer; o zamana kadar mevcut
uygulama sürümleri eskisi gibi çalışır, envanter yalnız birikir.

Buradaki fonksiyonlar hesap sözlüğü üzerinde çalışır; çağıran hesap deposunun
kilidini tutuyor olmalıdır.
"""
from __future__ import annotations

import random
from typing import Any

from .account_store import _day_key

FOOD_REQUIRED = True

FOOD_ITEMS = {"pet_food": "Mama", "feed": "Yem"}
DAILY_FREE = {"pet_food": 3, "feed": 3}
FOOD_SHOP = [
    {"id": "pet_food_5", "item": "pet_food", "qty": 5, "price": 2_500, "title": "5 Mama"},
    {"id": "pet_food_20", "item": "pet_food", "qty": 20, "price": 8_000, "title": "20 Mama"},
    {"id": "feed_5", "item": "feed", "qty": 5, "price": 1_500, "title": "5 Yem"},
    {"id": "feed_20", "item": "feed", "qty": 20, "price": 5_000, "title": "20 Yem"},
]
MATCH_DAILY_CAP = 10
SLOT_DAILY_CAP = 15
SLOT_DROP_CHANCE = 0.08
SLOT_BIG_WIN_DROP = 2
FOOD_MAX = 999


def _inv(a: dict) -> dict[str, Any]:
    f = a.setdefault("food", {})
    for k in FOOD_ITEMS:
        f[k] = max(0, int(f.get(k, 0) or 0))
    return f


def _earned(a: dict, bucket: str, now: int) -> dict:
    f = _inv(a)
    e = f.setdefault("earned", {})
    day = _day_key(now)
    if e.get("day") != day:
        e.clear()
        e["day"] = day
    e.setdefault(bucket, 0)
    return e


def add(a: dict, item: str, qty: int) -> int:
    f = _inv(a)
    give = max(0, min(int(qty), FOOD_MAX - f[item]))
    f[item] += give
    return give


def take(a: dict, item: str, qty: int = 1, now: int | None = None) -> bool:
    """Envanterden düşer. Yetmezse ve bugünkü ücretsiz pay alınmadıysa önce onu verir
    (eski uygulama sürümlerinde ücretsiz alma düğmesi yok; oyuncu takılmasın)."""
    f = _inv(a)
    if f[item] < qty and now is not None and f.get("free_day") != _day_key(now):
        claim_free(a, now)
        f = _inv(a)
    if f[item] < qty:
        return False
    f[item] -= qty
    return True


def _capped_add(a: dict, bucket: str, cap: int, item: str, qty: int, now: int) -> int:
    e = _earned(a, bucket, now)
    room = max(0, cap - int(e[bucket]))
    give = add(a, item, min(int(qty), room))
    e[bucket] = int(e[bucket]) + give
    return give


def on_match(a: dict, won: bool, now: int) -> dict[str, int]:
    """Maç sonu: herkese 1 mama, kazanana ayrıca 1 yem."""
    out = {"pet_food": _capped_add(a, "match", MATCH_DAILY_CAP, "pet_food", 1, now)}
    if won:
        out["feed"] = _capped_add(a, "match", MATCH_DAILY_CAP, "feed", 1, now)
    return {k: v for k, v in out.items() if v}


def on_slot(a: dict, multiplier: float, now: int, rng: random.Random | None = None) -> dict[str, int]:
    """Slot çevirmesi: büyük kazançta 2 garanti, yoksa küçük şans."""
    r = rng or random
    if float(multiplier or 0) >= 10:
        qty = SLOT_BIG_WIN_DROP
    elif r.random() < SLOT_DROP_CHANCE:
        qty = 1
    else:
        return {}
    item = "pet_food" if r.random() < 0.5 else "feed"
    got = _capped_add(a, "slot", SLOT_DAILY_CAP, item, qty, now)
    return {item: got} if got else {}


def view(a: dict, now: int) -> dict[str, Any]:
    f = _inv(a)
    e = _earned(a, "match", now)
    _earned(a, "slot", now)
    return {
        "inventory": {k: f[k] for k in FOOD_ITEMS},
        "names": dict(FOOD_ITEMS),
        "free": dict(DAILY_FREE),
        "free_claimed": f.get("free_day") == _day_key(now),
        "shop": [dict(x) for x in FOOD_SHOP],
        "earned_today": {"match": int(e.get("match", 0)), "slot": int(e.get("slot", 0))},
        "caps": {"match": MATCH_DAILY_CAP, "slot": SLOT_DAILY_CAP},
        "required": FOOD_REQUIRED,
    }


def claim_free(a: dict, now: int) -> dict[str, Any]:
    f = _inv(a)
    if f.get("free_day") == _day_key(now):
        return {"ok": False, "code": "already_claimed"}
    f["free_day"] = _day_key(now)
    got = {k: add(a, k, v) for k, v in DAILY_FREE.items()}
    return {"ok": True, "got": got}


def buy(a: dict, pack_id: str) -> dict[str, Any]:
    pack = next((x for x in FOOD_SHOP if x["id"] == pack_id), None)
    if not pack:
        return {"ok": False, "code": "food_pack_invalid"}
    f = _inv(a)
    if f[pack["item"]] + pack["qty"] > FOOD_MAX:
        return {"ok": False, "code": "food_full"}
    price = int(pack["price"])
    from app.services.account_store import spendable_chips
    if spendable_chips(a) < price:
        return {"ok": False, "code": "insufficient_coins", "required": price}
    a["chips"] = int(a["chips"]) - price
    stats = a.setdefault("stats", {})
    stats["chips_spent"] = int(stats.get("chips_spent", 0)) + price
    add(a, pack["item"], pack["qty"])
    return {"ok": True, "pack": dict(pack)}
