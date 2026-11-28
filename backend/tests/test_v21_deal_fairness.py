"""Taş dağıtımı adil mi? Binlerce dağıtımda hiçbir koltuk okey, sahte okey,
çift ya da yüksek taş bakımından kayırılmamalı."""
from collections import Counter
from app.services.game_runtime import Room, find_pairs


def test_deal_gives_no_seat_an_advantage():
    n = 3000
    okeys = Counter(); fakes = Counter(); pairs = Counter(); points = Counter()
    for i in range(n):
        r = Room(seed=100000 + i, random_starter=False)
        rules = r.service.rules
        for seat in range(4):
            hand = r.state.player(seat).hand[:21]
            okeys[seat] += sum(1 for t in hand if rules._is_joker(t))
            fakes[seat] += sum(1 for t in hand if t.fake_joker)
            pairs[seat] += len(find_pairs(rules, hand))
            points[seat] += sum(int(rules._norm(t).number or 0) for t in hand if not rules._is_joker(t))
    for c in (okeys, fakes, pairs, points):
        vals = [c[s] for s in range(4)]
        mean = sum(vals) / 4
        # Her koltuk ortalamadan en fazla %6 sapar (rastgele dalgalanma payı).
        assert all(abs(v - mean) <= mean * 0.06 for v in vals), vals
    # Okey dağılımı beklenene yakın: 106 taştan 2 okey, elde 21 taş.
    exp = n * 2 * 21 / 105
    assert abs(sum(okeys.values()) / 4 - exp) <= exp * 0.08
