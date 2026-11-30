"""Slot ödül havuzları: gerçek birikim, bahis kademesine göre pay, mini havuz 50K+,
toplam ödeme oranı ayarlı RTP'de kalır."""
from app.services import chance_engine as ce
from app.services import rtp_lab
from app.services.phase4_service import DEFAULT_PHASE4_CONFIG as C


def _wallet():
    return {"chips": 10**12, "stats": {}, "slot_vouchers": {}}


def _loss_tier(monkeypatch):
    monkeypatch.setattr(ce, "_pick_slot_tier", lambda cfg, cut=0.0: {"multiplier": 0.0, "probability": 1, "symbol": None, "count": 0, "label": "Kayıp"})


def test_pools_grow_from_real_contributions():
    cfg = C["side_games"]["slot"]
    pools = {"super": 0, "mini": 0, "log": []}
    out = ce.spin_slot(_wallet(), cfg, 1000, active_lines=[1, 2, 3], jackpots=pools)
    assert pools["super"] >= 30  # %1 x 3.000 (havuzdan ödeme çıkmadıysa)
    assert pools["mini"] == 0    # 50K altı mini havuza katkı vermez
    assert out["pools"]["super"] == pools["super"]
    ce.spin_slot(_wallet(), cfg, 50000, active_lines=[2], jackpots=pools)
    assert pools["mini"] == 250  # %0,5 x 50.000


def test_super_pool_pays_by_bet_tier(monkeypatch):
    cfg = C["side_games"]["slot"]
    _loss_tier(monkeypatch)
    monkeypatch.setattr(ce, "SUPER_TRIGGER", {5: 0.0, 4: 0.0, 3: 1.0})
    pools = {"super": 10_000_000, "mini": 0, "log": []}
    out = ce.spin_slot(_wallet(), cfg, 10000, active_lines=[2], jackpots=pools, player_name="Senshi")
    jw = out["jackpot_win"]
    assert jw["pool"] == "super" and jw["count"] == 3 and jw["percent"] == 0.02
    assert jw["amount"] == int((10_000_000 + 100) * 0.02)
    assert out["payout_coins"] == jw["amount"]
    assert pools["super"] == 10_000_100 - jw["amount"]
    assert pools["log"][0]["name"] == "Senshi"
    assert [out["grid"][1][i] for i in range(3)] == ["seven"] * 3
    assert out["result_class"] == "jackpot"


def test_mini_pool_only_for_50k_line_bet(monkeypatch):
    cfg = C["side_games"]["slot"]
    _loss_tier(monkeypatch)
    monkeypatch.setattr(ce, "MINI_TRIGGER", 1.0)
    monkeypatch.setattr(ce, "SUPER_TRIGGER", {5: 0.0, 4: 0.0, 3: 0.0})
    pools = {"super": 0, "mini": 1_000_000, "log": []}
    small = ce.spin_slot(_wallet(), cfg, 25000, active_lines=[2], jackpots=pools)
    assert small["jackpot_win"] is None
    big = ce.spin_slot(_wallet(), cfg, 50000, active_lines=[2], jackpots=pools)
    jw = big["jackpot_win"]
    assert jw["pool"] == "mini" and jw["count"] == 5 and jw["percent"] == 0.30
    assert [big["grid"][1][i] for i in range(5)] == ["bar"] * 5


def test_total_rtp_stays_at_setting_with_pools():
    for rtp in (94.0, 88.0):
        cfg = dict(C["side_games"]["slot"]); cfg["rtp_percent"] = rtp
        a = rtp_lab.analytic("slot", cfg)
        assert abs(a["exact_rtp"] - rtp) < 0.05, a
        assert a["base_rtp"] < rtp
    # Yüksek bahiste (mini dahil) normal ödeme payı tam havuz payı kadar düşer.
    base_hi = sum(float(r["multiplier"]) * float(r["probability"]) for r in ce._slot_probabilities(C["side_games"]["slot"], ce.pool_share(50000)))
    assert abs((base_hi + ce.pool_share(50000)) * 100 - float(C["side_games"]["slot"]["rtp_percent"])) < 0.05


def test_five_bar_is_no_longer_a_common_base_win():
    assert not any(t["symbol"] == "bar" and t["count"] == 5 for t in ce.SLOT_TIERS)
