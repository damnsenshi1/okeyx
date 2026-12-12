"""Oyuncuyu tutan küçük ödüller ve korumalar (1.1.7).

Ekonomi kararı (sahip "kazancımız ve mantıklı olanı" bana bıraktı):
- Altın (yumuşak para) ödülleri masa ücretlerine göre ölçülü: bir 10K masanın
  birkaç katı. Hoş geldin altını 1M olduğundan bunlar enflasyon yaratmaz.
- Elmas (gelir kaynağı) ücretsiz yollardan YALNIZ küçük miktarlarda gelir
  (haftalık görev zinciri 1, lig ödülleri 1–5). Böylece elmasın değeri korunur,
  satın alma açıldığında anlamlı kalır.

Hepsi hesap sözlüğü üzerinde çalışır; çağıran AccountStore kilidini tutar.
"""
from __future__ import annotations

import time

# Üst üste galibiyet bonusu (altın) – yalnız eşiğe ilk ulaşıldığında.
STREAK_BONUS = {3: 10_000, 5: 25_000, 10: 75_000}
# Görev zinciri: günün 3 görevini bitiren / haftanın 3 görevini bitiren.
DAILY_CHAIN_REWARD = {'chips': 20_000, 'diamonds': 0}
WEEKLY_CHAIN_REWARD = {'chips': 60_000, 'diamonds': 1}
# Geri dönüş: 3+ gün girmeyene, en fazla haftada bir.
COMEBACK_AFTER_S = 3 * 86400
COMEBACK_COOLDOWN_S = 7 * 86400
COMEBACK_REWARD = 50_000
# Haftalık lig sonu ödülü (geçen haftanın kademesine göre).
LEAGUE_REWARDS = {
    'Bronz': {'chips': 0, 'diamonds': 0},
    'Gümüş': {'chips': 10_000, 'diamonds': 0},
    'Altın': {'chips': 30_000, 'diamonds': 1},
    'Elmas': {'chips': 75_000, 'diamonds': 3},
    'Şampiyonlar': {'chips': 150_000, 'diamonds': 5},
}
# Yeni oyuncu koruması: ilk 20 maçta en fazla 10K'lık masalar.
NEW_PLAYER_GAMES = 20
NEW_PLAYER_MAX_FEE = 10_000


def _now() -> int:
    return int(time.time())


def streak_bonus(a: dict) -> int:
    """Galibiyetten SONRA çağrılır; eşiğe ulaşıldıysa bonusu verir, tutarı döner."""
    streak = int((a.get('stats') or {}).get('current_streak', 0) or 0)
    bonus = STREAK_BONUS.get(streak, 0)
    if bonus:
        a['chips'] = int(a.get('chips', 0) or 0) + bonus
        a['stats']['chips_won'] = int(a['stats'].get('chips_won', 0) or 0) + bonus
    return bonus


def comeback_bonus(a: dict, now: int | None = None) -> int:
    """Girişte (last_seen güncellenmeden ÖNCE) çağrılır."""
    now = now or _now()
    last = int(a.get('last_seen', 0) or 0)
    if not last or now - last < COMEBACK_AFTER_S:
        return 0
    if now - int(a.get('comeback_at', 0) or 0) < COMEBACK_COOLDOWN_S:
        return 0
    a['comeback_at'] = now
    a['chips'] = int(a.get('chips', 0) or 0) + COMEBACK_REWARD
    return COMEBACK_REWARD


def chain_status(a: dict, daily_defs: list, weekly_defs: list) -> dict:
    ms = a.get('mission_state') or {}
    chain = a.setdefault('mission_chain', {})

    def one(bucket: str, defs: list, key: str, reward: dict) -> dict:
        state = ms.get(bucket) or {}
        done = sum(1 for d in defs if (state.get(d['id']) or {}).get('claimed'))
        period = ms.get('day' if bucket == 'daily' else 'week')
        claimed = chain.get(key) == period
        return {'done': done, 'total': len(defs), 'ready': done >= len(defs) and not claimed, 'claimed': claimed, 'reward': reward}

    return {'daily': one('daily', daily_defs, 'daily', DAILY_CHAIN_REWARD), 'weekly': one('weekly', weekly_defs, 'weekly', WEEKLY_CHAIN_REWARD)}


def claim_chain(a: dict, bucket: str, daily_defs: list, weekly_defs: list) -> dict:
    st = chain_status(a, daily_defs, weekly_defs).get(bucket)
    if not st:
        return {'ok': False, 'code': 'chain_not_found'}
    if st['claimed']:
        return {'ok': False, 'code': 'already_claimed'}
    if not st['ready']:
        return {'ok': False, 'code': 'not_complete'}
    ms = a.get('mission_state') or {}
    a.setdefault('mission_chain', {})[bucket] = ms.get('day' if bucket == 'daily' else 'week')
    r = st['reward']
    a['chips'] = int(a.get('chips', 0) or 0) + int(r['chips'])
    a['diamonds'] = int(a.get('diamonds', 0) or 0) + int(r['diamonds'])
    return {'ok': True, 'reward': r}


def league_rollover(a: dict, new_week: str) -> dict | None:
    """Lig haftası değişirken: geçen haftanın kademesine göre bekleyen ödül yazar."""
    league = a.get('league') or {}
    old_week = league.get('week')
    if not old_week or old_week == new_week:
        return None
    tier = str(league.get('tier') or 'Bronz')
    reward = LEAGUE_REWARDS.get(tier) or LEAGUE_REWARDS['Bronz']
    a['league_last'] = {'week': old_week, 'tier': tier, 'points': int(league.get('points', 0) or 0)}
    if reward['chips'] or reward['diamonds']:
        a['league_reward'] = {'week': old_week, 'tier': tier, **reward}
        return a['league_reward']
    return None


def claim_league_reward(a: dict) -> dict:
    r = a.get('league_reward')
    if not r:
        return {'ok': False, 'code': 'no_reward'}
    a.pop('league_reward', None)
    a['chips'] = int(a.get('chips', 0) or 0) + int(r.get('chips', 0))
    a['diamonds'] = int(a.get('diamonds', 0) or 0) + int(r.get('diamonds', 0))
    return {'ok': True, 'reward': r}


def new_player_limited(a: dict | None, fee: int) -> bool:
    if not a:
        return False
    games = int((a.get('stats') or {}).get('games', 0) or 0)
    return games < NEW_PLAYER_GAMES and int(fee) > NEW_PLAYER_MAX_FEE


def record_showcase(a: dict, delta: int, entry_fee: int, finish_meta: dict | None = None) -> None:
    """Profil vitrini: en büyük kazanç, en sık oynanan masa, okeyle bitiş sayısı."""
    sc = a.setdefault('showcase', {})
    if delta > int(sc.get('biggest_win', 0) or 0):
        sc['biggest_win'] = int(delta)
        sc['biggest_win_at'] = _now()
    fees = sc.setdefault('fees', {})
    key = str(int(entry_fee or 0))
    fees[key] = int(fees.get(key, 0) or 0) + 1
    if (finish_meta or {}).get('joker_finish'):
        sc['okey_finishes'] = int(sc.get('okey_finishes', 0) or 0) + 1


def showcase_view(a: dict) -> dict:
    sc = a.get('showcase') or {}
    fees = sc.get('fees') or {}
    fav = max(fees.items(), key=lambda kv: kv[1])[0] if fees else None
    st = a.get('stats') or {}
    return {
        'biggest_win': int(sc.get('biggest_win', 0) or 0),
        'okey_finishes': int(sc.get('okey_finishes', 0) or 0),
        'favorite_fee': int(fav) if fav is not None else None,
        'best_streak': int(st.get('best_streak', 0) or 0),
        'league_last': a.get('league_last'),
        'achievements': len(a.get('achievements') or []),
    }
