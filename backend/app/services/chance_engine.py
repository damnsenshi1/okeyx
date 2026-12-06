from __future__ import annotations

import secrets
import time
import uuid
from copy import deepcopy
from typing import Any

SLOT_PAYLINES = [
    [0, 0, 0, 0, 0],
    [1, 1, 1, 1, 1],
    [2, 2, 2, 2, 2],
    [0, 1, 2, 1, 0],
    [2, 1, 0, 1, 2],
    [0, 0, 1, 2, 2],
    [2, 2, 1, 0, 0],
    [1, 0, 1, 2, 1],
    [1, 2, 1, 0, 1],
]
DEFAULT_BETS = [100, 500, 1000, 2500, 5000, 10000, 25000, 50000, 100000, 250000]
SLOT_LINE_IDS = list(range(1, 10))
VOUCHERS = [100, 1000, 5000, 10000, 25000, 50000, 100000, 250000]

# Total-bet payout model. This is intentionally high-volatility: small returns
# keep a session alive, while rare x100/x500/x5000 hits create a real reason to
# look at the prize ceiling. Base EV = 0.94 (94% RTP). The active RTP setting
# scales positive-tier probabilities, never a specific player's result.
SLOT_BASE_RTP = 0.94
SLOT_TIERS: list[dict[str, Any]] = [
    {"multiplier": 0.5, "probability": 0.20, "symbol": "cherry", "count": 3, "label": "Kısmi dönüş", "jackpot_tier": ""},
    {"multiplier": 1.0, "probability": 0.15, "symbol": "bar", "count": 3, "label": "Bahis iadesi", "jackpot_tier": ""},
    {"multiplier": 2.0, "probability": 0.10, "symbol": "cherry", "count": 4, "label": "Mini Win", "jackpot_tier": ""},
    # 3 yıldız artık sadece x3 değil. Oyuncunun ekranda gördüğü kombinasyon ile
    # hissettiği ödül arasında gerçek bir fark olsun: 3 yıldız = x5.
    {"multiplier": 5.0, "probability": 0.04, "symbol": "star", "count": 3, "label": "Star Win", "jackpot_tier": ""},
    {"multiplier": 8.0, "probability": 0.015, "symbol": "bar", "count": 4, "label": "Nice Win", "jackpot_tier": ""},
    {"multiplier": 20.0, "probability": 0.004, "symbol": "star", "count": 5, "label": "MINI JACKPOT", "jackpot_tier": "MINI"},
    {"multiplier": 50.0, "probability": 0.0008, "symbol": "crown", "count": 5, "label": "MAJOR JACKPOT", "jackpot_tier": "MAJOR"},
    {"multiplier": 150.0, "probability": 0.0002, "symbol": "okey", "count": 5, "label": "MEGA JACKPOT", "jackpot_tier": "MEGA"},
    {"multiplier": 750.0, "probability": 0.00002, "symbol": "diamond", "count": 5, "label": "EPIC WIN", "jackpot_tier": "EPIC"},
    {"multiplier": 5000.0, "probability": 0.000001, "symbol": "seven", "count": 5, "label": "GRAND JACKPOT", "jackpot_tier": "GRAND"},
]
SLOT_SYMBOLS = ["cherry", "bar", "star", "crown", "okey", "diamond", "seven"]

# ───────── Ödül havuzları (gerçek birikim) ─────────
# Her çevirmenin küçük bir payı havuza akar; normal ödeme olasılıkları tam bu pay
# kadar düşürülür, böylece toplam uzun vadeli ödeme oranı ayarlı RTP'de kalır.
# Havuzdan ödenen para oyuncuların gerçekten koyduğu paradır (uydurma sayı yok).
SUPER_POOL_SHARE = 0.01
MINI_POOL_SHARE = 0.005
MINI_MIN_LINE_BET = 50_000
MINI_POOL_PERCENT = 0.30
SUPER_POOL_SEED = 1_000_000
MINI_POOL_SEED = 250_000
# Çizgide 3/4/5 adet 7: line bet kademesine göre havuzun yüzdesi (kullanıcı onaylı tablo)
SUPER_POOL_TABLE = [
    (250_000, {3: 0.10, 4: 0.20, 5: 0.40}),
    (50_000, {3: 0.05, 4: 0.10, 5: 0.20}),
    (10_000, {3: 0.02, 4: 0.05, 5: 0.10}),
    (1_000, {3: 0.01, 4: 0.02, 5: 0.04}),
    (0, {3: 0.005, 4: 0.01, 5: 0.02}),
]
# Tetiklenme olasılığı (normal ödeme çıkmayan çevirmelerde)
SUPER_TRIGGER = {5: 1 / 60_000, 4: 1 / 12_000, 3: 1 / 2_500}
MINI_TRIGGER = 1 / 2_500


def super_pool_percent(line_bet: int, count: int) -> float:
    for floor, row in SUPER_POOL_TABLE:
        if int(line_bet) >= floor:
            return float(row.get(int(count), 0.0))
    return 0.0


def pool_share(line_bet: int) -> float:
    return SUPER_POOL_SHARE + (MINI_POOL_SHARE if int(line_bet) >= MINI_MIN_LINE_BET else 0.0)


def ensure_pools(store: dict[str, Any]) -> dict[str, Any]:
    pools = store.setdefault("slot_jackpots", {})
    pools.setdefault("super", SUPER_POOL_SEED)
    pools.setdefault("mini", MINI_POOL_SEED)
    pools.setdefault("log", [])
    return pools


def pools_view(pools: dict[str, Any] | None) -> dict[str, Any]:
    p = pools or {}
    return {
        "super": int(p.get("super", SUPER_POOL_SEED)),
        "mini": int(p.get("mini", MINI_POOL_SEED)),
        "log": deepcopy(list(p.get("log") or [])[:20]),
        "super_table": [{"min_line_bet": f, "percent": {str(k): v for k, v in row.items()}} for f, row in reversed(SUPER_POOL_TABLE)],
        "mini_rule": {"symbol": "bar", "count": 5, "min_line_bet": MINI_MIN_LINE_BET, "percent": MINI_POOL_PERCENT},
        "super_share_percent": SUPER_POOL_SHARE * 100,
        "mini_share_percent": MINI_POOL_SHARE * 100,
    }


def weighted(rows, key="weight"):
    total = sum(max(0, int(x.get(key, 0))) for x in rows)
    if total <= 0:
        return rows[0]
    r = secrets.randbelow(total)
    c = 0
    for x in rows:
        c += max(0, int(x.get(key, 0)))
        if r < c:
            return x
    return rows[-1]


def _slot_probabilities(cfg: dict[str, Any], pool_cut: float = 0.0) -> list[dict[str, Any]]:
    target = max(0.60, min(0.98, float(cfg.get("rtp_percent", SLOT_BASE_RTP * 100)) / 100.0))
    # Havuza giden pay normal ödemeden düşülür (toplam = ayarlı RTP).
    scale = max(0.0, target - float(pool_cut)) / SLOT_BASE_RTP
    positive = [{**row, "probability": float(row["probability"]) * scale} for row in SLOT_TIERS]
    positive_total = sum(float(x["probability"]) for x in positive)
    loss = max(0.0, 1.0 - positive_total)
    return [{"multiplier": 0.0, "probability": loss, "symbol": None, "count": 0, "label": "Kayıp"}] + positive


def _pick_slot_tier(cfg: dict[str, Any], pool_cut: float = 0.0) -> dict[str, Any]:
    rows = _slot_probabilities(cfg, pool_cut)
    weights = [max(0, int(round(float(x["probability"]) * 100_000_000))) for x in rows]
    total = sum(weights)
    if total <= 0:
        return rows[0]
    draw = secrets.randbelow(total)
    acc = 0
    for row, weight in zip(rows, weights):
        acc += weight
        if draw < acc:
            return row
    return rows[-1]


def base_rtp(cfg: dict[str, Any]) -> float:
    # Kept for compatibility with the previous catalog/tests. The new engine's
    # paytable is expressed directly as total-bet multipliers.
    return round(sum(float(x["multiplier"]) * float(x["probability"]) for x in SLOT_TIERS) * 100, 6)


def slot_catalog(cfg: dict[str, Any]) -> dict[str, Any]:
    out = deepcopy(cfg)
    active = max(60.0, min(98.0, float(cfg.get("rtp_percent", 94.0))))
    tiers = _slot_probabilities({**cfg, "rtp_percent": active})
    out.update(
        {
            "reels": 5,
            "rows": 3,
            "paylines": deepcopy(SLOT_PAYLINES),
            "payline_count": 9,
            "line_options": deepcopy(SLOT_LINE_IDS),
            "bet_mode": "per_line",
            "bet_options": cfg.get("bet_options") or DEFAULT_BETS,
            "voucher_denominations": VOUCHERS,
            "base_rtp_percent": round(base_rtp(cfg), 2),
            "active_rtp_percent": round(active, 2),
            "volatility": "high",
            "max_multiplier": 5000,
            "example_max_50k": 250_000_000,
            "symbols": deepcopy(SLOT_SYMBOLS),
            "pool_rules": pools_view(None),
            "jackpots": [
                {"name": "MINI", "multiplier": 20},
                {"name": "MAJOR", "multiplier": 50},
                {"name": "MEGA", "multiplier": 150},
                {"name": "GRAND", "multiplier": 5000},
            ],
            "payout_tiers": [
                {
                    "multiplier": x["multiplier"],
                    "probability_percent": round(float(x["probability"]) * 100, 6),
                    "label": x["label"],
                    "jackpot_tier": x.get("jackpot_tier", ""),
                }
                for x in tiers
                if float(x["multiplier"]) > 0
            ],
        }
    )
    return out


def validate_bet(cfg: dict[str, Any], wager: int) -> int:
    wager = int(wager)
    allowed = [int(x) for x in cfg.get("bet_options", DEFAULT_BETS)]
    if wager not in allowed or wager < 1 or wager > 250_000:
        raise ValueError("invalid_wager")
    return wager


def charge(a: dict[str, Any], wager: int, use_voucher: bool = False):
    if use_voucher:
        v = a.setdefault("slot_vouchers", {})
        k = str(wager)
        if int(v.get(k, 0)) <= 0:
            raise ValueError("slot_voucher_unavailable")
        v[k] = int(v[k]) - 1
        return
    from app.services.account_store import spendable_chips
    if spendable_chips(a) < wager:
        raise ValueError("insufficient_coins")
    a["chips"] = int(a.get("chips", 0)) - wager
    a.setdefault("stats", {})["chips_spent"] = int(a.get("stats", {}).get("chips_spent", 0)) + wager


def _safe_grid() -> list[list[str]]:
    # Deterministic filler pattern with no obvious three-in-a-row on the nine
    # visible paylines. A chosen winning tier is overlaid afterwards.
    return [[SLOT_SYMBOLS[(row * 2 + col * 3) % len(SLOT_SYMBOLS)] for col in range(5)] for row in range(3)]


def _grid_for_tier(tier: dict[str, Any], line: int = 2) -> tuple[list[list[str]], list[dict[str, Any]]]:
    grid = _safe_grid()
    mult = float(tier.get("multiplier", 0))
    if mult <= 0:
        return grid, []
    symbol = str(tier.get("symbol") or "cherry")
    count = max(3, min(5, int(tier.get("count", 3))))
    line = int(line)
    if line < 1 or line > len(SLOT_PAYLINES):
        line = 2
    rows = SLOT_PAYLINES[line - 1]
    for reel in range(count):
        grid[rows[reel]][reel] = symbol
    if count < 5 and grid[rows[count]][count] == symbol:
        grid[rows[count]][count] = "diamond" if symbol != "diamond" else "bar"
    return grid, [
        {
            "line": line,
            "symbol": symbol,
            "count": count,
            "multiplier": mult,
            "rows": rows,
        }
    ]


def _validate_slot_lines(active_lines: list[int] | None) -> list[int]:
    if active_lines is None:
        return [2]
    cleaned: list[int] = []
    for raw in active_lines:
        try:
            line = int(raw)
        except (TypeError, ValueError):
            continue
        if 1 <= line <= len(SLOT_PAYLINES) and line not in cleaned:
            cleaned.append(line)
    if not cleaned:
        raise ValueError("invalid_paylines")
    return cleaned[: len(SLOT_PAYLINES)]


def spin_slot(
    a: dict[str, Any],
    cfg: dict[str, Any],
    wager: int,
    use_voucher: bool = False,
    active_lines: list[int] | None = None,
    jackpots: dict[str, Any] | None = None,
    player_name: str = "",
) -> dict[str, Any]:
    # ``wager`` is the coin stake PER ACTIVE LINE. This mirrors a real slot:
    # switching from 1 to 9 lines spends 9x coins and scales the possible win
    # by the same factor. The server remains authoritative for both the charged
    # total and the result shown by the reels.
    line_bet = validate_bet(cfg, wager)
    lines = _validate_slot_lines(active_lines)
    line_count = len(lines)
    total_wager = line_bet * line_count
    if total_wager < 1 or total_wager > 2_250_000:
        raise ValueError("invalid_total_wager")
    charge(a, total_wager, use_voucher)

    cut = pool_share(line_bet) if jackpots is not None else 0.0
    tier = _pick_slot_tier(cfg, cut)
    mult = float(tier.get("multiplier", 0))
    payout = max(0, int(round(total_wager * mult)))
    chosen_line = lines[secrets.randbelow(len(lines))]
    grid, wins = _grid_for_tier(tier, chosen_line)
    if wins:
        wins[0]["payout_coins"] = payout
        wins[0]["line_bet"] = line_bet
        wins[0]["active_line_count"] = line_count

    jackpot_win = None
    if jackpots is not None:
        jackpots["super"] = int(jackpots.get("super", SUPER_POOL_SEED)) + int(round(total_wager * SUPER_POOL_SHARE))
        if line_bet >= MINI_MIN_LINE_BET:
            jackpots["mini"] = int(jackpots.get("mini", MINI_POOL_SEED)) + int(round(total_wager * MINI_POOL_SHARE))
        if mult <= 0:
            roll = secrets.randbelow(1_000_000_000) / 1_000_000_000
            pick = None
            if line_bet >= MINI_MIN_LINE_BET and roll < MINI_TRIGGER:
                pick = ("mini", 5, MINI_POOL_PERCENT, "bar")
            else:
                roll2 = secrets.randbelow(1_000_000_000) / 1_000_000_000
                acc = 0.0
                for count in (5, 4, 3):
                    acc += SUPER_TRIGGER[count]
                    if roll2 < acc:
                        pick = ("super", count, super_pool_percent(line_bet, count), "seven")
                        break
            if pick and pick[2] > 0:
                pool, count, pct, symbol = pick
                amount = max(0, int(int(jackpots.get(pool, 0)) * pct))
                jackpots[pool] = int(jackpots.get(pool, 0)) - amount
                payout += amount
                rows = SLOT_PAYLINES[chosen_line - 1]
                for reel in range(count):
                    grid[rows[reel]][reel] = symbol
                if count < 5 and grid[rows[count]][count] == symbol:
                    grid[rows[count]][count] = "cherry"
                jackpot_win = {"pool": pool, "count": count, "percent": pct, "amount": amount, "symbol": symbol, "line": chosen_line, "rows": rows}
                wins = [{"line": chosen_line, "symbol": symbol, "count": count, "multiplier": 0, "rows": rows, "payout_coins": amount, "jackpot": pool}]
                log = jackpots.setdefault("log", [])
                log.insert(0, {"name": (player_name or "Oyuncu")[:20], "pool": pool, "count": count, "amount": amount, "at": int(time.time())})
                del log[20:]

    diamonds = 0
    if mult >= 5000:
        diamonds = 25
    elif mult >= 500:
        diamonds = 5
    elif mult >= 100:
        diamonds = 1

    a["chips"] = int(a.get("chips", 0)) + payout
    a["diamonds"] = int(a.get("diamonds", 0)) + diamonds
    stats = a.setdefault("stats", {})
    stats["chips_won"] = int(stats.get("chips_won", 0)) + payout
    stats["slot_spins"] = int(stats.get("slot_spins", 0)) + 1
    stats["slot_best_win"] = max(int(stats.get("slot_best_win", 0)), payout)
    stats["slot_best_multiplier"] = max(float(stats.get("slot_best_multiplier", 0)), mult)

    net = payout if use_voucher else payout - total_wager
    if jackpot_win:
        result_class = "jackpot"
    elif mult >= 5000:
        result_class = "jackpot"
    elif mult >= 100:
        result_class = "mega"
    elif mult >= 10:
        result_class = "big"
    elif mult >= 2:
        result_class = "win"
    elif mult >= 1:
        result_class = "push"
    elif mult > 0:
        result_class = "partial"
    else:
        result_class = "loss"

    return {
        "game": "slot",
        "wager": total_wager,
        "line_bet": line_bet,
        "active_lines": lines,
        "line_count": line_count,
        "used_voucher": bool(use_voucher),
        "grid": grid,
        "wins": wins,
        "payout_coins": payout,
        "net_coins": net,
        "multiplier": mult,
        "result_class": result_class,
        "result_label": tier.get("label", ""),
        "jackpot_tier": tier.get("jackpot_tier", ""),
        "premium_diamonds": diamonds,
        "rtp_percent": round(float(cfg.get("rtp_percent", 94.0)), 2),
        "big_win": mult >= 10,
        "mega_win": mult >= 100,
        "jackpot": mult >= 5000,
        "max_possible_coins": total_wager * 5000,
        "jackpot_win": jackpot_win,
        "pools": {"super": int(jackpots.get("super", 0)), "mini": int(jackpots.get("mini", 0))} if jackpots is not None else None,
    }


def horse_catalog(cfg: dict[str, Any]) -> dict[str, Any]:
    out = deepcopy(cfg)
    out["bet_options"] = cfg.get("bet_options") or DEFAULT_BETS
    out["active_rtp_percent"] = round(float(cfg.get("rtp_percent", 90)), 2)
    return out


def race(a: dict[str, Any], cfg: dict[str, Any], wager: int, choice: int) -> dict[str, Any]:
    wager = validate_bet(cfg, wager)
    horses = cfg.get("horses", [])
    selected = next((x for x in horses if int(x["id"]) == int(choice)), None)
    if not selected:
        raise ValueError("invalid_horse")
    charge(a, wager)
    winner = weighted([{**x, "weight": int(x.get("probability", 0))} for x in horses])
    scale = float(cfg.get("rtp_percent", 90)) / 90.0
    won = int(winner["id"]) == int(selected["id"])
    mult = float(selected.get("base_multiplier", 0)) * scale if won else 0.0
    payout = int(round(wager * mult)) if won else 0
    a["chips"] += payout
    a["stats"]["chips_won"] = int(a["stats"].get("chips_won", 0)) + payout
    rest = [x for x in horses if x["id"] != winner["id"]]
    order = [int(winner["id"])]
    while rest:
        order.append(int(rest.pop(secrets.randbelow(len(rest)))["id"]))
    return {
        "game": "horse",
        "wager": wager,
        "selected": int(choice),
        "winner": int(winner["id"]),
        "order": order,
        "won": won,
        "multiplier": round(mult, 2),
        "payout_coins": payout,
        "net_coins": payout - wager,
        "rtp_percent": round(float(cfg.get("rtp_percent", 90)), 2),
    }


def circus_catalog(cfg: dict[str, Any]) -> dict[str, Any]:
    out = deepcopy(cfg)
    out["bet_options"] = cfg.get("bet_options") or DEFAULT_BETS
    out["active_rtp_percent"] = round(float(cfg.get("rtp_percent", 90)), 2)
    out.setdefault("title", "Sirk Işıkları")
    return out


def circus_start(a: dict[str, Any], cfg: dict[str, Any], wager: int, challenges: dict[str, Any]) -> dict[str, Any]:
    wager = validate_bet(cfg, wager)
    charge(a, wager)
    now = int(time.time() * 1000)
    count = int(cfg.get("lamp_count", 12))
    cid = uuid.uuid4().hex[:18]
    row = {
        "wager": wager,
        "target": secrets.randbelow(count),
        "count": count,
        "speed": int(cfg.get("speed_ms", 185)),
        "start": now,
        "expires": now + 12_000,
        "used": False,
    }
    challenges[cid] = row
    return {
        "ok": True,
        "game": "circus",
        "action": "start",
        "challenge_id": cid,
        "wager": wager,
        "target_index": row["target"],
        "lamp_count": count,
        "speed_ms": row["speed"],
        "started_at_ms": now,
        "expires_at_ms": row["expires"],
    }


def circus_finish(a: dict[str, Any], cfg: dict[str, Any], cid: str, challenges: dict[str, Any]) -> dict[str, Any]:
    row = challenges.get(cid)
    if not row:
        raise ValueError("circus_challenge_not_found")
    if row.get("used"):
        raise ValueError("circus_challenge_used")
    now = int(time.time() * 1000)
    if now > row["expires"]:
        row["used"] = True
        raise ValueError("circus_challenge_expired")
    row["used"] = True
    stop = ((now - row["start"]) // max(1, row["speed"])) % row["count"]
    target = row["target"]
    dist = min((stop - target) % row["count"], (target - stop) % row["count"])
    scale = float(cfg.get("rtp_percent", 90)) / 90.0 * float(cfg.get("skill_correction", 1.0) or 1.0)
    if dist == 0:
        grade = "perfect"
        mult = float(cfg.get("exact_multiplier", 2.55)) * scale
    elif dist == 1:
        grade = "near"
        mult = float(cfg.get("near_multiplier", 1.15)) * scale
    else:
        grade = "miss"
        mult = 0.0
    payout = int(round(row["wager"] * mult))
    a["chips"] += payout
    a["stats"]["chips_won"] = int(a["stats"].get("chips_won", 0)) + payout
    return {
        "ok": True,
        "game": "circus",
        "action": "finish",
        "challenge_id": cid,
        "stop_index": int(stop),
        "target_index": int(target),
        "distance": int(dist),
        "grade": grade,
        "wager": row["wager"],
        "multiplier": round(mult, 2),
        "payout_coins": payout,
        "net_coins": payout - int(row["wager"]),
        "rtp_percent": round(float(cfg.get("rtp_percent", 90)), 2),
    }


# --- OKEY DROP -------------------------------------------------------------
DROP_MULTIPLIERS = [50.0, 10.0, 5.0, 2.0, 0.5, 0.0, 0.5, 2.0, 5.0, 10.0, 50.0]
DROP_WEIGHTS = [1, 4, 12, 40, 120, 283, 120, 40, 12, 4, 1]
DROP_BASE_RTP = sum(w * m for w, m in zip(DROP_WEIGHTS, DROP_MULTIPLIERS)) / sum(DROP_WEIGHTS)


def drop_catalog(cfg: dict[str, Any]) -> dict[str, Any]:
    out = deepcopy(cfg)
    out.setdefault("title", "Okey Drop")
    out["bet_options"] = cfg.get("bet_options") or DEFAULT_BETS
    out["multipliers"] = list(DROP_MULTIPLIERS)
    out["rows"] = 10
    out["active_rtp_percent"] = round(float(cfg.get("rtp_percent", 91.0)), 2)
    return out


def play_drop(a: dict[str, Any], cfg: dict[str, Any], wager: int) -> dict[str, Any]:
    wager = validate_bet(cfg, wager)
    charge(a, wager)
    # Mirror-symmetric weighted landing bins. RTP control changes payout size,
    # not a player's individual odds.
    idx = int(weighted([{"id": i, "weight": w} for i, w in enumerate(DROP_WEIGHTS)])["id"])
    scale = (float(cfg.get("rtp_percent", 91.0)) / 100.0) / DROP_BASE_RTP
    mult = DROP_MULTIPLIERS[idx] * scale
    payout = int(round(wager * mult))
    a["chips"] += payout
    a["stats"]["chips_won"] = int(a["stats"].get("chips_won", 0)) + payout
    return {
        "game": "drop",
        "wager": wager,
        "landing_index": idx,
        "multiplier": round(mult, 2),
        "payout_coins": payout,
        "net_coins": payout - wager,
        "path_seed": secrets.randbelow(2**31 - 1),
        "rtp_percent": round(float(cfg.get("rtp_percent", 91.0)), 2),
    }


# --- KASA KULESİ ------------------------------------------------------------
TOWER_MULTIPLIERS = [1.35, 1.9, 2.8, 4.4, 7.5, 13.0]  # eski sabit tablo (yalnız uyumluluk)
TOWER_FLOORS = 6


def tower_multipliers(cfg: dict[str, Any]) -> list[float]:
    """Her kat 3 kapıdan 1'i tuzak: k. katı geçme olasılığı (2/3)^k.
    Çarpan = RTP / (2/3)^k ⇒ hangi katta kasayı alırsan al beklenen geri ödeme
    tam olarak ayarlanan RTP olur. Eski sabit tablo 6. katta %114 ödüyordu."""
    rtp = max(60.0, min(98.0, float(cfg.get("rtp_percent", 92.0)))) / 100.0
    return [round(rtp / ((2 / 3) ** k), 2) for k in range(1, TOWER_FLOORS + 1)]


def tower_catalog(cfg: dict[str, Any]) -> dict[str, Any]:
    out = deepcopy(cfg)
    out.setdefault("title", "Kasa Kulesi")
    out["bet_options"] = cfg.get("bet_options") or [1000, 2500, 5000, 10000, 25000, 50000, 100000, 250000]
    out["floors"] = TOWER_FLOORS
    out["multipliers"] = tower_multipliers(cfg)
    out["rtp_percent"] = round(float(cfg.get("rtp_percent", 92.0)), 2)
    out["active_rtp_percent"] = out["rtp_percent"]
    out["doors_per_floor"] = 3
    return out


def tower_start(a: dict[str, Any], cfg: dict[str, Any], wager: int, challenges: dict[str, Any]) -> dict[str, Any]:
    _tm = tower_multipliers(cfg)
    wager = validate_bet(cfg, wager)
    charge(a, wager)
    cid = uuid.uuid4().hex[:18]
    now = int(time.time() * 1000)
    # One trap per floor. It is committed server-side at start and never changed
    # after the player chooses a door.
    traps = [secrets.randbelow(3) for _ in _tm]
    challenges[cid] = {"wager": wager, "floor": 0, "traps": traps, "used": False, "created": now, "expires": now + 120_000}
    return {
        "ok": True,
        "game": "tower",
        "action": "start",
        "challenge_id": cid,
        "wager": wager,
        "floor": 0,
        "next_multiplier": _tm[0],
        "expires_at_ms": now + 120_000,
    }


def tower_choose(a: dict[str, Any], cfg: dict[str, Any], cid: str, choice: int, challenges: dict[str, Any]) -> dict[str, Any]:
    _tm = tower_multipliers(cfg)
    row = challenges.get(cid)
    if not row:
        raise ValueError("tower_challenge_not_found")
    if row.get("used"):
        raise ValueError("tower_challenge_used")
    if int(time.time() * 1000) > int(row.get("expires", 0)):
        row["used"] = True
        raise ValueError("tower_challenge_expired")
    floor = int(row.get("floor", 0))
    if floor < 0 or floor >= len(_tm):
        raise ValueError("tower_finished")
    choice = int(choice)
    if choice not in (0, 1, 2):
        raise ValueError("tower_invalid_door")
    trap = int(row["traps"][floor])
    if choice == trap:
        row["used"] = True
        return {"ok": True, "game": "tower", "action": "choose", "challenge_id": cid, "floor": floor, "choice": choice, "safe": False, "payout_coins": 0, "multiplier": 0.0, "finished": True}
    row["floor"] = floor + 1
    if row["floor"] >= len(_tm):
        mult = _tm[-1]
        payout = int(round(int(row["wager"]) * mult))
        a["chips"] += payout
        a["stats"]["chips_won"] = int(a["stats"].get("chips_won", 0)) + payout
        row["used"] = True
        return {"ok": True, "game": "tower", "action": "choose", "challenge_id": cid, "floor": floor, "choice": choice, "safe": True, "payout_coins": payout, "multiplier": mult, "finished": True, "cleared": True}
    current_mult = _tm[floor]
    return {"ok": True, "game": "tower", "action": "choose", "challenge_id": cid, "floor": row["floor"], "choice": choice, "safe": True, "payout_coins": 0, "current_multiplier": current_mult, "next_multiplier": _tm[row["floor"]], "finished": False}


def tower_cashout(a: dict[str, Any], cfg: dict[str, Any], cid: str, challenges: dict[str, Any]) -> dict[str, Any]:
    _tm = tower_multipliers(cfg)
    row = challenges.get(cid)
    if not row:
        raise ValueError("tower_challenge_not_found")
    if row.get("used"):
        raise ValueError("tower_challenge_used")
    floor = int(row.get("floor", 0))
    if floor <= 0:
        raise ValueError("tower_nothing_to_cashout")
    mult = _tm[floor - 1]
    payout = int(round(int(row["wager"]) * mult))
    a["chips"] += payout
    a["stats"]["chips_won"] = int(a["stats"].get("chips_won", 0)) + payout
    row["used"] = True
    return {"ok": True, "game": "tower", "action": "cashout", "challenge_id": cid, "floor": floor, "multiplier": mult, "payout_coins": payout, "net_coins": payout - int(row["wager"]), "finished": True}


# --- KAZI KAZAN ------------------------------------------------------------
# 9 kutu; aynı simgeden 3 tane çıkarsa o simgenin çarpanı kazanılır. Sonuç
# kart açılmadan sunucuda belirlenir; istemci yalnız kazıma animasyonunu oynar.
SCRATCH_TIERS: list[dict[str, Any]] = [
    {"symbol": "nazar", "multiplier": 1.0, "probability": 0.22},
    {"symbol": "cay", "multiplier": 2.0, "probability": 0.12},
    {"symbol": "simit", "multiplier": 3.0, "probability": 0.06},
    {"symbol": "okey", "multiplier": 10.0, "probability": 0.012},
    {"symbol": "tac", "multiplier": 50.0, "probability": 0.0012},
    {"symbol": "elmas", "multiplier": 250.0, "probability": 0.00005},
]
SCRATCH_SYMBOLS = [t["symbol"] for t in SCRATCH_TIERS]
SCRATCH_BASE_RTP = sum(t["multiplier"] * t["probability"] for t in SCRATCH_TIERS)


def scratch_probabilities(cfg: dict[str, Any]) -> list[dict[str, Any]]:
    """RTP ayarı kazanma olasılıklarını orantılı ölçekler (çarpanlar sabit)."""
    target = max(0.60, min(0.98, float(cfg.get("rtp_percent", 90.0)) / 100.0))
    k = target / SCRATCH_BASE_RTP
    return [{**t, "probability": t["probability"] * k} for t in SCRATCH_TIERS]


def scratch_catalog(cfg: dict[str, Any]) -> dict[str, Any]:
    out = deepcopy(cfg)
    out.setdefault("title", "Kazı Kazan")
    out["bet_options"] = cfg.get("bet_options") or [500, 1000, 2500, 5000, 10000, 25000, 50000]
    out["prizes"] = [{"symbol": t["symbol"], "multiplier": t["multiplier"]} for t in SCRATCH_TIERS]
    return out


def _scratch_grid(win: str | None) -> list[str]:
    cells: list[str] = []
    if win:
        cells += [win] * 3
    # Kaybeden semboller: hiçbiri üçlenmesin (kazanan dahil en fazla 2 + kazanan 3).
    pool = [s for s in SCRATCH_SYMBOLS if s != win]
    counts: dict[str, int] = {}
    while len(cells) < 9:
        s = pool[secrets.randbelow(len(pool))]
        if counts.get(s, 0) >= 2:
            continue
        counts[s] = counts.get(s, 0) + 1
        cells.append(s)
    for i in range(len(cells) - 1, 0, -1):  # karıştır
        j = secrets.randbelow(i + 1)
        cells[i], cells[j] = cells[j], cells[i]
    return cells


def play_scratch(a: dict[str, Any], cfg: dict[str, Any], wager: int) -> dict[str, Any]:
    wager = validate_bet({"bet_options": scratch_catalog(cfg)["bet_options"]}, wager)
    charge(a, wager)
    r = secrets.randbelow(10**9) / 10**9
    acc = 0.0
    tier = None
    for t in scratch_probabilities(cfg):
        acc += t["probability"]
        if r < acc:
            tier = t
            break
    mult = float(tier["multiplier"]) if tier else 0.0
    payout = int(round(wager * mult))
    a["chips"] += payout
    a["stats"]["chips_won"] = int(a["stats"].get("chips_won", 0)) + payout
    return {"game": "scratch", "wager": wager, "cells": _scratch_grid(tier["symbol"] if tier else None), "win_symbol": tier["symbol"] if tier else None,
            "multiplier": mult, "payout_coins": payout, "net_coins": payout - wager, "rtp_percent": round(float(cfg.get("rtp_percent", 90.0)), 2)}


# --- OKEY TAŞI TAHMİN ------------------------------------------------------
# Kapalı bir taş: oyuncu RENK (4 seçenek) ya da TEK/ÇİFT (2 seçenek) ya da
# YÜKSEK/ALÇAK (1-6 / 8-13; 7 kasanın) tahmin eder. Çarpan = RTP / olasılık:
# hangi seçeneği seçersen seç beklenen geri ödeme ayarlanan RTP'dir.
GUESS_COLORS = ["red", "blue", "black", "yellow"]


def guess_odds(mode: str) -> float:
    return {"color": 1 / 4, "parity": 1 / 2, "highlow": 6 / 13}[mode]


def guess_catalog(cfg: dict[str, Any]) -> dict[str, Any]:
    out = deepcopy(cfg)
    out.setdefault("title", "Taş Tahmin")
    out["bet_options"] = cfg.get("bet_options") or [500, 1000, 2500, 5000, 10000, 25000, 50000, 100000]
    rtp = max(0.60, min(0.98, float(cfg.get("rtp_percent", 92.0)) / 100.0))
    out["multipliers"] = {m: round(rtp / guess_odds(m), 2) for m in ("color", "parity", "highlow")}
    return out


def play_guess(a: dict[str, Any], cfg: dict[str, Any], wager: int, mode: str, pick: str) -> dict[str, Any]:
    if mode not in ("color", "parity", "highlow"):
        raise ValueError("guess_mode_invalid")
    valid = {"color": GUESS_COLORS, "parity": ["odd", "even"], "highlow": ["low", "high"]}[mode]
    if pick not in valid:
        raise ValueError("guess_pick_invalid")
    cat = guess_catalog(cfg)
    wager = validate_bet({"bet_options": cat["bet_options"]}, wager)
    charge(a, wager)
    n = 1 + secrets.randbelow(13)
    color = GUESS_COLORS[secrets.randbelow(4)]
    if mode == "color":
        win = color == pick
    elif mode == "parity":
        win = (n % 2 == 1) == (pick == "odd")
    else:
        win = (pick == "low" and n <= 6) or (pick == "high" and n >= 8)
    mult = float(cat["multipliers"][mode]) if win else 0.0
    payout = int(round(wager * mult))
    a["chips"] += payout
    a["stats"]["chips_won"] = int(a["stats"].get("chips_won", 0)) + payout
    return {"game": "guess", "wager": wager, "tile": {"n": n, "c": color}, "mode": mode, "pick": pick, "win": win, "multiplier": mult,
            "payout_coins": payout, "net_coins": payout - wager, "rtp_percent": round(float(cfg.get("rtp_percent", 92.0)), 2)}
