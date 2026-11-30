"""Şans salonu RTP doğrulaması.

Her oyunun GERÇEK oyun motoru (chance_engine) sanal bir hesapla binlerce kez
oynatılır; toplam ödeme / toplam bahis = ölçülen RTP. Moderasyon panelindeki
ayarlı RTP ile ölçülen RTP yan yana gösterilir, böylece "ayar ne, gerçekte ne
veriyor" kesin olarak görülür. Gerçek oyuncu hesaplarına dokunmaz.
"""
from __future__ import annotations

import math
import random
from copy import deepcopy
from typing import Any

from . import chance_engine as ce


def _wallet() -> dict[str, Any]:
    return {"chips": 10**15, "stats": {}, "slot_vouchers": {}}


def _stats(payouts: list[float], wagers: list[float]) -> dict[str, Any]:
    total_w = sum(wagers) or 1.0
    rtp = sum(payouts) / total_w * 100.0
    n = len(payouts)
    # %95 güven aralığı (oran tahmini, el başına getiri dağılımından)
    ratios = [p / w for p, w in zip(payouts, wagers) if w]
    mean = sum(ratios) / max(1, len(ratios))
    var = sum((r - mean) ** 2 for r in ratios) / max(1, len(ratios) - 1)
    ci = 1.96 * math.sqrt(var / max(1, len(ratios))) * 100.0
    hits = sum(1 for p in payouts if p > 0)
    return {"rounds": n, "measured_rtp": round(rtp, 2), "ci95": round(ci, 2), "hit_rate": round(hits / max(1, n) * 100.0, 1)}


def simulate(game: str, cfg: dict[str, Any], rounds: int = 20000) -> dict[str, Any]:
    cfg = deepcopy(cfg)
    rounds = max(100, min(200_000, int(rounds)))
    bet = int((cfg.get("bet_options") or ce.DEFAULT_BETS)[0])
    payouts: list[float] = []
    wagers: list[float] = []
    if game == "slot":
        for _ in range(rounds):
            out = ce.spin_slot(_wallet(), cfg, bet)
            payouts.append(float(out["payout_coins"])); wagers.append(float(out["wager"]))
        res = _stats(payouts, wagers)
    elif game == "horse":
        ids = [int(h["id"]) for h in cfg.get("horses", [])]
        per: dict[int, dict[str, Any]] = {}
        for hid in ids:
            p: list[float] = []; w: list[float] = []
            for _ in range(rounds // max(1, len(ids))):
                out = ce.race(_wallet(), cfg, bet, hid)
                p.append(float(out["payout_coins"])); w.append(float(bet))
            per[hid] = _stats(p, w)
            payouts += p; wagers += w
        res = _stats(payouts, wagers)
        res["per_choice"] = {str(k): v["measured_rtp"] for k, v in per.items()}
    elif game == "drop":
        for _ in range(rounds):
            out = ce.play_drop(_wallet(), cfg, bet)
            payouts.append(float(out["payout_coins"])); wagers.append(float(bet))
        res = _stats(payouts, wagers)
    elif game == "tower":
        # Oyuncu stratejisi: her kat sayısında bozdurma ayrı ölçülür.
        floors = len(ce.tower_multipliers(cfg))
        per = {}
        for stop in range(1, floors + 1):
            p = []; w = []
            for _ in range(rounds // floors):
                ch: dict[str, Any] = {}
                a = _wallet()
                st = ce.tower_start(a, cfg, bet, ch)
                cid = st["challenge_id"]
                paid = 0.0
                for _f in range(stop):
                    out = ce.tower_choose(a, cfg, cid, random.randrange(3), ch)
                    if not out.get("safe"):
                        break
                    if out.get("finished"):
                        paid = float(out.get("payout_coins", 0)); break
                else:
                    if not ch[cid].get("used"):
                        paid = float(ce.tower_cashout(a, cfg, cid, ch)["payout_coins"])
                p.append(paid); w.append(float(bet))
            per[str(stop)] = _stats(p, w)["measured_rtp"]
            payouts += p; wagers += w
        res = _stats(payouts, wagers)
        res["per_choice"] = per
    elif game == "scratch":
        for _ in range(rounds):
            out = ce.play_scratch(_wallet(), cfg, bet)
            payouts.append(float(out["payout_coins"])); wagers.append(float(bet))
        res = _stats(payouts, wagers)
    elif game == "guess":
        per = {}
        for mode, picks in (("color", ce.GUESS_COLORS), ("parity", ["odd", "even"]), ("highlow", ["low", "high"])):
            p = []; w = []
            for i in range(rounds // 3):
                out = ce.play_guess(_wallet(), cfg, bet, mode, picks[i % len(picks)])
                p.append(float(out["payout_coins"])); w.append(float(bet))
            per[mode] = _stats(p, w)["measured_rtp"]
            payouts += p; wagers += w
        res = _stats(payouts, wagers)
        res["per_choice"] = per
    elif game == "circus":
        # Beceri oyunu: sonuç oyuncunun zamanlamasına bağlı. Rastgele basan
        # oyuncu için beklenen getiri analitik hesaplanır.
        n = max(1, int(cfg.get("lamp_count", 12)))
        exact = float(cfg.get("exact_multiplier", 2.55)); near = float(cfg.get("near_multiplier", 1.15))
        rtp = (exact * 1 / n + near * 2 / n) * 100.0
        res = {"rounds": 0, "measured_rtp": round(rtp, 2), "ci95": 0.0, "hit_rate": round(3 / n * 100.0, 1), "note": "rastgele basan oyuncu için analitik"}
    else:
        raise ValueError("unknown_game")
    res["configured_rtp"] = round(float(cfg.get("rtp_percent", 0) or 0), 2)
    res["diff"] = round(res["measured_rtp"] - res["configured_rtp"], 2)
    return res


def simulate_all(side_games: dict[str, Any], rounds: int = 20000) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for game, cfg in side_games.items():
        if "rtp_percent" not in cfg:
            continue
        try:
            out[game] = {"title": cfg.get("title", game), **simulate(game, cfg, rounds)}
        except Exception as exc:  # pragma: no cover - rapor bozulmasın
            out[game] = {"title": cfg.get("title", game), "error": str(exc)[:120]}
    return out


def analytic(game: str, cfg: dict[str, Any]) -> dict[str, Any]:
    """Oyunun matematiksel (kesin) beklenen RTP'si; rastgelelik içermez."""
    if game == "slot":
        # Normal ödemeler + uzun vadede havuzdan geri dönen pay (havuz payı kadar
        # normal ödeme düşürüldüğü için toplam ayarlı RTP'ye eşittir).
        bet = int((cfg.get("bet_options") or ce.DEFAULT_BETS)[0])
        cut = ce.pool_share(bet)
        rows = ce._slot_probabilities(cfg, cut)
        base = sum(float(r["multiplier"]) * float(r["probability"]) for r in rows)
        return {"exact_rtp": round((base + cut) * 100.0, 2), "base_rtp": round(base * 100.0, 2), "pool_share": round(cut * 100.0, 2)}
    if game == "drop":
        scale = (float(cfg.get("rtp_percent", 91.0)) / 100.0) / ce.DROP_BASE_RTP
        return {"exact_rtp": round(ce.DROP_BASE_RTP * scale * 100.0, 2)}
    if game == "horse":
        horses = cfg.get("horses", [])
        total = sum(int(h.get("probability", 0)) for h in horses) or 1
        scale = float(cfg.get("rtp_percent", 90)) / 90.0
        per = {str(h["id"]): round(int(h.get("probability", 0)) / total * float(h.get("base_multiplier", 0)) * scale * 100.0, 2) for h in horses}
        return {"exact_rtp": round(sum(per.values()) / max(1, len(per)), 2), "per_choice": per}
    if game == "tower":
        mults = ce.tower_multipliers(cfg)
        per = {str(k): round(((2 / 3) ** k) * mults[k - 1] * 100.0, 2) for k in range(1, len(mults) + 1)}
        return {"exact_rtp": round(sum(per.values()) / max(1, len(per)), 2), "per_choice": per}
    if game == "scratch":
        rows = ce.scratch_probabilities(cfg)
        return {"exact_rtp": round(sum(r["multiplier"] * r["probability"] for r in rows) * 100.0, 2)}
    if game == "guess":
        m = ce.guess_catalog(cfg)["multipliers"]
        per = {k: round(ce.guess_odds(k) * v * 100.0, 2) for k, v in m.items()}
        return {"exact_rtp": round(sum(per.values()) / len(per), 2), "per_choice": per}
    if game == "circus":
        n = max(1, int(cfg.get("lamp_count", 12)))
        scale = float(cfg.get("rtp_percent", 90)) / 90.0
        exact = float(cfg.get("exact_multiplier", 2.55)) * scale
        near = float(cfg.get("near_multiplier", 1.15)) * scale
        return {"exact_rtp": round((exact + 2 * near) / n * 100.0, 2), "skill_max_rtp": round(exact * 100.0, 2),
                "note": "Beceri oyunu: rastgele basan oyuncu bu orana yaklaşır, tam zamanında basan daha çok kazanır."}
    return {}


def report(side_games: dict[str, Any], realized: dict[str, Any], rounds: int = 20000) -> dict[str, Any]:
    """Moderasyon raporu: ayarlı, kesin (matematik), simülasyon, gerçek oyunlar."""
    sim = simulate_all(side_games, rounds)
    out: dict[str, Any] = {}
    for game, cfg in side_games.items():
        if "rtp_percent" not in cfg:
            continue
        a = analytic(game, cfg)
        s = sim.get(game, {})
        r = realized.get(game, {})
        out[game] = {
            "title": cfg.get("title", game),
            "configured_rtp": round(float(cfg.get("rtp_percent", 0) or 0), 2),
            "exact_rtp": a.get("exact_rtp"),
            "skill_max_rtp": a.get("skill_max_rtp"),
            "per_choice": a.get("per_choice"),
            "simulated_rtp": s.get("measured_rtp"),
            "simulated_ci95": s.get("ci95"),
            "simulated_rounds": s.get("rounds"),
            "hit_rate": s.get("hit_rate"),
            "realized_rtp": r.get("realized_percent"),
            "realized_rounds": r.get("rounds", 0),
            "note": a.get("note", ""),
        }
    return out
