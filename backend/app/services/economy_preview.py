"""Read-only aggregates. No grant, claim or publish path."""
from app.services.account_store import LEDGER_KEEP, _day_key


def return_cohort(last_seen, now):
    if not isinstance(last_seen, (int, float)) or not 0 < last_seen <= now:
        return None
    days = (now - last_seen) // 86400
    return 15 if days >= 15 else 10 if days >= 10 else None


def economy_preview(accounts, sessions, now):
    days = {_day_key(now - i * 86400): dict(coins_in=0, coins_out=0, diamonds_in=0,
            diamonds_out=0, staff_net=0, transfer_net=0) for i in range(7)}
    cohorts = {10: 0, 15: 0}
    capped = 0
    for account in accounts:
        cohort = return_cohort(account.get('last_seen'), now)
        if cohort:
            cohorts[cohort] += 1
        ledger = account.get('ledger') or []
        capped += int(len(ledger) >= LEDGER_KEEP)
        for row in ledger:
            if not isinstance(row, dict):
                continue
            try:
                at = int(row.get('at') or 0)
                if not now - 7 * 86400 <= at <= now:
                    continue
                bucket = days.get(_day_key(at))
                coins = int(row.get('coins') or 0)
                diamonds = int(row.get('diamonds') or 0)
            except (TypeError, ValueError, OverflowError):
                continue
            if bucket is None:
                continue
            source = str(row.get('source') or '')
            if source.startswith(('POST /api/staff2/op', 'POST /api/phase4/staff/wallet')):
                bucket['staff_net'] += coins
                continue
            if source.startswith(('transfer:', 'POST /api/social/transfer-coins')):
                bucket['transfer_net'] += coins
                continue
            for currency, amount in (('coins', coins), ('diamonds', diamonds)):
                bucket[currency + ('_in' if amount >= 0 else '_out')] += abs(amount)
    viewers = set()
    claims = 0
    for session in sessions:
        if not session.get('used') or not session.get('ssv_verified'):
            continue
        at = session.get('used_at')
        if isinstance(at, (int, float)) and 0 < at <= now and _day_key(at) == _day_key(now):
            claims += 1
            viewers.add(session.get('player_id'))
    return {'daily': [{'day': day, **row} for day, row in days.items()],
            'capped': capped, 'verified_claims_today': claims, 'viewers_today': len(viewers),
            'draft': {'enabled': False, 'diamonds_per_ad': None,
                      'return_cohorts': [{'after_days': k, 'candidates': v, 'reward': None}
                                         for k, v in cohorts.items()]}}
