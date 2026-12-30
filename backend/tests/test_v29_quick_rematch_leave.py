"""Hızlı masada maç sonu (kullanıcı kararı): TEKRAR OYNA maçı herkesle hemen
başlatmaz; MENÜ'ye basan ya da seçim yapmayan oyuncu yeni maça dahil edilmez,
cezası yoktur; koltuğu gerçek oyuncu ya da bot doldurur."""
import asyncio

from app.api import game
from tests.test_multiplayer_matchmaking import _isolated_store, _join, _reset_runtime


def _finished_quick_table(tmp_path, monkeypatch):
    _reset_runtime()
    store = _isolated_store(tmp_path)
    monkeypatch.setattr(game, 'STORE', store)
    monkeypatch.setattr(game, '_persist_runtime', lambda force=False: None)
    rows = [asyncio.run(game.quick_room(_join(store, f'p{i}'))) for i in range(1, 5)]
    rid = rows[-1]['room_id']
    r = game.ROOMS[rid]
    assert r.state.started
    r.intro_until_ms = 0
    r.state.phase = 'finished'
    r.state.match_finished = True
    m = game.ROOM_META[rid]
    seat = {pid: s for s, pid in m['player_ids'].items()}
    for s in m['player_ids']:
        m['connected'][s] = True
    return store, rid, m, seat


def _act(rid, m, seat, kind, rq):
    return asyncio.run(game._execute_action(rid, game.ActionIn(seat=seat, kind=kind, reconnect_token=m['seat_tokens'][seat], request_id=rq)))


def test_menu_player_not_pulled_into_rematch(tmp_path, monkeypatch):
    store, rid, m, seat = _finished_quick_table(tmp_path, monkeypatch)
    r = game.ROOMS[rid]
    out = _act(rid, m, seat['p1'], 'rematch', 'r1')
    assert out['ok'] is True
    assert r.state.phase == 'waiting' and not r.state.started          # herkesle hemen başlamadı
    assert m['rematch_pending'] == {seat['p2'], seat['p3'], seat['p4']}

    # p2 MENÜ'ye bastı: cezasız çıkar, koltuğu boşalır
    chips_before = store.get('p2')['chips']
    left = asyncio.run(game.leave_room(rid, game.LeaveIn(seat=seat['p2'], reconnect_token=m['seat_tokens'][seat['p2']])))
    assert left['ok'] is True and left['code'] == 'left_free'
    assert seat['p2'] not in m['player_ids']
    assert store.get('p2')['chips'] == chips_before

    # p3 de TEKRAR OYNA dedi: kalır
    j = _act(rid, m, seat['p3'], 'rematch', 'r3')
    assert j['ok'] is True and j['code'] == 'rematch_joined'
    assert seat['p3'] not in m['rematch_pending']

    # p4 hiçbir şey seçmedi. Doldurma zamanı gelince alınmaz, masa bot ile başlar.
    m['quick_fill_at'] = game._now() - 1
    asyncio.run(game._quick_fill_after_delay(rid))
    assert r.state.started and r.state.phase != 'waiting'
    humans = set(m['player_ids'].values())
    assert humans == {'p1', 'p3'}
    assert not r.state.player(seat['p2']).user_id.startswith('p')
    assert not r.state.player(seat['p4']).user_id.startswith('p')


def test_new_real_player_can_take_freed_seat(tmp_path, monkeypatch):
    store, rid, m, seat = _finished_quick_table(tmp_path, monkeypatch)
    _act(rid, m, seat['p1'], 'rematch', 'r1')
    asyncio.run(game.leave_room(rid, game.LeaveIn(seat=seat['p2'], reconnect_token=m['seat_tokens'][seat['p2']])))
    newcomer = asyncio.run(game.quick_room(_join(store, 'p9')))
    assert newcomer['room_id'] == rid                                  # boşalan koltuğa yeni gerçek oyuncu
    assert 'p9' in m['player_ids'].values() and 'p2' not in m['player_ids'].values()


def test_menu_after_finish_never_charges_or_rejoins(tmp_path, monkeypatch):
    store, rid, m, seat = _finished_quick_table(tmp_path, monkeypatch)
    chips_before = store.get('p4')['chips']
    left = asyncio.run(game.leave_room(rid, game.LeaveIn(seat=seat['p4'], reconnect_token=m['seat_tokens'][seat['p4']])))
    assert left['ok'] is True
    # Diğerleri sonra TEKRAR OYNA derse p4 masada değildir.
    _act(rid, m, seat['p1'], 'rematch', 'r1')
    assert 'p4' not in m['player_ids'].values()
    assert store.get('p4')['chips'] == chips_before


def _leave(rid, seat, token):
    return asyncio.run(game.leave_room(rid, game.LeaveIn(seat=seat, reconnect_token=token)))


def test_leave_never_traps_a_player_whose_seat_is_gone(tmp_path, monkeypatch):
    """Sahip bildirimi 30.12.2026: süre dolunca koltuğu boşalan oyuncu "Masa
    oturumu yenilendi" hatasıyla bekleme odasında kilitli kalıyordu."""
    import pytest
    from fastapi import HTTPException
    store, rid, m, seat = _finished_quick_table(tmp_path, monkeypatch)
    old = dict(m['seat_tokens'])
    assert _leave(rid, seat['p2'], old[seat['p2']])['code'] == 'left_free'
    assert _leave(rid, seat['p2'], old[seat['p2']]) == {'ok': True, 'code': 'already_left'}   # cevap yolda kayboldu, ikinci dokunuş

    _act(rid, m, seat['p1'], 'rematch', 'r1')
    game._drop_undecided(rid)
    assert _leave(rid, seat['p3'], old[seat['p3']])['code'] == 'already_left'

    # Yerine başkası oturduysa ona dokunulmaz.
    chips = store.get('p3')['chips']
    m['player_ids'][seat['p3']] = 'yeni'; m['seat_tokens'][seat['p3']] = 'yeni-anahtar'
    assert _leave(rid, seat['p3'], old[seat['p3']])['code'] == 'already_left'
    assert m['player_ids'][seat['p3']] == 'yeni' and m['seat_tokens'][seat['p3']] == 'yeni-anahtar'
    assert store.get('p3')['chips'] == chips
    with pytest.raises(HTTPException):
        _leave(rid, seat['p3'], 'uydurma')
    with pytest.raises(HTTPException):
        _leave('yok-boyle-oda', 0, 'uydurma')

    # Oda bu arada kapandıysa da çıkış takılmaz.
    game.ROOMS.pop(rid); game.ROOM_META.pop(rid)
    assert _leave(rid, seat['p3'], old[seat['p3']])['code'] == 'already_left'
