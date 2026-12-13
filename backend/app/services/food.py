"""Mama (evcil dost) ve yem (çiftlik hayvanı) ekonomisi.

Kaynaklar:
  • Her gün ücretsiz: 3 mama + 3 yem (oyuncu kendisi alır).
  • Biten maç: kazanana 1 adet (sırayla mama/yem), kaybedene %30 şansla 1 mama
    (günde en fazla 4 adet). Lobiye dönünce "kazandın" ekranı için
    `match_unseen` içinde biriktirilir.
  • Slot: her çevirmede %3 şans; 20x ve üstü kazançta 1 adet garanti
    (günde en fazla 4 adet). Doğrudan envantere değil slot sandığına
    (`chest`) düşer; oyuncu sandığa dokununca envantere geçer.
  • Hasat: ekinlerden gelen yem günde en fazla 6.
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
MATCH_DAILY_CAP = 4
MATCH_LOSER_CHANCE = 0.30
SLOT_DAILY_CAP = 4
SLOT_DROP_CHANCE = 0.03
SLOT_BIG_WIN_MULT = 20
SLOT_BIG_WIN_DROP = 1
HARVEST_FEED_CAP = 6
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


def _bag(a: dict, key: str) -> dict[str, int]:
    f = _inv(a)
    b = f.get(key)
    if not isinstance(b, dict):
        b = f[key] = {}
    for k in FOOD_ITEMS:
        b[k] = max(0, int(b.get(k, 0) or 0))
    return b


def _bag_add(a: dict, key: str, bucket: str, cap: int, item: str, qty: int, now: int) -> int:
    e = _earned(a, bucket, now)
    give = max(0, min(int(qty), cap - int(e[bucket])))
    if give:
        _bag(a, key)[item] += give
        e[bucket] = int(e[bucket]) + give
    return give


def on_match(a: dict, won: bool, now: int, rng: random.Random | None = None) -> dict[str, int]:
    """Maç sonu: kazanana 1 adet (sırayla mama/yem), kaybedene küçük şansla 1 mama.
    Envantere hemen eklenir; lobide gösterilmek üzere match_unseen'e de yazılır."""
    r = rng or random
    f = _inv(a)
    if won:
        item = "feed" if int(f.get("match_flip", 0) or 0) % 2 else "pet_food"
        f["match_flip"] = int(f.get("match_flip", 0) or 0) + 1
    elif r.random() < MATCH_LOSER_CHANCE:
        item = "pet_food"
    else:
        return {}
    got = _capped_add(a, "match", MATCH_DAILY_CAP, item, 1, now)
    if not got:
        return {}
    _bag(a, "match_unseen")[item] += got
    return {item: got}


def on_slot(a: dict, multiplier: float, now: int, rng: random.Random | None = None) -> dict[str, int]:
    """Slot çevirmesi: 20x+ kazançta 1 garanti, yoksa %3 şans. Sandığa düşer."""
    r = rng or random
    if float(multiplier or 0) >= SLOT_BIG_WIN_MULT:
        qty = SLOT_BIG_WIN_DROP
    elif r.random() < SLOT_DROP_CHANCE:
        qty = 1
    else:
        return {}
    item = "pet_food" if r.random() < 0.5 else "feed"
    got = _bag_add(a, "chest", "slot", SLOT_DAILY_CAP, item, qty, now)
    return {item: got} if got else {}


def on_harvest(a: dict, feed: int, now: int) -> int:
    return _capped_add(a, "harvest", HARVEST_FEED_CAP, "feed", int(feed), now) if feed > 0 else 0


def chest(a: dict) -> dict[str, int]:
    return dict(_bag(a, "chest"))


def claim_chest(a: dict) -> dict[str, Any]:
    b = _bag(a, "chest")
    if not any(b.values()):
        return {"ok": False, "code": "chest_empty"}
    got = {k: add(a, k, v) for k, v in b.items() if v}
    for k in b:
        b[k] = 0
    return {"ok": True, "got": got}


def take_match_unseen(a: dict) -> dict[str, int]:
    b = _bag(a, "match_unseen")
    out = {k: v for k, v in b.items() if v}
    for k in b:
        b[k] = 0
    return out


def view(a: dict, now: int) -> dict[str, Any]:
    f = _inv(a)
    e = _earned(a, "match", now)
    _earned(a, "slot", now)
    _earned(a, "harvest", now)
    return {
        "inventory": {k: f[k] for k in FOOD_ITEMS},
        "names": dict(FOOD_ITEMS),
        "free": dict(DAILY_FREE),
        "free_claimed": f.get("free_day") == _day_key(now),
        "shop": [dict(x) for x in FOOD_SHOP],
        "earned_today": {"match": int(e.get("match", 0)), "slot": int(e.get("slot", 0)), "harvest": int(e.get("harvest", 0))},
        "caps": {"match": MATCH_DAILY_CAP, "slot": SLOT_DAILY_CAP, "harvest": HARVEST_FEED_CAP},
        "chest": chest(a),
        "match_unseen": dict(_bag(a, "match_unseen")),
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
