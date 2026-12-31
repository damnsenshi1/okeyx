"""Boğaz Kupası: biletle girilen üç turlu kupa (sahip kararı 30.12.2026).

Bir bilet bir kupa koşusudur: çeyrek final, yarı final, final. Oyuncular
gerçek kişilerle eşleşir, boş koltuğu bot doldurur; masanın giriş ücreti
yoktur. Elenen oyuncu o ana kadar kazandığını korur. Ödüller yalnız oyun
içidir: para ya da gerçek hediye verilmez.
"""
from __future__ import annotations

import random
from copy import deepcopy
from typing import Any

from .account_store import _day_key, _now

# hands: maçın el sayısı; geçenler ellerin toplam puanına göre belirlenir (sahip kararı 31.12.2026).
STAGES = (
    {"id": "quarter", "name": "Çeyrek final", "pass": 2, "hands": 1, "coins": 50_000, "diamonds": 0, "bot": "medium"},
    {"id": "semi", "name": "Yarı final", "pass": 2, "hands": 2, "coins": 150_000, "diamonds": 0, "bot": "medium"},
    {"id": "final", "name": "Final", "pass": 1, "hands": 3, "coins": 750_000, "diamonds": 10, "bot": "hard"},
)
PACKS = {"t1": {"count": 1, "diamonds": 25}, "t5": {"count": 5, "diamonds": 100}}
GEM_DAILY_LIMIT = 10
FREE_DAILY = 1
# Bilet satılan bir ürün: düşme gerçekten nadir (sahip kararı 30.12.2026, "sürekli bilet geliyor").
DROP_CHANCE = {"match": .015, "pet": .02, "slot": .001}
DROP_WEEKLY_LIMIT = 1
# Haftanın sonunda sıralamaya göre bilet ve unvan.
WEEK_PRIZES = ((1, 1, 5, "title_bogaz_sampiyonu"), (2, 3, 3, "title_bogaz_ustasi"), (4, 10, 1, "title_bogaz_ustasi"))
DAY = 86_400


def week_end(now: int) -> int:
    """Türkiye saatiyle gelecek pazartesi 00:00."""
    local = now + 3 * 3600
    days = local // DAY
    return int((days + 7 - (days + 3) % 7) * DAY - 3 * 3600)


def give_tickets(a: dict[str, Any], count: int) -> int:
    a["cup_tickets"] = max(0, int(a.get("cup_tickets", 0) or 0)) + max(0, int(count))
    return a["cup_tickets"]


def vip_daily_tickets(level: int) -> int:
    return 3 if level >= 25 else 2 if level >= 15 else 1 if level >= 5 else 0


def maybe_drop(a: dict[str, Any], source: str, now: int | None = None, rng=random) -> bool:
    """Maç, evcil hayvan ve slottan nadiren bilet düşer; toplam haftada en çok 1."""
    week = week_end(int(now or _now()))
    row = a.setdefault("cup", {}).setdefault("drops", {})
    if row.get("week") != week:
        row.clear()
        row.update({"week": week, "n": 0})
    if row["n"] >= DROP_WEEKLY_LIMIT or rng.random() >= DROP_CHANCE.get(source, 0):
        return False
    row["n"] += 1
    give_tickets(a, 1)
    return True


def gem_left(c: dict[str, Any]) -> int:
    bought = c.get("bought") or {}
    return max(0, GEM_DAILY_LIMIT - (int(bought.get("n", 0)) if bought.get("day") == _day_key() else 0))


def store_view(a: dict[str, Any], cfg: dict[str, Any]) -> dict[str, Any]:
    """Mağazanın Biletler rafı ve lobideki kırmızı nokta için kısa özet."""
    c = a.get("cup") or {}
    return {"enabled": bool((cfg.get("cup") or {}).get("enabled", True)), "daily_ready": c.get("daily") != _day_key(),
            "packs": [{"id": k, **v} for k, v in PACKS.items()], "gem_left": gem_left(c)}


# Başlamış sayılmayan koşu bu kadar saniye sahipsiz kalırsa bilet geri verilir.
ORPHAN_SECONDS = 90


class Cup:
    def __init__(self, store):
        from .phase4_service import Phase4Service
        self.store = store
        self.p4 = Phase4Service(store)

    # ───────── Kayıtlar ─────────
    def _acc(self, pid: str) -> tuple[dict[str, Any], dict[str, Any]]:
        a = self.p4._ensure_account(pid)
        a.setdefault("cup_tickets", 0)
        return a, a.setdefault("cup", {})

    def enabled(self) -> bool:
        return bool((self.p4._global()["config"].get("cup") or {}).get("enabled", True))

    def _board(self, now: int | None = None) -> dict[str, Any]:
        """Bu haftanın tablosu. Hafta değiştiyse eskisi önce ödüllendirilir."""
        root = self.p4._global().setdefault("cup", {})
        ends_at = week_end(int(now or _now()))
        cur = root.setdefault("current", {"ends_at": ends_at, "players": {}})
        if cur["ends_at"] != ends_at:
            self._close_week(root, cur)
            cur = root["current"] = {"ends_at": ends_at, "players": {}}
            self.store._save()
        return cur

    @staticmethod
    def _rank(board: dict[str, Any]) -> list[dict[str, Any]]:
        rows = [{"id": pid, **r} for pid, r in board["players"].items() if int(r.get("titles", 0)) > 0]
        rows.sort(key=lambda r: (-int(r["titles"]), -int(r.get("finals", 0)), int(r.get("runs", 0)), int(r.get("at", 0))))
        for i, r in enumerate(rows, 1):
            r["rank"] = i
        return rows

    def _close_week(self, root: dict[str, Any], board: dict[str, Any]) -> None:
        winners = []
        for r in self._rank(board)[:10]:
            tickets, title = next((t, x) for lo, hi, t, x in WEEK_PRIZES if lo <= r["rank"] <= hi)
            a = self.store._data["accounts"].get(r["id"])
            if a is None:
                continue
            a = self.p4._ensure_account(r["id"])
            give_tickets(a, tickets)
            if title not in a["inventory"]:
                a["inventory"].append(title)
            winners.append({"id": r["id"], "name": r["name"], "rank": r["rank"], "titles": r["titles"]})
            text = "Kupan bir hafta boyunca masada adının yanında durur" if r["rank"] == 1 else "Yeni unvanın envanterinde"
            self.store.add_notification(r["id"], f"Boğaz Kupası'nda haftanın {r['rank']}. oyuncususun!", f"{tickets} bilet hesabında. {text}.", "tournament")
        root["previous"] = {"ends_at": int(board["ends_at"]), "rows": winners}

    # ───────── Ekran ─────────
    def view(self, pid: str) -> dict[str, Any]:
        with self.store._lock:
            a, c = self._acc(pid)
            board = self._board()
            rows = self._rank(board)
            run = c.get("run")
            public = ("rank", "name", "titles", "finals")
            return {
                "ok": True, "enabled": self.enabled(), "tickets": int(a["cup_tickets"]),
                "diamonds": int(a["diamonds"]), "daily_ready": c.get("daily") != _day_key(), "daily_tickets": FREE_DAILY,
                "stages": [{k: s[k] for k in ("id", "name", "pass", "hands", "coins", "diamonds")} for s in STAGES],
                "run": {k: run[k] for k in ("stage", "coins", "diamonds")} if run else None,
                "last": deepcopy(c.get("last")),
                "packs": [{"id": k, **v} for k, v in PACKS.items()], "gem_left": gem_left(c),
                "drop_limit": DROP_WEEKLY_LIMIT,
                "totals": {"runs": int(c.get("runs", 0)), "finals": int(c.get("finals", 0)), "titles": int(c.get("titles", 0))},
                "week": {
                    "ends_in": max(0, int(board["ends_at"]) - _now()),
                    "rows": [{**{k: r.get(k, 0) for k in public}, "me": r["id"] == pid} for r in rows[:20]],
                    "me": next(({k: r.get(k, 0) for k in public} for r in rows if r["id"] == pid), None),
                },
                "previous": [{k: r[k] for k in ("rank", "name", "titles")} for r in ((self.p4._global().get("cup") or {}).get("previous") or {}).get("rows", [])],
                "prizes": [{"from": lo, "to": hi, "tickets": t} for lo, hi, t, _ in WEEK_PRIZES],
            }

    # ───────── Bilet ─────────
    def claim_daily(self, pid: str) -> dict[str, Any]:
        with self.store._lock:
            a, c = self._acc(pid)
            if not self.enabled():
                return {"ok": False, "code": "cup_closed"}
            if c.get("daily") == _day_key():
                return {"ok": False, "code": "already_claimed"}
            c["daily"] = _day_key()
            give_tickets(a, FREE_DAILY)
            self.store._save()
            return {"ok": True, "count": FREE_DAILY, "cup": self.view(pid)}

    def buy(self, pid: str, pack_id: str) -> dict[str, Any]:
        pack = PACKS.get(pack_id)
        if not pack:
            return {"ok": False, "code": "pack_not_found"}
        with self.store._lock:
            a, c = self._acc(pid)
            day = _day_key()
            bought = c.setdefault("bought", {})
            if bought.get("day") != day:
                bought.clear()
                bought.update({"day": day, "n": 0})
            if bought["n"] + pack["count"] > GEM_DAILY_LIMIT:
                return {"ok": False, "code": "daily_limit"}
            if int(a["diamonds"]) < pack["diamonds"]:
                return {"ok": False, "code": "insufficient_diamonds"}
            a["diamonds"] = int(a["diamonds"]) - pack["diamonds"]
            bought["n"] += pack["count"]
            give_tickets(a, pack["count"])
            self.store._save()
            return {"ok": True, "count": pack["count"], "cup": self.view(pid)}

    # ───────── Koşu ─────────
    def _undo_unplayed(self, pid: str, a: dict[str, Any], c: dict[str, Any]) -> bool:
        """İlk maç hiç başlamadıysa kupaya girilmemiş sayılır: bilet geri döner.
        (sahip bildirimi 30.12.2026: "girmediğim hâlde biletim yandı")"""
        run = c.get("run")
        if not run or int(run["stage"]) != 0:
            return False
        c["run"] = None
        c["runs"] = max(0, int(c.get("runs", 0)) - 1)
        row = self._board()["players"].get(pid)
        if row:
            row["runs"] = max(0, int(row.get("runs", 0)) - 1)
        give_tickets(a, 1)
        self.store._save()
        return True

    def heal(self, pid: str, room_alive: bool) -> None:
        """Masası kalmamış ilk tur koşusunu geri alır (uygulama kapandı, sunucu yenilendi)."""
        with self.store._lock:
            a, c = self._acc(pid)
            run = c.get("run")
            if run and not room_alive and _now() - int(run.get("at", 0)) >= ORPHAN_SECONDS:
                self._undo_unplayed(pid, a, c)

    def begin(self, pid: str) -> dict[str, Any]:
        """Süren koşunun turunu verir; koşu yoksa bir bilet harcayıp başlatır."""
        with self.store._lock:
            a, c = self._acc(pid)
            run = c.get("run")
            if not run:
                if not self.enabled():
                    return {"ok": False, "code": "cup_closed"}
                if int(a["cup_tickets"]) < 1:
                    return {"ok": False, "code": "no_cup_ticket"}
                a["cup_tickets"] = int(a["cup_tickets"]) - 1
                run = c["run"] = {"stage": 0, "coins": 0, "diamonds": 0, "room": None, "at": _now()}
                c["runs"] = int(c.get("runs", 0)) + 1
                self._week_row(pid, a)["runs"] += 1
                self.store._save()
            return {"ok": True, "stage": int(run["stage"])}

    def seated(self, pid: str, room_id: str) -> None:
        with self.store._lock:
            _, c = self._acc(pid)
            if c.get("run"):
                c["run"]["room"] = room_id
                self.store._save()

    def _week_row(self, pid: str, a: dict[str, Any]) -> dict[str, Any]:
        row = self._board()["players"].setdefault(pid, {"titles": 0, "finals": 0, "runs": 0, "at": 0})
        row["name"] = str(a.get("name") or "Oyuncu")[:18]
        return row

    def finish_stage(self, pid: str, room_id: str, rank: int) -> dict[str, Any] | None:
        """Masa bitti: geçen oyuncu ödülünü alıp ilerler, geçemeyen elenir.
        Sonuç yalnız oyuncunun oturduğu masadan ve bir kez işlenir."""
        with self.store._lock:
            if not self.store.get(pid):
                return None
            a, c = self._acc(pid)
            run = c.get("run")
            if not run or run.get("room") != room_id:
                return None
            stage = STAGES[int(run["stage"])]
            is_final = int(run["stage"]) == len(STAGES) - 1
            passed = 1 <= int(rank) <= stage["pass"]
            coins = diamonds = 0
            if passed:
                coins = self.store.credit(pid, stage["coins"], f"Boğaz Kupası • {stage['name']}", notify=False)
                diamonds = stage["diamonds"]
                a["diamonds"] = int(a["diamonds"]) + diamonds
                run["coins"] += coins
                run["diamonds"] += diamonds
            if is_final:
                c["finals"] = int(c.get("finals", 0)) + 1
                row = self._week_row(pid, a)
                row["finals"] += 1
                if passed:
                    c["titles"] = int(c.get("titles", 0)) + 1
                    row["titles"] += 1
                    row["at"] = _now()
                    self.store.record_activity("cup", pid, f"{a['name']} Boğaz Kupası'nı kazandı", {})
            champion = is_final and passed
            result = {
                "stage": int(run["stage"]), "stage_name": stage["name"], "rank": int(rank), "passed": passed, "champion": champion,
                "coins": coins, "diamonds": diamonds, "total_coins": run["coins"], "total_diamonds": run["diamonds"],
                "next": STAGES[int(run["stage"]) + 1]["name"] if passed and not is_final else None, "at": _now(),
            }
            c["last"] = result
            if passed and not is_final:
                run["stage"] = int(run["stage"]) + 1
                run["room"] = None
            else:
                c["run"] = None
            self.store._save()
            return deepcopy(result)

    def leave(self, pid: str, room_id: str, playing: bool) -> None:
        """Maç sürerken kalkan elenir; maç başlamadan çıkan hiçbir şey kaybetmez:
        ilk turdaysa bileti geri gelir, sonraki turdaysa turu onu bekler."""
        if playing:
            self.finish_stage(pid, room_id, 4)
            return
        with self.store._lock:
            a, c = self._acc(pid)
            if (c.get("run") or {}).get("room") == room_id:
                if self._undo_unplayed(pid, a, c):
                    return
                c["run"]["room"] = None
                self.store._save()
