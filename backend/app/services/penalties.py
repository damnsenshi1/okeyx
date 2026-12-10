"""101 ceza kayıtları: her ceza nedeniyle birlikte tutulur ve masaya duyurulur.

Puanlama kuralı değişmez; burası yalnız cezanın NEDENİNİ kaydeder ki oyuncu
"niye +101 yedim" diye şaşırmasın (masa bildirimi, profil rozeti, sonuç kartı).
"""
from __future__ import annotations

PENALTY_LABELS = {
    'okey_taken': 'Okeyin alındı',
    'useful_discard': 'İşler taş attı',
    'okey_discard': 'Okey attı',
    'return_left': 'Yandan aldığını kullanamadı',
    'rule_penalty': 'Hatalı hamle',
}


def penalty_log(p) -> list:
    log = getattr(p, 'penalty_log', None)
    if log is None:
        log = []
        try:
            p.penalty_log = log
        except Exception:
            pass
    return log


def emit_event(state, event_type: str, seat: int, message: str, data: dict | None = None) -> None:
    state.event_seq += 1
    ev = {'seq': state.event_seq, 'type': event_type, 'seat': seat, 'message': message, 'data': data or {}}
    state.last_event = ev
    state.event_history.append(ev)
    state.event_history = state.event_history[-24:]


def add_penalty(state, seat: int, reason: str, amount: int = 101, by: int | None = None, emit: bool = False, tile_id: str | None = None) -> None:
    p = state.player(seat)
    p.penalty += amount
    entry = {'reason': reason, 'amount': amount, 'label': PENALTY_LABELS.get(reason, 'Ceza')}
    if by is not None:
        entry['by'] = by
    if tile_id:
        entry['tile_id'] = tile_id
    penalty_log(p).append(entry)
    if emit and reason == 'okey_taken' and by is not None:
        taker = state.player(by)
        emit_event(state, 'okey_taken', seat, f'{taker.name}, {p.name} oyuncusunun okeyini aldı • +{amount}',
                   {'penalty': amount, 'by': by, 'total_penalty': p.penalty})


def penalty_reasons(p) -> list:
    out = []
    for e in penalty_log(p):
        row = {'reason': e.get('reason'), 'label': e.get('label'), 'amount': e.get('amount', 0)}
        if e.get('by') is not None:
            row['by'] = e['by']
        out.append(row)
    return out
