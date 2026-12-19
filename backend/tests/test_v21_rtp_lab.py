from app.services.phase4_service import DEFAULT_PHASE4_CONFIG as C
from app.services import rtp_lab


def test_every_chance_game_pays_exactly_its_configured_rtp():
    for game, cfg in C['side_games'].items():
        if 'rtp_percent' not in cfg or game == 'circus':
            continue
        exact = rtp_lab.analytic(game, cfg)['exact_rtp']
        assert abs(exact - float(cfg['rtp_percent'])) <= 1.5, (game, exact)


def test_rtp_follows_moderation_setting():
    for game in ('slot', 'drop', 'horse', 'tower'):
        cfg = dict(C['side_games'][game]); cfg['rtp_percent'] = 88.0
        exact = rtp_lab.analytic(game, cfg)['exact_rtp']
        assert abs(exact - 88.0) <= 1.5, (game, exact)


def test_simulation_agrees_with_math_for_low_variance_games():
    for game in ('tower', 'horse'):
        cfg = C['side_games'][game]
        sim = rtp_lab.simulate(game, cfg, 30000)
        exact = rtp_lab.analytic(game, cfg)['exact_rtp']
        # Rastgele simülasyon: 1,5×ci95 (~3σ) sınırı birkaç yüz çalıştırmada bir
        # tesadüfen aşılıyordu (CI'da 3,04 > 3,0). 2×ci95 (~4σ) hâlâ gerçek bir
        # RTP sapmasını yakalar ama tesadüfi kırmızıyı bitirir.
        assert abs(sim['measured_rtp'] - exact) <= max(3.0, sim['ci95'] * 2.0), (game, sim, exact)
