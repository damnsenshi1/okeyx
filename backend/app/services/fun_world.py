"""OKEYX Eğlence Köyü + Ayrıcalıklar.

• Evcil hayvan (kedi/köpek): besle, sev, oynat. Seviyesi ve keyfi yükseldikçe
  günlük ALTIN (oyun parası) verir. Bakılmazsa üzülür, ölmez.
• Çiftlik: tarla ek-biç, tavuk/inek ahırı. Ürünler SALON JETONU (slot) verir.
  Arkadaşın tarlasını sulayarak ona yardım edebilirsin.
• Günlük Sandık: günün görevlerini bitirene bir kez.
• ELITE üyelik (aylık): VIP'ten ayrı, süreli üyelik. Haklar sunucuda uygulanır.

Hepsi sunucu otoriter; istemci yalnız eylem adı gönderir. Zaman damgası her
işlemde sunucu saatinden alınır, kazanılan jetonların günlük üst sınırı vardır
(ekonomi bozulmasın). Para/jeton hareketleri hesap deposunun kilidi altında.
"""
from __future__ import annotations

from app.services.account_store import spendable_chips
import time
from copy import deepcopy
from typing import Any

from . import food as FOOD
from .account_store import _day_key, _week_key
from .cup import maybe_drop

# ───────── Ayarlar ─────────
PET_KINDS = {"cat": "Kedi", "dog": "Köpek"}
PET_ACTIONS = {
    # eylem: (açlık değişimi, keyif değişimi, xp, bekleme sn)
    "feed": (35, 4, 10, 0),
    "pet": (0, 18, 5, 5 * 60),
    "play": (-10, 30, 15, 30 * 60),
    "bath": (-5, 12, 12, 2 * 3600),
}
PET_DECAY_PER_HOUR = {"hunger": 4.0, "joy": 3.0}
PET_DAILY_CAP = 40_000  # altın / gün (tüm hayvanlar) — seviye ödülü de bu tavanın içinde
# Kedi ve köpek seviye atlayınca bir kez verilen altın. Günlük tavan aşılmaz.
PET_LEVEL_REWARDS = {2: 2_000, 3: 3_000, 5: 6_000, 8: 10_000, 12: 15_000, 20: 25_000}
DOG_LEVEL_REWARDS = PET_LEVEL_REWARDS

# Hasatta ambara giren yem (hayvanlar bununla beslenir): buğday ve mısır yem verir.
CROP_FEED = {"wheat": 1, "tomato": 0, "corn": 3, "strawberry": 0, "sunflower": 4}
CROPS = {
    # id: (ad, büyüme sn, salon jetonu, çiftlik xp)
    "wheat": ("Buğday", 5 * 60, 300, 2),
    "tomato": ("Domates", 30 * 60, 1_200, 5),
    "corn": ("Mısır", 2 * 3600, 3_500, 10),
    "strawberry": ("Çilek", 8 * 3600, 9_000, 20),
    "sunflower": ("Ayçiçeği", 24 * 3600, 20_000, 40),
}
PLOT_START = 4
PLOT_MAX = 9
PLOT_PRICES = [25_000, 50_000, 100_000, 200_000, 400_000]  # altın
ANIMALS = {
    # id: (ad, fiyat altın, üretim sn, salon jetonu, en fazla adet, en fazla birikim)
    "chicken": ("Tavuk", 50_000, 3600, 400, 3, 3),
    "cow": ("İnek", 150_000, 4 * 3600, 1_800, 2, 2),
}
FARM_DAILY_CAP = 60_000  # salon jetonu / gün
HELP_REWARD = 150  # salon jetonu, arkadaşa yardım edene
HELP_PER_DAY = 10
HELP_ANIMAL_BOOST_S = 600

DAILY_CHEST = {"coins": 6_000, "salon_chips": 2_500}

ELITE_DAYS_DEFAULT = 30
ELITE_DAILY = {"coins": 15_000, "salon_chips": 3_000, "tickets": 1}
ELITE_XP_BONUS = 1.25
ELITE_FARM_SPEED = 0.8  # büyüme süresi çarpanı
ELITE_PET_BONUS = 1.5


def _now() -> int:
    return int(time.time())


class FunWorld:
    def __init__(self, store):
        self.store = store

    # ───────── ortak ─────────
    def _acc(self, pid: str) -> dict[str, Any]:
        a = self.store._data["accounts"].get(pid)
        if not a:
            raise KeyError("account_not_found")
        a.setdefault("salon_chips", 20_000)
        a.setdefault("tickets", 3)
        a.setdefault("stats", {}).setdefault("chips_won", 0)
        return a

    def _earn_day(self, a: dict, bucket: str, now: int) -> dict:
        d = a.setdefault("fun_earn", {})
        day = _day_key(now)
        if d.get("day") != day:
            d.clear()
            d["day"] = day
        d.setdefault(bucket, 0)
        return d

    def _cap(self, a: dict, bucket: str, cap: int, amount: int, now: int) -> int:
        d = self._earn_day(a, bucket, now)
        give = max(0, min(int(amount), int(cap) - int(d[bucket])))
        d[bucket] = int(d[bucket]) + give
        return give

    # ───────── Elite üyelik ─────────
    @staticmethod
    def elite_active(a: dict, now: int | None = None) -> bool:
        return int((a.get("elite_member") or {}).get("until", 0) or 0) > int(now or _now())

    def grant_elite(self, a: dict, days: int, now: int | None = None) -> int:
        now = int(now or _now())
        em = a.setdefault("elite_member", {"until": 0, "since": now, "months": 0})
        base = max(now, int(em.get("until", 0) or 0))
        em["until"] = base + max(1, int(days)) * 86_400
        em["months"] = int(em.get("months", 0) or 0) + max(1, int(days) // 30)
        em.setdefault("since", now)
        return em["until"]

    def elite_view(self, a: dict, now: int | None = None) -> dict:
        now = int(now or _now())
        em = a.get("elite_member") or {}
        active = self.elite_active(a, now)
        return {
            "active": active,
            "until": int(em.get("until", 0) or 0),
            "days_left": max(0, (int(em.get("until", 0) or 0) - now + 86_399) // 86_400) if active else 0,
            "months": int(em.get("months", 0) or 0),
            "daily_claimed": em.get("claimed_day") == _day_key(now),
            "daily_reward": deepcopy(ELITE_DAILY),
            "perks": [
                {"id": "daily", "title": "Elite Günlük Sandık", "detail": "15.000 altın + 3.000 salon jetonu + 1 bilet"},
                {"id": "xp", "title": "%25 fazla XP", "detail": "Her maçta"},
                {"id": "ads", "title": "Reklamsız", "detail": "Maç arası reklam yok"},
                {"id": "farm", "title": "Hızlı çiftlik", "detail": "Ürünler %20 erken olgunlaşır"},
                {"id": "pet", "title": "Mutlu dostlar", "detail": "Evcil hayvan ödülü 1,5 kat"},
                {"id": "badge", "title": "ELITE rozeti", "detail": "Masada ve profilde"},
            ],
            "sku": "okeyx.elite.monthly",
        }

    def claim_elite_daily(self, pid: str, now: int | None = None) -> dict:
        now = int(now or _now())
        with self.store._lock:
            a = self._acc(pid)
            if not self.elite_active(a, now):
                return {"ok": False, "code": "elite_required"}
            em = a["elite_member"]
            if em.get("claimed_day") == _day_key(now):
                return {"ok": False, "code": "already_claimed"}
            em["claimed_day"] = _day_key(now)
            a["chips"] = int(a.get("chips", 0)) + ELITE_DAILY["coins"]
            a["stats"]["chips_won"] = int(a["stats"].get("chips_won", 0)) + ELITE_DAILY["coins"]
            a["salon_chips"] = int(a["salon_chips"]) + ELITE_DAILY["salon_chips"]
            a["tickets"] = int(a["tickets"]) + ELITE_DAILY["tickets"]
            self.store._save()
            return {"ok": True, "reward": deepcopy(ELITE_DAILY), "wallet": self._wallet(a)}

    @staticmethod
    def _wallet(a: dict) -> dict:
        return {"coins": int(a.get("chips", 0)), "salon_chips": int(a.get("salon_chips", 0)), "tickets": int(a.get("tickets", 0)), "diamonds": int(a.get("diamonds", 0))}

    # ───────── Evcil hayvan ─────────
    @staticmethod
    def _pet_level(xp: int) -> int:
        lvl, need, left = 1, 120, int(xp)
        while left >= need and lvl < 50:
            left -= need
            lvl += 1
            need = 120 + (lvl - 1) * 40
        return lvl

    def _tick_pet(self, p: dict, now: int) -> None:
        last = int(p.get("tick_at", now) or now)
        hours = max(0, now - last) / 3600.0
        if hours > 0:
            p["hunger"] = max(0.0, float(p.get("hunger", 80)) - PET_DECAY_PER_HOUR["hunger"] * hours)
            p["joy"] = max(0.0, float(p.get("joy", 80)) - PET_DECAY_PER_HOUR["joy"] * hours)
        p["tick_at"] = now

    @staticmethod
    def _mood(p: dict) -> str:
        h, j = float(p.get("hunger", 0)), float(p.get("joy", 0))
        if h < 20:
            return "hungry"
        if j < 20:
            return "sad"
        if h >= 70 and j >= 70:
            return "happy"
        return "ok"

    def _pet_reward(self, a: dict, p: dict) -> int:
        lvl = self._pet_level(int(p.get("xp", 0)))
        mood = (float(p.get("hunger", 0)) + float(p.get("joy", 0))) / 200.0
        base = (3_200 + lvl * 900) * max(0.35, min(1.0, mood))
        if self.elite_active(a):
            base *= ELITE_PET_BONUS
        return int(base)

    def _pet_view(self, a: dict, p: dict, now: int) -> dict:
        lvl = self._pet_level(int(p.get("xp", 0)))
        cds = p.get("cooldowns") or {}
        return {
            "kind": p["kind"], "kind_name": PET_KINDS[p["kind"]], "name": p.get("name") or PET_KINDS[p["kind"]],
            "hunger": round(float(p.get("hunger", 0)), 1), "joy": round(float(p.get("joy", 0)), 1),
            "xp": int(p.get("xp", 0)), "level": lvl, "mood": self._mood(p),
            "cooldowns": {k: max(0, int(cds.get(k, 0)) - now) for k in PET_ACTIONS},
            "daily_claimed": p.get("claimed_day") == _day_key(now),
            "daily_reward": self._pet_reward(a, p),
            "adopted_at": int(p.get("adopted_at", now)),
        }

    def pets(self, pid: str, now: int | None = None) -> dict:
        now = int(now or _now())
        with self.store._lock:
            a = self._acc(pid)
            rows = a.setdefault("pets", {})
            for p in rows.values():
                self._tick_pet(p, now)
            return {"ok": True, "pets": [self._pet_view(a, p, now) for p in rows.values()], "kinds": deepcopy(PET_KINDS), "daily_cap": PET_DAILY_CAP, "earned_today": int(self._earn_day(a, "pet", now)["pet"]), "food": FOOD.view(a, now)}

    def adopt(self, pid: str, kind: str, name: str = "", now: int | None = None) -> dict:
        now = int(now or _now())
        if kind not in PET_KINDS:
            return {"ok": False, "code": "pet_kind_invalid"}
        name = " ".join((name or "").split())[:16]
        with self.store._lock:
            a = self._acc(pid)
            rows = a.setdefault("pets", {})
            if kind in rows:
                return {"ok": False, "code": "pet_already_adopted"}
            rows[kind] = {"kind": kind, "name": name or PET_KINDS[kind], "hunger": 80.0, "joy": 80.0, "xp": 0, "tick_at": now, "adopted_at": now, "cooldowns": {}}
            self.store._save()
            return {"ok": True, "pet": self._pet_view(a, rows[kind], now)}

    def pet_action(self, pid: str, kind: str, action: str, now: int | None = None) -> dict:
        now = int(now or _now())
        if action not in PET_ACTIONS:
            return {"ok": False, "code": "pet_action_invalid"}
        with self.store._lock:
            a = self._acc(pid)
            p = a.setdefault("pets", {}).get(kind)
            if not p:
                return {"ok": False, "code": "pet_not_found"}
            self._tick_pet(p, now)
            cds = p.setdefault("cooldowns", {})
            if int(cds.get(action, 0)) > now:
                return {"ok": False, "code": "pet_cooldown", "wait": int(cds[action]) - now}
            if action == "feed" and FOOD.FOOD_REQUIRED and not FOOD.take(a, "pet_food", 1, now):
                return {"ok": False, "code": "no_pet_food", "food": FOOD.view(a, now)}
            dh, dj, xp, cd = PET_ACTIONS[action]
            before = self._pet_level(int(p.get("xp", 0)))
            p["hunger"] = max(0.0, min(100.0, float(p["hunger"]) + dh))
            p["joy"] = max(0.0, min(100.0, float(p["joy"]) + dj))
            p["xp"] = int(p.get("xp", 0)) + xp
            cds[action] = now + cd
            after = self._pet_level(int(p["xp"]))
            level_bonus = 0
            if after > before:
                claimed = set(int(x) for x in (p.get("level_rewards") or []))
                for lvl in range(before + 1, after + 1):
                    gift = int(PET_LEVEL_REWARDS.get(lvl, 0))
                    if gift and lvl not in claimed:
                        level_bonus += self._cap(a, "pet", PET_DAILY_CAP, gift, now)
                        claimed.add(lvl)
                p["level_rewards"] = sorted(claimed)
                if level_bonus:
                    a["chips"] = int(a.get("chips", 0)) + level_bonus
                    a["stats"]["chips_won"] = int(a["stats"].get("chips_won", 0)) + level_bonus
            self.store._save()
            return {"ok": True, "pet": self._pet_view(a, p, now), "leveled_up": after > before, "level_bonus": level_bonus, "food": FOOD.view(a, now)}

    def pet_collect(self, pid: str, kind: str, now: int | None = None) -> dict:
        now = int(now or _now())
        with self.store._lock:
            a = self._acc(pid)
            p = a.setdefault("pets", {}).get(kind)
            if not p:
                return {"ok": False, "code": "pet_not_found"}
            self._tick_pet(p, now)
            if p.get("claimed_day") == _day_key(now):
                return {"ok": False, "code": "already_claimed"}
            amount = self._cap(a, "pet", PET_DAILY_CAP, self._pet_reward(a, p), now)
            p["claimed_day"] = _day_key(now)
            ticket = int(maybe_drop(a, "pet", now))
            a["chips"] = int(a.get("chips", 0)) + amount
            a["stats"]["chips_won"] = int(a["stats"].get("chips_won", 0)) + amount
            self.store._save()
            return {"ok": True, "coins": amount, "cup_tickets": ticket, "pet": self._pet_view(a, p, now), "wallet": self._wallet(a)}

    # ───────── Çiftlik ─────────
    def _farm(self, a: dict, now: int) -> dict:
        f = a.setdefault("farm", {})
        f.setdefault("plots", [None] * PLOT_START)
        f.setdefault("animals", [])
        f.setdefault("xp", 0)
        f.setdefault("help", {})
        return f

    def _grow_seconds(self, a: dict, crop: str) -> int:
        s = CROPS[crop][1]
        return int(s * (ELITE_FARM_SPEED if self.elite_active(a) else 1.0))

    def _plot_view(self, plot: dict | None, now: int) -> dict:
        if not plot:
            return {"empty": True}
        name, _, reward, _ = CROPS[plot["crop"]]
        total = max(1, int(plot["ready_at"]) - int(plot["planted_at"]))
        left = max(0, int(plot["ready_at"]) - now)
        return {"empty": False, "crop": plot["crop"], "name": name, "ready": left == 0, "seconds_left": left, "progress": round(1 - left / total, 3), "watered": bool(plot.get("watered")), "reward": reward, "feed": CROP_FEED.get(plot["crop"], 0), "helped_by": plot.get("helped_by")}

    # Hayvan: 1 yem = en fazla max_store ürün (tavuk 3 yumurta, inek 2 süt), her biri
    # "every" saniyede olgunlaşır. Ürünler toplanınca kota biter, hayvan yeniden acıkır.
    @staticmethod
    def _animal_state(an: dict, now: int) -> tuple[int, int, int]:
        """(kota, üretilen, alınan). Eski kayıtlar ilk seferde tok sayılır (kimse kaybetmesin)."""
        _, _, every, _, _, max_store = ANIMALS[an["kind"]]
        if "quota" not in an:
            an["quota"] = max_store
            an["fed_at"] = int(an.get("since", now))
            an["taken"] = 0
        quota = int(an.get("quota", 0) or 0)
        if quota <= 0:
            return 0, 0, 0
        produced = min(quota, max(0, now - int(an["fed_at"])) // every)
        return quota, int(produced), int(an.get("taken", 0) or 0)

    def _animal_view(self, an: dict, now: int) -> dict:
        name, _, every, reward, _, max_store = ANIMALS[an["kind"]]
        quota, produced, taken = self._animal_state(an, now)
        stored = max(0, produced - taken)
        hungry = quota <= 0
        nxt = 0 if hungry or produced >= quota else every - (max(0, now - int(an["fed_at"])) % every)
        return {"id": an["id"], "kind": an["kind"], "name": name, "stored": int(stored), "max_store": max_store,
                "seconds_to_next": int(nxt), "reward_each": reward, "hungry": hungry,
                "left_in_feed": max(0, quota - produced) if not hungry else 0, "every": every}

    def farm_view(self, pid: str, now: int | None = None, viewer: str | None = None) -> dict:
        now = int(now or _now())
        with self.store._lock:
            a = self._acc(pid)
            f = self._farm(a, now)
            plots = len(f["plots"])
            out = {
                "ok": True, "owner_id": pid, "owner_name": a.get("name", "Oyuncu"),
                "plots": [self._plot_view(p, now) for p in f["plots"]],
                "animals": [self._animal_view(x, now) for x in f["animals"]],
                "xp": int(f["xp"]), "level": 1 + int(f["xp"]) // 100,
                "next_plot_price": PLOT_PRICES[plots - PLOT_START] if plots < PLOT_MAX else None,
                "crops": [{"id": k, "name": v[0], "seconds": self._grow_seconds(a, k), "reward": v[2], "feed": CROP_FEED.get(k, 0)} for k, v in CROPS.items()],
                "food": FOOD.view(a, now),
                "shop": [{"id": k, "name": v[0], "price": v[1], "every": v[2], "reward": v[3], "max": v[4], "owned": sum(1 for x in f["animals"] if x["kind"] == k)} for k, v in ANIMALS.items()],
                "daily_cap": FARM_DAILY_CAP, "earned_today": int(self._earn_day(a, "farm", now)["farm"]),
                "salon_chips": int(a["salon_chips"]), "coins": int(a.get("chips", 0)),
                "elite": self.elite_active(a, now),
            }
            if viewer and viewer != pid:
                out.pop("salon_chips", None)
                out.pop("coins", None)
            return out

    def plant(self, pid: str, slot: int, crop: str, now: int | None = None) -> dict:
        now = int(now or _now())
        if crop not in CROPS:
            return {"ok": False, "code": "crop_invalid"}
        with self.store._lock:
            a = self._acc(pid)
            f = self._farm(a, now)
            if not (0 <= int(slot) < len(f["plots"])):
                return {"ok": False, "code": "plot_invalid"}
            if f["plots"][slot]:
                return {"ok": False, "code": "plot_busy"}
            f["plots"][slot] = {"crop": crop, "planted_at": now, "ready_at": now + self._grow_seconds(a, crop), "watered": False}
            self.store._save()
            return {"ok": True, "plot": self._plot_view(f["plots"][slot], now)}

    def _water(self, plot: dict, now: int) -> None:
        left = max(0, int(plot["ready_at"]) - now)
        plot["ready_at"] = now + int(left * 0.8)
        plot["watered"] = True

    def water(self, pid: str, slot: int, now: int | None = None) -> dict:
        now = int(now or _now())
        with self.store._lock:
            a = self._acc(pid)
            f = self._farm(a, now)
            if not (0 <= int(slot) < len(f["plots"])) or not f["plots"][slot]:
                return {"ok": False, "code": "plot_empty"}
            plot = f["plots"][slot]
            if plot.get("watered"):
                return {"ok": False, "code": "already_watered"}
            self._water(plot, now)
            self.store._save()
            return {"ok": True, "plot": self._plot_view(plot, now)}

    def harvest(self, pid: str, slot: int | None = None, now: int | None = None) -> dict:
        """slot verilmezse olgun bütün tarlaları toplar."""
        now = int(now or _now())
        with self.store._lock:
            a = self._acc(pid)
            f = self._farm(a, now)
            idx = range(len(f["plots"])) if slot is None else [int(slot)]
            got, xp, count, feed_got = 0, 0, 0, 0
            for i in idx:
                if not (0 <= i < len(f["plots"])):
                    continue
                p = f["plots"][i]
                if not p or int(p["ready_at"]) > now:
                    continue
                _, _, reward, cxp = CROPS[p["crop"]]
                got += reward
                xp += cxp
                feed_got += CROP_FEED.get(p["crop"], 0)
                count += 1
                f["plots"][i] = None
            if not count:
                return {"ok": False, "code": "nothing_ready"}
            give = self._cap(a, "farm", FARM_DAILY_CAP, got, now)
            a["salon_chips"] = int(a["salon_chips"]) + give
            f["xp"] = int(f["xp"]) + xp
            self.store._save()
            feed_added = FOOD.on_harvest(a, feed_got, now)
            return {"ok": True, "harvested": count, "salon_chips_gained": give, "feed_gained": feed_added, "capped": give < got, "wallet": self._wallet(a), "food": FOOD.view(a, now)}

    def buy_plot(self, pid: str, now: int | None = None) -> dict:
        now = int(now or _now())
        with self.store._lock:
            a = self._acc(pid)
            f = self._farm(a, now)
            n = len(f["plots"])
            if n >= PLOT_MAX:
                return {"ok": False, "code": "plot_max"}
            price = PLOT_PRICES[n - PLOT_START]
            if spendable_chips(a) < price:
                return {"ok": False, "code": "insufficient_coins", "required": price}
            a["chips"] = int(a["chips"]) - price
            a["stats"]["chips_spent"] = int(a["stats"].get("chips_spent", 0)) + price
            f["plots"].append(None)
            self.store._save()
            return {"ok": True, "plots": len(f["plots"]), "wallet": self._wallet(a)}

    def buy_animal(self, pid: str, kind: str, now: int | None = None) -> dict:
        now = int(now or _now())
        if kind not in ANIMALS:
            return {"ok": False, "code": "animal_invalid"}
        name, price, _, _, max_n, _ = ANIMALS[kind]
        with self.store._lock:
            a = self._acc(pid)
            f = self._farm(a, now)
            if sum(1 for x in f["animals"] if x["kind"] == kind) >= max_n:
                return {"ok": False, "code": "animal_max"}
            if spendable_chips(a) < price:
                return {"ok": False, "code": "insufficient_coins", "required": price}
            a["chips"] = int(a["chips"]) - price
            a["stats"]["chips_spent"] = int(a["stats"].get("chips_spent", 0)) + price
            # İlk yem hediye: yeni hayvan tok gelir.
            f["animals"].append({"id": f"{kind}-{len(f['animals']) + 1}-{now}", "kind": kind, "since": now, "quota": ANIMALS[kind][5], "fed_at": now, "taken": 0})
            self.store._save()
            return {"ok": True, "animals": [self._animal_view(x, now) for x in f["animals"]], "wallet": self._wallet(a)}

    def collect_animals(self, pid: str, now: int | None = None) -> dict:
        now = int(now or _now())
        with self.store._lock:
            a = self._acc(pid)
            f = self._farm(a, now)
            got = 0
            items = {"egg": 0, "milk": 0}
            for an in f["animals"]:
                _, _, every, reward, _, max_store = ANIMALS[an["kind"]]
                quota, produced, taken = self._animal_state(an, now)
                stored = produced - taken
                if stored <= 0:
                    continue
                got += stored * reward
                items["egg" if an["kind"] == "chicken" else "milk"] += stored
                an["taken"] = taken + stored
                if an["taken"] >= quota:
                    an["quota"] = 0  # yemi bitti: acıktı
            if got <= 0:
                return {"ok": False, "code": "nothing_ready"}
            give = self._cap(a, "farm", FARM_DAILY_CAP, got, now)
            a["salon_chips"] = int(a["salon_chips"]) + give
            f["xp"] = int(f["xp"]) + got // 400
            self.store._save()
            return {"ok": True, "salon_chips_gained": give, "items": items, "capped": give < got, "wallet": self._wallet(a), "animals": [self._animal_view(x, now) for x in f["animals"]]}

    def feed_animals(self, pid: str, animal_id: str = "", now: int | None = None) -> dict:
        """Aç hayvan(lar)ı besler: her biri 1 yem. animal_id boşsa bütün aç hayvanlar."""
        now = int(now or _now())
        with self.store._lock:
            a = self._acc(pid)
            f = self._farm(a, now)
            targets = [x for x in f["animals"] if (not animal_id or x["id"] == animal_id) and self._animal_state(x, now)[0] <= 0]
            if not targets:
                return {"ok": False, "code": "animal_not_hungry", "animals": [self._animal_view(x, now) for x in f["animals"]]}
            fed = []
            for an in targets:
                if FOOD.FOOD_REQUIRED and not FOOD.take(a, "feed", 1, now):
                    break
                an["quota"] = ANIMALS[an["kind"]][5]
                an["fed_at"] = now
                an["taken"] = 0
                fed.append(an["id"])
            if not fed:
                return {"ok": False, "code": "no_feed", "food": FOOD.view(a, now), "animals": [self._animal_view(x, now) for x in f["animals"]]}
            f["xp"] = int(f["xp"]) + len(fed)
            self.store._save()
            return {"ok": True, "fed": fed, "food": FOOD.view(a, now), "animals": [self._animal_view(x, now) for x in f["animals"]]}

    def help_friend(self, pid: str, friend_id: str, now: int | None = None) -> dict:
        """Arkadaşın bir tarlasını sular (büyümeyi hızlandırır); yardım eden ödül alır."""
        now = int(now or _now())
        if pid == friend_id:
            return {"ok": False, "code": "cannot_help_self"}
        with self.store._lock:
            a = self._acc(pid)
            b = self.store._data["accounts"].get(friend_id)
            if not b:
                return {"ok": False, "code": "user_not_found"}
            if friend_id not in (a.get("friends") or []):
                return {"ok": False, "code": "friends_only"}
            day = _day_key(now)
            h = self._farm(a, now)["help"]
            if h.get("day") != day:
                h.clear()
                h["day"] = day
                h["friends"] = []
            if friend_id in h["friends"]:
                return {"ok": False, "code": "already_helped_today"}
            if len(h["friends"]) >= HELP_PER_DAY:
                return {"ok": False, "code": "help_daily_limit"}
            fb = self._farm(b, now)
            target = next((i for i, p in enumerate(fb["plots"]) if p and not p.get("watered") and int(p["ready_at"]) > now), None)
            kind = "water"
            if target is None:
                # Sulanacak tarla yoksa tok hayvanlarına bakar: bir sonraki ürün 10 dk erken gelir.
                pet = [an for an in fb["animals"] if self._animal_state(an, now)[0] > 0]
                if not pet:
                    return {"ok": False, "code": "nothing_to_help"}
                for an in pet:
                    an["fed_at"] = int(an["fed_at"]) - HELP_ANIMAL_BOOST_S
                kind = "animals"
            else:
                self._water(fb["plots"][target], now)
                fb["plots"][target]["helped_by"] = a.get("name", "Arkadaş")
            h["friends"].append(friend_id)
            give = self._cap(a, "farm", FARM_DAILY_CAP, HELP_REWARD, now)
            a["salon_chips"] = int(a["salon_chips"]) + give
            try:
                msg = "tarlanı suladı; ürünün daha erken olgunlaşacak." if kind == "water" else "hayvanlarına baktı; ürünleri daha erken gelecek."
                self.store.add_notification(friend_id, "Çiftliğine yardım geldi 🌱", f"{a.get('name', 'Arkadaşın')} {msg}", "farm_help", {"from_id": pid})
            except Exception:
                pass
            self.store._save()
            return {"ok": True, "slot": target, "kind": kind, "salon_chips_gained": give, "wallet": self._wallet(a)}

    def neighbors(self, pid: str, now: int | None = None) -> dict:
        """Komşu listesi: her arkadaşın çiftlik durumu ve bugün yardım edilip edilemeyeceği."""
        now = int(now or _now())
        with self.store._lock:
            a = self._acc(pid)
            h = self._farm(a, now)["help"]
            helped = set(h.get("friends") or []) if h.get("day") == _day_key(now) else set()
            out = []
            for fid in list(a.get("friends") or [])[:60]:
                b = self.store._data["accounts"].get(fid)
                if not b:
                    continue
                fb = self._farm(b, now)
                plots = [p for p in fb["plots"] if p]
                growing = sum(1 for p in plots if int(p["ready_at"]) > now)
                thirsty = sum(1 for p in plots if not p.get("watered") and int(p["ready_at"]) > now)
                ready = sum(1 for p in plots if int(p["ready_at"]) <= now)
                fed = sum(1 for an in fb["animals"] if self._animal_state(an, now)[0] > 0)
                if fid in helped:
                    state = "helped"
                elif thirsty:
                    state = "water"
                elif fed:
                    state = "animals"
                else:
                    state = "idle"
                out.append({"id": fid, "name": b.get("name", "Oyuncu"), "avatar_url": b.get("avatar_url"),
                            "level": 1 + int(fb["xp"]) // 100, "plots": len(fb["plots"]), "growing": growing,
                            "thirsty": thirsty, "ready": ready, "animals": len(fb["animals"]), "fed_animals": fed,
                            "state": state, "can_help": state in ("water", "animals")})
            order = {"water": 0, "animals": 1, "idle": 2, "helped": 3}
            out.sort(key=lambda x: (order[x["state"]], -x["level"]))
            return {"ok": True, "neighbors": out, "helped_today": len(helped), "limit": HELP_PER_DAY, "reward": HELP_REWARD}

    # ───────── Mama / yem ─────────
    def food(self, pid: str, now: int | None = None) -> dict:
        now = int(now or _now())
        with self.store._lock:
            a = self._acc(pid)
            return {"ok": True, **FOOD.view(a, now), "coins": int(a.get("chips", 0))}

    def claim_free_food(self, pid: str, now: int | None = None) -> dict:
        now = int(now or _now())
        with self.store._lock:
            a = self._acc(pid)
            out = FOOD.claim_free(a, now)
            if out.get("ok"):
                self.store._save()
            return {**out, "food": FOOD.view(a, now)}

    def claim_food_chest(self, pid: str, now: int | None = None) -> dict:
        now = int(now or _now())
        with self.store._lock:
            a = self._acc(pid)
            out = FOOD.claim_chest(a)
            if out.get("ok"):
                self.store._save()
            return {**out, "food": FOOD.view(a, now)}

    def take_match_food(self, pid: str, now: int | None = None) -> dict:
        now = int(now or _now())
        with self.store._lock:
            a = self._acc(pid)
            got = FOOD.take_match_unseen(a)
            if got:
                self.store._save()
            return {"ok": True, "got": got, "food": FOOD.view(a, now)}

    def buy_food(self, pid: str, pack_id: str, now: int | None = None) -> dict:
        now = int(now or _now())
        with self.store._lock:
            a = self._acc(pid)
            out = FOOD.buy(a, pack_id)
            if out.get("ok"):
                self.store._save()
            return {**out, "food": FOOD.view(a, now), "wallet": self._wallet(a)}

    # ───────── Günlük sandık ─────────
    def daily_chest(self, pid: str, now: int | None = None) -> dict:
        now = int(now or _now())
        with self.store._lock:
            a = self._acc(pid)
            missions = self.store.missions(pid).get("daily", [])
            done = sum(1 for m in missions if m.get("complete"))
            total = len(missions)
            state = a.setdefault("daily_chest", {})
            return {"ok": True, "done": done, "total": total, "ready": total > 0 and done >= total, "claimed": state.get("day") == _day_key(now), "reward": self._chest_reward(a)}

    def _chest_reward(self, a: dict) -> dict:
        k = 2 if self.elite_active(a) else 1
        return {"coins": DAILY_CHEST["coins"] * k, "salon_chips": DAILY_CHEST["salon_chips"] * k}

    def claim_daily_chest(self, pid: str, now: int | None = None) -> dict:
        now = int(now or _now())
        view = self.daily_chest(pid, now)
        with self.store._lock:
            a = self._acc(pid)
            if view["claimed"] or a.get("daily_chest", {}).get("day") == _day_key(now):
                return {"ok": False, "code": "already_claimed"}
            if not view["ready"]:
                return {"ok": False, "code": "missions_not_complete", "done": view["done"], "total": view["total"]}
            r = self._chest_reward(a)
            a["daily_chest"] = {"day": _day_key(now)}
            a["chips"] = int(a.get("chips", 0)) + r["coins"]
            a["stats"]["chips_won"] = int(a["stats"].get("chips_won", 0)) + r["coins"]
            a["salon_chips"] = int(a["salon_chips"]) + r["salon_chips"]
            self.store._save()
            return {"ok": True, "reward": r, "wallet": self._wallet(a)}

    # ───────── Köy özeti (ana sayfa rozeti) ─────────
    def summary(self, pid: str, now: int | None = None) -> dict:
        now = int(now or _now())
        pets = self.pets(pid, now)
        farm = self.farm_view(pid, now)
        ready_plots = sum(1 for p in farm["plots"] if not p.get("empty") and p.get("ready"))
        ready_animals = sum(x["stored"] for x in farm["animals"]) + sum(1 for x in farm["animals"] if x.get("hungry"))
        pet_claims = sum(1 for p in pets["pets"] if not p["daily_claimed"])
        needs = sum(1 for p in pets["pets"] if p["mood"] in ("hungry", "sad"))
        free_food = 0 if pets["food"]["free_claimed"] else 1
        return {"ok": True, "ready_plots": ready_plots, "ready_animals": ready_animals, "pet_claims": pet_claims, "pets_need_care": needs, "free_food": free_food, "food": pets["food"]["inventory"], "badge": ready_plots + (1 if ready_animals else 0) + pet_claims + needs + free_food, "week": _week_key(now)}
