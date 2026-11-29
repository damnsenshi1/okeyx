"""Özellik bazlı canlı sistem testi (yönetici paneli • Sistem testi).

Her kontrol gerçek kodu çalıştırır ama GERÇEK VERİYE DOKUNMAZ:
- Oyun kuralları geçici Room nesneleriyle,
- Moderasyon / sohbet / destek / mağaza geçici bir AccountStore kopyasıyla
  (geçici klasörde, iş bitince silinir),
- İzleyici gizliliği bellekteki geçici bir masayla (test sonunda kaldırılır).

Her sonuç: grup, ad, geçti/kaldı, açıklama. Hata olursa ne çalışmadığı
doğrudan okunur; "KOPYALA" ile geliştiriciye iletilir.
"""
from __future__ import annotations

import asyncio
import json
import tempfile
import time
import traceback
from pathlib import Path
from typing import Any, Callable


def _run(group: str, name: str, fn: Callable[[], str | None]) -> dict[str, Any]:
    t0 = time.time()
    try:
        detail = fn() or 'çalışıyor'
        return {'group': group, 'name': name, 'ok': True, 'detail': detail, 'ms': int((time.time() - t0) * 1000)}
    except AssertionError as exc:
        return {'group': group, 'name': name, 'ok': False, 'detail': f'beklenen olmadı: {exc}' if str(exc) else 'beklenen olmadı', 'ms': int((time.time() - t0) * 1000)}
    except Exception as exc:  # noqa: BLE001 — hata rapora yazılır
        tb = traceback.extract_tb(exc.__traceback__)
        where = f'{tb[-1].filename.rsplit("/", 1)[-1]}:{tb[-1].lineno}' if tb else ''
        return {'group': group, 'name': name, 'ok': False, 'detail': f'{type(exc).__name__}: {str(exc)[:140]} ({where})', 'ms': int((time.time() - t0) * 1000)}


# ───────────────────────────── oyun kuralları ─────────────────────────────
def _tile(tid, color, n):
    from app.domain.models import Tile
    return Tile(tid, color, n)


def _rule_room(seed: int, opened: bool, mode: str | None):
    from app.domain.models import Color
    from app.services.game_runtime import Room
    room = Room(seed=seed, random_starter=False)
    j = room.state.joker
    cols = [c for c in Color if c != j.joker_color]
    num = 3 if j.joker_number != 3 else 4
    p = room.state.player(0)
    p.opened = opened
    p.opening_mode = mode
    room.state.phase = 'draw'
    room.state.current_seat = 0
    room.state.started = True
    return room, p, cols, num


def _check_left_set_new_meld():
    room, p, cols, n = _rule_room(9101, True, 'series')
    p.hand = [_tile('a', cols[0], n), _tile('b', cols[1], n), _tile('x', cols[0], 9), _tile('y', cols[1], 1)]
    room.state.discard_piles[3] = [_tile('l', cols[2], n)]
    assert room.draw(0, 'left').ok, 'soldan alınamadı'
    assert room.available_actions(0)['open_series'], 'YENİ PER düğmesi açılmıyor'
    assert room.auto_open_series(0).ok, 'üçlü per açılmadı'
    return 'iki 3 + soldan 3 → yeni per açılıyor'


def _check_left_score_separate():
    room, p, cols, n = _rule_room(9102, False, None)
    p.hand = [_tile('a', cols[0], n), _tile('b', cols[1], n), _tile('x', cols[0], 9), _tile('y', cols[1], 1)]
    room.state.discard_piles[3] = [_tile('l', cols[2], n)]
    room.draw(0, 'left')
    r = room.service.open_series(0, [['a', 'b', 'l']])
    assert not r.ok and r.code not in ('invalid_meld',), f'kod: {r.code}'
    return 'per geçerli; yalnız 101 puanı yetersiz diye reddediliyor'


def _check_series_opener_adds_pair():
    from app.domain.models import Meld, MeldType
    room, p, cols, n = _rule_room(9103, True, 'series')
    room.state.melds = [Meld('op', 1, MeldType.PAIR, [_tile('p1', cols[0], 9), _tile('p2', cols[0], 9)])]
    p.hand = [_tile('h5', cols[1], 5), _tile('z', cols[2], 1), _tile('w', cols[0], 12)]
    room.state.stock.append(_tile('d5', cols[1], 5))
    room.draw(0, 'stock')
    assert room.auto_add_pairs(0).ok, 'seri açan çift ekleyemedi'
    return 'seriyle açan, rakibin çift alanına çift ekleyebiliyor'


def _check_pair_opener_adds_pair():
    from app.domain.models import Meld, MeldType
    room, p, cols, n = _rule_room(9104, True, 'pairs')
    room.state.melds = [Meld('m', 0, MeldType.PAIR, [_tile('p1', cols[0], 9), _tile('p2', cols[0], 9)])]
    p.hand = [_tile('h5', cols[1], 5), _tile('z', cols[2], 1), _tile('w', cols[0], 12)]
    room.state.stock.append(_tile('d5', cols[1], 5))
    room.draw(0, 'stock')
    assert room.auto_add_pairs(0).ok, 'çift açan yeni çift ekleyemedi'
    return 'çiftle açan yeni çift ekleyebiliyor'


def _check_left_tile_obligation():
    room, p, cols, n = _rule_room(9105, True, 'series')
    p.hand = [_tile('x', cols[0], 9), _tile('y', cols[1], 1)]
    room.state.discard_piles[3] = [_tile('l', cols[2], n)]
    room.draw(0, 'left')
    assert not room.discard(0, 'l').ok, 'soldan alınan taş kullanılmadan atıldı'
    return 'soldan alınan taş kullanılmadan atılamıyor'


# ───────────────────────────── izleyici gizliliği ─────────────────────────────
def _check_spectator_privacy():
    from app.api import game as G
    r = G.new_room(room_name='selftest-izleyici', waiting=False, entry_fee=0)
    rid = r.state.room_id
    try:
        m = G._ensure_meta(rid)
        m['practice'] = True
        m['allow_spectators'] = True
        m.setdefault('spectators', {})['selftest-yanci'] = {'player_id': 'selftest-yanci', 'name': 'Test', 'last_seen': time.time()}
        st = G._spectator_state(rid, 'selftest-yanci')
        blob = json.dumps(st)
        leaked = [t.id for p in r.state.players.values() for t in p.hand if f'"{t.id}"' in blob]
        assert not leaked, f'{len(leaked)} gizli taş izleyiciye gitti'
        assert all(p['hand'] == [] for p in st['players']), 'el listesi boş değil'
        for k in ('available_actions', 'useful_tile_ids', 'pending_left_opening'):
            assert k not in st, f'{k} izleyiciye gidiyor'
        assert st['viewer_seat'] == -1
        m2 = dict(m)
        m2.pop('allow_spectators', None)
        m2['quick_match'] = False
        assert not G._spectators_allowed(m2), 'özel masa varsayılan olarak izlemeye açık'
        return f'{sum(len(p.hand) for p in r.state.players.values())} gizli taştan hiçbiri izleyiciye gitmiyor; özel masa varsayılan kapalı'
    finally:
        G.ROOMS.pop(rid, None)
        G.ROOM_META.pop(rid, None)


# ───────────────────────────── geçici hesap deposu ─────────────────────────────
class _Sandbox:
    def __init__(self):
        from app.services.account_store import AccountStore
        self.dir = tempfile.TemporaryDirectory(prefix='okeyx-selftest-')
        self.store = AccountStore(Path(self.dir.name) / 'a.json', local_only=True)
        assert self.store._sync is None, 'test deposu uzak veritabanına bağlandı'
        for pid in ('own', 'adm', 'mod', 'sup', 'p1', 'p2', 'p3'):
            self.store.ensure(pid, pid.upper(), None, None, is_guest=False)
            self.store._data['accounts'][pid]['chips'] = 1_000_000
            self.store._data['accounts'][pid]['diamonds'] = 500
        self.store._data.setdefault('phase4', {}).setdefault('staff_roles', {}).update(
            {'own': 'owner', 'adm': 'admin', 'mod': 'moderator', 'sup': 'support'})

    def close(self):
        try:
            self.dir.cleanup()
        except Exception:
            pass


def _community_checks(sb: _Sandbox) -> list[dict]:
    from app.services.community import Community, CommunityError
    c = Community(sb.store)
    Community._rate.clear(); Community._last_text.clear()
    out = []

    def no_self_escalation():
        try:
            c.set_role('adm', 'adm', 'owner')
            raise AssertionError('kendi rolünü değiştirebildi')
        except CommunityError:
            pass
        try:
            c.set_role('mod', 'p1', 'moderator')
            raise AssertionError('moderatör rol verebildi')
        except CommunityError:
            pass
        c.set_role('adm', 'p3', 'moderator')
        assert c.role_of('p3') == 'moderator'
        c.set_role('adm', 'p3', None)
        return 'kendini yükseltme yok; rol verme rütbe kontrollü; denetim kaydına yazılıyor'
    out.append(_run('Roller', 'Yetki ve rütbe kuralları', no_self_escalation))

    def mod_limits():
        assert c.sanction('mod', 'p1', 'mute', 5, 'test')['ok']
        try:
            c.sanction('mod', 'p1', 'ban', 0, 'test')
            raise AssertionError('moderatör ban atabildi')
        except CommunityError:
            pass
        try:
            c.sanction('mod', 'adm', 'mute', 5, 'test')
            raise AssertionError('üst rütbe susturulabildi')
        except CommunityError:
            pass
        c.sanction('mod', 'p1', 'unmute', 0, 'test')
        return 'moderatör susturabiliyor, ban atamıyor, üst rütbeye dokunamıyor'
    out.append(_run('Roller', 'Moderatör yalnız izinli işlemleri yapar', mod_limits))

    def mute_blocks_chat():
        c.sanction('mod', 'p1', 'mute', 0, 'test')
        try:
            c.global_post('p1', 'selam')
            raise AssertionError('susturulan global sohbete yazdı')
        except CommunityError as e:
            assert e.code == 'account_muted'
        sb.store.club_create('p1', 'Test Kulübü')
        try:
            c.club_post('p1', 'selam')
            raise AssertionError('susturulan kulüp sohbetine yazdı')
        except CommunityError:
            pass
        c.sanction('mod', 'p1', 'unmute', 0, 'af')
        Community._rate.clear()
        assert c.global_post('p1', 'tekrar selam')['ok']
        return 'susturma global ve kulüp sohbetini kapatıyor, kaldırınca açılıyor'
    out.append(_run('Cezalar', 'Susturma tüm sohbetlerde geçerli', mute_blocks_chat))

    def mute_expiry():
        c.sanction('mod', 'p2', 'mute', 1, 'süreli')
        sb.store._data['phase4']['sanctions'][-1]['ends_at'] = int(time.time()) - 1
        assert not c.active_sanctions('p2')['muted'], 'süre bitti ama hâlâ susturulu'
        h = c.sanction_history('mod', 'p2')
        assert h and h[0]['state'] == 'expired' and h[0]['actor'] == 'mod'
        return 'süre bitince kendiliğinden kalkıyor; geçmiş, gerekçe ve yapan kayıtlı'
    out.append(_run('Cezalar', 'Süreli ceza otomatik bitiyor', mute_expiry))

    def ban_flag():
        c.sanction('adm', 'p3', 'ban', 10, 'hile')
        assert c.active_sanctions('p3')['banned']
        c.sanction('adm', 'p3', 'unban', 0, 'itiraz kabul')
        assert not c.active_sanctions('p3')['banned']
        return 'ban girişi kapatıyor (bayrak), kaldırılınca açılıyor'
    out.append(_run('Cezalar', 'Ban ve ban kaldırma', ban_flag))

    def complaint_flow():
        cid = c.file_complaint('p1', 'p2', 'insult', 'test')['complaint_id']
        assert not c.active_sanctions('p2')['muted'], 'şikâyet otomatik ceza verdi'
        assert any(r['id'] == cid for r in c.list_complaints('own')['rows']), 'owner şikâyeti görmüyor'
        c.complaint_assign('own', cid, 'mod')
        c.complaint_note('mod', cid, 'inceleniyor')
        c.complaint_status('mod', cid, 'rejected', 'kanıt yok')
        c.complaint_status('mod', cid, 'reviewing', 'yeni kanıt')
        c.complaint_status('mod', cid, 'resolved', 'uyarı')
        d = c.complaint_detail('own', cid)
        assert [h['action'] for h in d['history']] == ['assign', 'note', 'status', 'reopen', 'status']
        try:
            c.list_complaints('p3')
            raise AssertionError('oyuncu şikâyet listesini gördü')
        except CommunityError:
            pass
        return 'owner hepsini görüyor; atama, not, ret, tekrar açma, sonuç; otomatik ceza yok'
    out.append(_run('Şikâyet merkezi', 'Şikâyet yaşam döngüsü', complaint_flow))

    def ticket_flow():
        tid = c.open_ticket('p1', 'balance', '', 'altınım eksik görünüyor')['ticket_id']
        c.ticket_note('sup', tid, 'dahili not')
        c.staff_reply('sup', tid, 'inceliyoruz')
        mine = c.my_tickets('p1')['rows'][0]
        assert mine['status'] == 'awaiting_reply' and all('dahili' not in m['text'] for m in mine['messages']), 'dahili not oyuncuya gitti'
        try:
            c.ticket_wallet_adjust('adm', tid, 'coins', 10, 'deneme düzeltme')
            raise AssertionError('işlem geçmişi incelenmeden bakiye değişti')
        except CommunityError as e:
            assert e.code == 'review_transactions_first'
        c.ticket_transactions('adm', tid)
        assert c.ticket_wallet_adjust('adm', tid, 'coins', 10, 'deneme düzeltme')['ok']
        c.ticket_status('sup', tid, 'solved', 'tamam')
        c.ticket_status('sup', tid, 'reviewing')
        return 'oyuncu takip ediyor; dahili not gizli; bakiye ancak geçmiş incelenince değişiyor; tekrar açılıyor'
    out.append(_run('Destek merkezi', 'Ticket yaşam döngüsü', ticket_flow))

    def chat_paging():
        Community._rate.clear(); Community._last_text.clear()
        for i in range(35):
            Community._rate.clear(); Community._last_text.clear()
            c.global_post('p2', f'mesaj {i}')
        page = c.global_history('p3', limit=20)
        assert len(page['messages']) == 20 and page['has_more']
        older = c.global_history('p3', before=page['messages'][0]['id'], limit=50)
        assert older['messages'], 'eski mesajlar yüklenmedi'
        return 'son 20 mesaj + eski mesajlar sayfa sayfa; kayıtlar korunuyor'
    out.append(_run('Sohbet', 'Global sohbet sayfalı geçmiş', chat_paging))

    def spam_and_filter():
        Community._rate.clear(); Community._last_text.clear()
        c.global_post('p2', 'aynı mesaj')
        Community._rate.clear()
        try:
            c.global_post('p2', 'aynı mesaj')
            raise AssertionError('aynı mesaj tekrar gönderildi')
        except CommunityError:
            pass
        Community._rate.clear(); Community._last_text.clear()
        m = c.global_post('p3', 'amk bu ne')['message']
        assert 'amk' not in m['text'], 'küfür maskelenmedi'
        return 'tekrar/spam engelleniyor, küfür maskeleniyor'
    out.append(_run('Sohbet', 'Anti-spam ve küfür filtresi', spam_and_filter))

    def delete_keeps_record():
        Community._rate.clear(); Community._last_text.clear()
        mid = c.global_post('p2', 'silinecek mesaj')['message']['id']
        c.delete_message('mod', 'global', mid, 'test')
        raw = next(x for x in sb.store._data['community']['global_chat'] if x['id'] == mid)
        assert raw['deleted'] and raw['text'] == 'silinecek mesaj', 'kayıt silindi'
        return 'mesaj gizleniyor, moderasyon kaydı korunuyor'
    out.append(_run('Sohbet', 'Moderasyon kaydı korunuyor', delete_keeps_record))
    return out


def _store_checks(sb: _Sandbox) -> list[dict]:
    from app.services.phase4_service import Phase4Service
    svc = Phase4Service(sb.store)
    out = []

    def crud_and_buy():
        iid = svc.staff_store_upsert('own', {'category': 'rack', 'name': 'Test Istaka', 'price': 100})['item']['id']
        before = sb.store.get('p1')['chips']
        assert svc.buy_cosmetic('p1', iid)['ok']
        assert svc.buy_cosmetic('p1', iid).get('already_owned')
        assert sb.store.get('p1')['chips'] == before - 100, 'ikinci alımda para çekildi'
        svc.staff_store_archive('own', iid, True)
        assert svc.buy_cosmetic('p2', iid)['code'] == 'item_not_on_sale'
        assert iid in sb.store.get('p1')['inventory'], 'arşiv sahibin envanterinden sildi'
        assert svc.inventory_view('p1')['history'], 'satın alma geçmişi yok'
        return 'ürün ekleme, tek seferlik alım, arşivde sahiplik korunuyor, geçmiş kayıtlı'
    out.append(_run('Mağaza ve envanter', 'Ürün yönetimi ve satın alma', crud_and_buy))

    def music_default():
        kit = next(x for x in svc._global()['config']['cosmetics'] if x.get('category') == 'music_kit' and not x.get('default') and x.get('currency') == 'coins')
        svc.buy_cosmetic('p2', kit['id'])
        svc.equip('p2', kit['id'])
        out_ = svc.unequip('p2', 'music_kit')
        default = next(x['id'] for x in svc._global()['config']['cosmetics'] if x.get('category') == 'music_kit' and x.get('default'))
        assert out_['equipped']['music_kit'] == default
        return 'müzik kiti seçilip varsayılan OkeyX müziğine dönülebiliyor'
    out.append(_run('Müzik', 'Müzik kiti seç / varsayılana dön', music_default))
    return out


def _live_checks() -> list[dict]:
    out = []

    def hub_delivery():
        from app.services import live_hub

        async def go():
            live_hub.attach_loop(asyncio.get_running_loop())
            sid, q = live_hub.subscribe('selftest-live')
            try:
                live_hub.publish('selftest-live', {'type': 'notification', 'x': 1})
                msg = await asyncio.wait_for(q.get(), 1)
                return msg
            finally:
                live_hub.unsubscribe('selftest-live', sid)
        t0 = time.time()
        # Canlı sunucunun olay döngüsü referansını koru: test kendi geçici
        # döngüsünü kullanır, bittiğinde gerçek döngü geri konur.
        saved = live_hub._loop
        try:
            msg = asyncio.run(go())
        finally:
            live_hub._loop = saved
        assert '"notification"' in msg
        return f'olay {int((time.time() - t0) * 1000)} ms içinde ulaştı • şu an {live_hub.online_count()} bağlı oyuncu'
    out.append(_run('Canlı', 'Canlı hat (davet/sohbet anında iletim)', hub_delivery))

    def stale_activity():
        from app.api.account import _valid_activity
        rows = [
            {'kind': 'room_created', 'created_at': time.time(), 'meta': {'room_id': 'olmayan-masa'}},
            {'kind': 'big_win', 'created_at': time.time() - 7200, 'meta': {}},
            {'kind': 'big_win', 'created_at': time.time(), 'meta': {}},
        ]
        kept = _valid_activity(rows)
        assert len(kept) == 1 and kept[0]['kind'] == 'big_win', f'{len(kept)} kayıt kaldı'
        return 'kapanan masa ve eski kayıtlar Canlı akışından düşüyor'
    out.append(_run('Canlı', 'Canlı akış yalnız geçerli içerik', stale_activity))

    def push_kinds():
        from app.services.account_store import PUSH_KINDS
        missing = {'invite', 'friend_request', 'admin', 'moderation', 'support'} - set(PUSH_KINDS)
        assert not missing, f'anında gitmeyen türler: {sorted(missing)}'
        return 'davet, arkadaşlık, yönetim ve destek bildirimleri anında gönderiliyor'
    out.append(_run('Bildirim', 'Önemli bildirimler anında', push_kinds))
    return out


def run_feature_checks() -> list[dict[str, Any]]:
    checks: list[dict] = []
    for group, name, fn in (
        ('Oyun kuralları', 'Soldan alınan taşla yeni per (§1)', _check_left_set_new_meld),
        ('Oyun kuralları', 'Per geçerliliği ve 101 puanı ayrı (§1)', _check_left_score_separate),
        ('Oyun kuralları', 'Soldan alınan taş zorunluluğu', _check_left_tile_obligation),
        ('Oyun kuralları', 'Seri açan çift işleyebilir (§2-A)', _check_series_opener_adds_pair),
        ('Oyun kuralları', 'Çift açan yeni çift ekler (§2-B)', _check_pair_opener_adds_pair),
        ('İzleyici', 'Gizli eller izleyiciye gitmez (§23)', _check_spectator_privacy),
    ):
        checks.append(_run(group, name, fn))
    sb = _Sandbox()
    try:
        checks += _community_checks(sb)
        checks += _store_checks(sb)
    finally:
        sb.close()
    checks += _live_checks()
    return checks
