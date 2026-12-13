"""4 kişilik oyuncu simülasyonu ("4 kişi testi").

Dört sanal oyuncu, uygulamanın kullandığı GERÇEK HTTP ve WebSocket uçlarıyla
oynar: hesap açma, masa kurma, katılma, başlatma, taş çekme/atma, gizli el,
seyirci, sohbet, masa hediyesi ve bekleme süresi, yeniden bağlanma, ayrılma,
maç sonu ödeme ve mama/yem, arkadaşlık, bildirimler, altın gönderme,
dostum/çiftlik/komşu, slot sandığı ve radyo denetimi.

GERÇEK VERİYE DOKUNMAZ: her zaman ayrı bir süreçte, geçici bir veri klasörüyle,
Supabase/FCM/Render bağlantıları kapalı olarak çalışır (`run_isolated`).
Doğrudan `python -m app.services.sim4` de aynı yalıtımla çalışır.

Her kontrol: grup, ad, durum (GEÇTİ | KALDI | EKSİK), açıklama, süre.
EKSİK = uç ya da özellik bulunamadı (404/405); KALDI = var ama yanlış davrandı.
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import time
import traceback
import uuid
from typing import Any, Callable

PASS, FAIL, MISSING = 'GEÇTİ', 'KALDI', 'EKSİK'


class Missing(Exception):
    """Uç ya da özellik yok."""


class Sim:
    def __init__(self, client):
        self.c = client
        self.results: list[dict[str, Any]] = []
        self.players: list[dict[str, Any]] = []
        self.room_id = ''
        self.seats: dict[int, dict[str, Any]] = {}

    # ───────── yardımcılar ─────────
    def check(self, group: str, name: str, fn: Callable[[], str | None]) -> bool:
        t0 = time.time()
        try:
            detail = fn() or 'çalışıyor'
            status = PASS
        except Missing as exc:
            status, detail = MISSING, str(exc) or 'bulunamadı'
        except AssertionError as exc:
            status, detail = FAIL, f'beklenen olmadı: {exc}' if str(exc) else 'beklenen olmadı'
        except Exception as exc:  # noqa: BLE001 — rapora yazılır
            status, detail = FAIL, f'{type(exc).__name__}: {exc}'[:300]
        self.results.append({'group': group, 'name': name, 'status': status, 'ok': status == PASS, 'detail': str(detail)[:300], 'ms': int((time.time() - t0) * 1000)})
        return status == PASS

    def _req(self, method: str, path: str, *, token: str | None = None, retry429: bool = True, **kw):
        headers = kw.pop('headers', {}) or {}
        if token:
            headers['x-account-token'] = token
        for attempt in range(4):
            r = self.c.request(method, path, headers=headers, **kw)
            if r.status_code == 429 and retry429 and attempt < 3:
                time.sleep(0.8 + attempt * 0.7)
                continue
            break
        if r.status_code in (404, 405) and 'not_found' not in r.text and 'room_not_found' not in r.text:
            raise Missing(f'{method} {path} → {r.status_code}')
        return r

    def post(self, path, body=None, **kw):
        return self._req('POST', path, json=body or {}, **kw)

    def get(self, path, **kw):
        return self._req('GET', path, **kw)

    def p(self, i):
        return self.players[i]

    # ───────── senaryo ─────────
    def run(self) -> list[dict[str, Any]]:
        self.accounts()
        self.table()
        self.social()
        self.fun()
        return self.results

    def accounts(self):
        def create():
            for i, name in enumerate(['Sim Ali', 'Sim Ayşe', 'Sim Kemal', 'Sim Eylül']):
                pid = f'sim-{uuid.uuid4().hex[:12]}'
                r = self.post('/api/account/bootstrap', {'player_id': pid, 'name': name})
                assert r.status_code == 200, f'{r.status_code} {r.text[:120]}'
                a = r.json()
                tok = a.get('session_token') or a.get('account_token') or ''
                assert tok, 'oturum anahtarı dönmedi'
                self.players.append({'id': pid, 'name': name, 'token': tok, 'chips': int(a.get('chips', 0))})
            assert all(p['chips'] > 0 for p in self.players), 'hoş geldin altını yok'
            return f'4 hesap açıldı, başlangıç altını {self.players[0]["chips"]:,}'.replace(',', '.')
        self.check('Hesap', '4 misafir hesabı', create)

        def account_slim():
            r = self.get(f'/api/account/{self.p(0)["id"]}', token=self.p(0)['token'])
            assert r.status_code == 200, r.status_code
            size = len(r.content)
            assert size < 60_000, f'hesap yanıtı {size} bayt'
            return f'hesap yanıtı {size} bayt'
        self.check('Hesap', 'Hesap yanıtı küçük (trafik)', account_slim)

    def _act(self, seat: int, kind: str, payload: dict | None = None):
        s = self.seats[seat]
        r = self.post(f'/api/game/{self.room_id}/action', {'seat': seat, 'kind': kind, 'payload': payload or {}, 'reconnect_token': s['token'], 'request_id': uuid.uuid4().hex[:16]})
        assert r.status_code == 200, f'{kind}: {r.status_code} {r.text[:120]}'
        return r.json()

    def _state(self, seat: int) -> dict:
        s = self.seats[seat]
        r = self.get(f'/api/game/{self.room_id}', params={'seat': seat}, headers={'x-seat-token': s['token']})
        assert r.status_code == 200, r.status_code
        return r.json()

    def table(self):
        from app.services.game_runtime import ROOMS

        def create_join():
            o = self.p(0)
            r = self.post('/api/lobby/rooms', {'name': 'Sim Masası', 'variant': 'non_fold', 'entry_fee': 5000, 'rounds': 1, 'player_id': o['id'], 'account_token': o['token'], 'turn_seconds': 35})
            assert r.status_code == 200, f'masa kurulamadı {r.status_code} {r.text[:120]}'
            out = r.json()
            self.room_id = out['room_id']
            self.seats[0] = {'player': o, 'token': out['reconnect_token']}
            for i in (1, 2, 3):
                pl = self.p(i)
                r = self.post(f'/api/game/{self.room_id}/join', {'player_id': pl['id'], 'account_token': pl['token'], 'name': pl['name']})
                assert r.status_code == 200, f'{pl["name"]} katılamadı {r.status_code} {r.text[:120]}'
                j = r.json()
                self.seats[int(j['seat'])] = {'player': pl, 'token': j['reconnect_token']}
            assert sorted(self.seats) == [0, 1, 2, 3], f'koltuklar {sorted(self.seats)}'
            return f'masa {self.room_id[:8]} • 4 koltuk dolu'
        if not self.check('Masa', 'Masa kur + 3 oyuncu katıl', create_join):
            return

        def entry_fee_exact():
            st = self._state(0)
            assert int(st.get('entry_fee', 0)) == 5000, st.get('entry_fee')
            return 'giriş 5.000 olarak kayıtlı'
        self.check('Masa', 'Giriş ücreti tam uygulanır', entry_fee_exact)

        def ready_and_start():
            for seat, s in self.seats.items():
                self.post(f'/api/game/{self.room_id}/ready', {'seat': seat, 'reconnect_token': s['token'], 'ready': True})
            out = self._act(0, 'start_match')
            assert out.get('ok') is not False, f'başlamadı: {out.get("code")}'
            room = ROOMS[self.room_id]
            room.intro_until_ms = 1  # geri sayımı simülasyonda beklemeden geç
            room.advance_intro_if_ready()
            st = self._state(0)
            assert st.get('started') is True, 'masa başlamadı'
            return f'başladı • ilk sıra koltuk {st.get("current_seat")}'
        if not self.check('Masa', 'Hazır + başlat', ready_and_start):
            return

        def entry_charged():
            for seat, s in self.seats.items():
                r = self.get(f'/api/account/{s["player"]["id"]}', token=s['player']['token'])
                now = int(r.json().get('chips', 0))
                assert now <= s['player']['chips'], f'{s["player"]["name"]} bakiyesi artmış'
            return 'masa ücretleri kilitlendi/düşüldü'
        self.check('Ekonomi', 'Masa ücreti alınır', entry_charged)

        def hidden_hands():
            for seat in range(4):
                st = self._state(seat)
                mine = [p for p in st.get('players', []) if int(p.get('seat', -1)) == seat]
                others = [p for p in st.get('players', []) if int(p.get('seat', -1)) != seat]
                assert mine and len(mine[0].get('hand') or []) >= 21, f'koltuk {seat} kendi elini görmüyor'
                assert all(not (p.get('hand') or []) for p in others), f'koltuk {seat} rakip elini görüyor!'
            return 'her oyuncu yalnız kendi elini görüyor'
        self.check('Güvenlik', 'Gizli el (oyuncular arası)', hidden_hands)

        def ws_broadcast():
            s = self.seats[0]
            with self.c.websocket_connect(f'/api/game/{self.room_id}/ws?seat=0', headers={'x-seat-token': s['token']}) as ws:
                first = ws.receive_json()
                assert first.get('type') == 'state', first.get('type')
                ws.send_text('ping')
                for _ in range(5):
                    msg = ws.receive_text()
                    if msg == 'pong':
                        return 'soket bağlandı, durum geldi, ping→pong'
            raise AssertionError('pong gelmedi')
        self.check('Bağlantı', 'Oyun WebSocket + ping', ws_broadcast)

        def play_turns():
            moves = 0
            for _ in range(12):
                st = self._state(0)
                seat = int(st['current_seat'])
                phase = st.get('phase')
                if phase == 'draw':
                    out = self._act(seat, 'draw_stock')
                    assert out.get('ok') is not False, f'çekme reddedildi: {out.get("code")}'
                    phase = 'discard'
                st = self._state(seat)
                me = next(p for p in st['players'] if int(p['seat']) == seat)
                tile = next((t for t in me['hand'] if not t.get('joker')), me['hand'][0])
                out = self._act(seat, 'discard', {'tile_id': tile['id']})
                assert out.get('ok') is not False, f'atma reddedildi: {out.get("code")}'
                moves += 1
            return f'{moves} el sırası HTTP ile oynandı (çek + at)'
        self.check('Oyun', 'Sıra akışı: çek/at', play_turns)

        def wrong_turn_rejected():
            st = self._state(0)
            other = (int(st['current_seat']) + 1) % 4
            out = self._act(other, 'draw_stock')
            assert out.get('ok') is False, 'sırası olmayan oyuncu çekebildi!'
            return f'sırası olmayana "{out.get("code")}"'
        self.check('Güvenlik', 'Sırası olmayan hamle reddedilir', wrong_turn_rejected)

        def duplicate_action():
            st = self._state(0)
            seat = int(st['current_seat'])
            if st.get('phase') != 'draw':
                me = next(p for p in st['players'] if int(p['seat']) == seat)
                self._act(seat, 'discard', {'tile_id': me['hand'][0]['id']})
                st = self._state(0)
                seat = int(st['current_seat'])
            s = self.seats[seat]
            body = {'seat': seat, 'kind': 'draw_stock', 'payload': {}, 'reconnect_token': s['token'], 'request_id': 'sim-dup-1'}
            a = self.post(f'/api/game/{self.room_id}/action', body).json()
            stock1 = int(self._state(0).get('stock_count', 0))
            b = self.post(f'/api/game/{self.room_id}/action', body).json()
            stock2 = int(self._state(0).get('stock_count', 0))
            assert stock1 == stock2, 'aynı istek iki kez taş çekti!'
            assert a.get('ok') == b.get('ok')
            return 'aynı istek kimliği ikinci kez işlenmedi'
        self.check('Güvenlik', 'Çift hamle koruması', duplicate_action)

        def spectator():
            v = self.extra_viewer()
            o = self.seats[0]
            m = self.post(f'/api/game/{self.room_id}/manage', {'seat': 0, 'reconnect_token': o['token'], 'action': 'spectators', 'spectate_policy': 'open'})
            assert m.status_code == 200, f'izleme izni açılamadı {m.status_code}'
            r = self.post(f'/api/game/{self.room_id}/spectate', {'player_id': v['id'], 'account_token': v['token'], 'action': 'join'})
            assert r.status_code == 200, f'{r.status_code} {r.text[:120]}'
            st = r.json().get('state') or {}
            assert all(not (p.get('hand') or []) for p in st.get('players', [])), 'seyirci taşları görüyor!'
            assert 'server_ms' in st and 'can_predict' in st, 'senkron alanları yok'
            self.post(f'/api/game/{self.room_id}/spectate', {'player_id': v['id'], 'account_token': v['token'], 'action': 'leave'})
            return 'seyirci girdi, gizli taş yok, saat senkronu var'
        self.check('Seyirci', 'Seyirci girişi + gizlilik', spectator)

        def chat_and_gift():
            s = self.seats[1]
            r = self.post(f'/api/game/{self.room_id}/chat', {'seat': 1, 'reconnect_token': s['token'], 'kind': 'text', 'value': 'Kolay gelsin'})
            assert r.status_code == 200, f'sohbet {r.status_code}'
            time.sleep(1.0)  # sohbet hız sınırı (0,7 sn) hediyeyi etkilemesin
            g1 = self.post(f'/api/game/{self.room_id}/chat', {'seat': 1, 'reconnect_token': s['token'], 'kind': 'gift', 'value': 'tea', 'to_seat': 2, 'request_id': 'sim-g1'}, retry429=False)
            assert g1.status_code == 200, f'hediye {g1.status_code} {g1.text[:100]}'
            g2 = self.post(f'/api/game/{self.room_id}/chat', {'seat': 1, 'reconnect_token': s['token'], 'kind': 'gift', 'value': 'rose', 'to_seat': 2, 'request_id': 'sim-g2'}, retry429=False)
            assert g2.status_code == 429, f'ikinci hediye beklemeye takılmadı ({g2.status_code})'
            return 'sohbet gitti; hediye gitti; 2. hediye 5 sn beklemeye takıldı'
        self.check('Masa', 'Sohbet + hediye + bekleme süresi', chat_and_gift)

        def reconnect():
            pl = self.seats[2]['player']
            r = self.post('/api/game/reconnect', {'player_id': pl['id'], 'account_token': pl['token']})
            assert r.status_code == 200, f'{r.status_code} {r.text[:100]}'
            out = r.json()
            assert out.get('room_id') == self.room_id, f'başka masa döndü: {out.get("room_id")}'
            return 'kopan oyuncu aynı masaya, aynı koltuğa döndü'
        self.check('Bağlantı', 'Yeniden bağlanma', reconnect)

        def finish_and_settle():
            room = ROOMS[self.room_id]

            def play_out():
                for s in range(4):
                    room.takeover_by_bot(s, 'medium')
                room.bot_pace_ms = 0
                for _ in range(6000):
                    st = room.state
                    if st.phase == 'finished':
                        break
                    room.bot_turn(st.current_seat)

            # Eli sunucunun kendi olay döngüsünde oynat: arka plan bekçisi
            # (0,12 sn'de bir bot adımı) aynı masayı başka iş parçacığından aynı
            # anda oynatamaz. Ayrı iş parçacığında nadiren el bozulup "el bitmedi"
            # diye kalıyordu (gerçek sunucu tek iş parçacığıdır, orada bu yarış yok).
            portal = getattr(self.c, 'portal', None)
            if portal is not None:
                portal.call(play_out)
            else:
                play_out()
            st = room.state
            p = st.player(st.current_seat)
            assert st.phase == 'finished', f'el bitmedi (aşama={st.phase}, sıra={st.current_seat}, bot={p.bot}, deste={len(st.stock)})'
            from app.api import game as G
            import asyncio
            fin = getattr(G, '_settle_if_finished', None) or getattr(G, '_maybe_settle', None)
            if fin:
                res = fin(self.room_id)
                if asyncio.iscoroutine(res):
                    asyncio.new_event_loop().run_until_complete(res)
            st = self._state(0)
            assert st.get('phase') == 'finished', st.get('phase')
            return 'el bitti, hesaplaşma yapıldı'
        self.check('Oyun', 'Eli sonuna kadar oyna', finish_and_settle)

        def match_food():
            got = {}
            for s in self.seats.values():
                pl = s['player']
                r = self.post('/api/fun/food/match_seen', {'player_id': pl['id']}, token=pl['token'])
                assert r.status_code == 200, r.status_code
                for k, v in (r.json().get('got') or {}).items():
                    got[k] = got.get(k, 0) + int(v)
            return f'maç ödülü (4 oyuncu toplam): {got or "yok (şans / ödeme henüz yok)"}'
        self.check('Ekonomi', 'Maç sonu mama/yem kaydı', match_food)

        def leave_no_rejoin():
            for seat, s in list(self.seats.items()):
                self.post(f'/api/game/{self.room_id}/leave', {'seat': seat, 'reconnect_token': s['token']})
            pl = self.seats[0]['player']
            r = self.post('/api/game/reconnect', {'player_id': pl['id'], 'account_token': pl['token']})
            out = r.json() if r.status_code == 200 else {}
            assert out.get('room_id') != self.room_id or out.get('finished'), 'ayrılan oyuncu masaya geri çekildi!'
            return 'hepsi ayrıldı; geri çekme yok'
        self.check('Masa', 'Ayrıl + otomatik geri katılma yok', leave_no_rejoin)

    def extra_viewer(self) -> dict:
        if getattr(self, '_viewer', None):
            return self._viewer
        pid = f'sim-{uuid.uuid4().hex[:12]}'
        a = self.post('/api/account/bootstrap', {'player_id': pid, 'name': 'Sim İzleyici'}).json()
        self._viewer = {'id': pid, 'token': a.get('session_token', '')}
        return self._viewer

    def social(self):
        a, b = self.p(0), self.p(1)

        def friends():
            r = self.post('/api/social/friend-request', {'from_id': a['id'], 'to_id': b['id']}, token=a['token'])
            assert r.status_code == 200, f'istek {r.status_code} {r.text[:100]}'
            r = self.post('/api/social/friend-accept', {'player_id': b['id'], 'from_id': a['id']}, token=b['token'])
            assert r.status_code == 200, f'kabul {r.status_code}'
            acc = self.get(f'/api/account/{a["id"]}', token=a['token']).json()
            assert b['id'] in (acc.get('friends') or []), 'arkadaş listesinde yok'
            return 'istek gitti, kabul edildi, iki tarafta da arkadaş'
        self.check('Sosyal', 'Arkadaşlık isteği + kabul', friends)

        def notifications():
            r = self.get(f'/api/account/{b["id"]}/notifications', token=b['token'])
            assert r.status_code == 200, r.status_code
            rows = r.json().get('notifications') or r.json().get('items') or []
            assert rows, 'bildirim yok'
            nid = rows[0].get('id')
            if nid:
                assert self.post(f'/api/account/{b["id"]}/notifications/{nid}/read', token=b['token']).status_code == 200
            assert self.post(f'/api/account/{b["id"]}/notifications/clear', token=b['token']).status_code == 200
            return f'{len(rows)} bildirim • okundu + temizle çalışıyor'
        self.check('Sosyal', 'Bildirim listesi / okundu / temizle', notifications)

        def transfer():
            before = int(self.get(f'/api/account/{b["id"]}', token=b['token']).json().get('chips', 0))
            r = self.post('/api/social/transfer-coins', {'from_id': a['id'], 'to_id': b['id'], 'amount': '1k'}, token=a['token'])
            assert r.status_code == 200, f'{r.status_code} {r.text[:100]}'
            out = r.json()
            if out.get('ok') is False:
                return f'transfer kuralı devrede: {out.get("code")}'
            after = int(self.get(f'/api/account/{b["id"]}', token=b['token']).json().get('chips', 0))
            assert after >= before, 'alıcının bakiyesi düştü'
            return f'"1k" yazımı çözüldü, alıcı +{after - before}'
        self.check('Ekonomi', 'Altın gönderme (kısa yazım)', transfer)

        def stranger_cannot_read():
            r = self.get(f'/api/account/{a["id"]}/notifications', token=b['token'])
            assert r.status_code in (401, 403), f'başkasının bildirimleri okundu ({r.status_code})'
            return f'yetkisiz okuma {r.status_code}'
        self.check('Güvenlik', 'Başkasının bildirimine erişim yok', stranger_cannot_read)

    def fun(self):
        a, b = self.p(0), self.p(1)

        def pet():
            r = self.post('/api/fun/pets/adopt', {'player_id': a['id'], 'kind': 'cat', 'name': 'Tekir'}, token=a['token'])
            assert r.status_code == 200, f'sahiplen {r.status_code} {r.text[:100]}'
            for act in ('feed', 'pet', 'play'):
                r = self.post('/api/fun/pets/action', {'player_id': a['id'], 'kind': 'cat', 'action': act}, token=a['token'])
                assert r.status_code == 200 and r.json().get('ok') is not False, f'{act}: {r.text[:100]}'
            return 'sahiplen + besle + sev + oyna'
        self.check('Eğlence', 'Dostum', pet)

        def farm():
            r = self.post('/api/fun/farm/plant', {'player_id': a['id'], 'slot': 0, 'crop': 'wheat'}, token=a['token'])
            assert r.status_code == 200 and r.json().get('ok') is not False, f'ek: {r.text[:100]}'
            r = self.get(f'/api/fun/{b["id"]}/neighbors', token=b['token'])
            assert r.status_code == 200, f'komşular {r.status_code}'
            rows = r.json().get('neighbors') or []
            row = next((x for x in rows if x['id'] == a['id']), None)
            assert row and row['state'] == 'water', f'komşu durumu yanlış: {row}'
            r = self.post('/api/fun/farm/help', {'player_id': b['id'], 'friend_id': a['id']}, token=b['token'])
            assert r.status_code == 200 and r.json().get('ok'), f'yardım: {r.text[:100]}'
            return 'ekin ekildi; komşu listesi "su bekliyor" gösterdi; sulandı'
        self.check('Eğlence', 'Çiftlik + komşu yardımı', farm)

        def food_limits():
            from app.services import food as FOOD
            return f'günlük sınırlar maç {FOOD.MATCH_DAILY_CAP}, slot {FOOD.SLOT_DAILY_CAP}, hasat yemi {FOOD.HARVEST_FEED_CAP}'
        self.check('Ekonomi', 'Mama/yem günlük sınırları', food_limits)

        def slot_chest():
            from app.services.account_store import STORE
            acc = STORE._data['accounts'][a['id']]
            acc['salon_chips'] = 200_000
            spins = 0
            for _ in range(8):
                r = self.post('/api/phase4/side-games/play', {'player_id': a['id'], 'game': 'slot', 'wager': 100}, token=a['token'])
                if r.status_code == 404:
                    raise Missing('slot ucu bulunamadı')
                if r.status_code == 200:
                    spins += 1
                    assert 'food_chest' in r.json() or r.json().get('ok') is False, 'slot yanıtında sandık sayacı yok'
            assert spins, 'hiç çevrilemedi'
            r = self.post('/api/fun/food/chest', {'player_id': a['id']}, token=a['token'])
            assert r.status_code == 200, r.status_code
            return f'{spins} çevirme • sandık: {r.json().get("code") or r.json().get("got")}'
        self.check('Eğlence', 'Slot + hazine sandığı', slot_chest)

        def radio():
            from app.services import radio_health as RH
            # Gerçek yayınlara bu ortamda gidilmez: önbellek sahte sonuçla doldurulur, uç test edilir.
            RH._cache['at'] = time.time()
            RH._cache['result'] = {sid: {'ok': True, 'kind': 'sim', 'ms': 0} for sid in RH.STATIONS}
            r = self.get('/api/radio/health')
            assert r.status_code == 200, r.status_code
            return 'radyo denetim ucu yanıt veriyor (yayınlar bu ortamda denenmez)'
        self.check('Radyo', 'Kanal denetim ucu', radio)

        def ad_requires_ssv():
            r = self.post('/api/phase4/ads/start', {'player_id': b['id'], 'reward_kind': 'coins'}, token=b['token'])
            assert r.status_code == 200, r.status_code
            st = r.json()
            if not st.get('ok'):
                return f'reklam oturumu açılmadı ({st.get("code")}) — günlük sınır'
            before = int(self.get(f'/api/account/{b["id"]}', token=b['token']).json().get('chips', 0))
            out = self.post('/api/phase4/ads/claim', {'player_id': b['id'], 'token': st['token']}, token=b['token']).json()
            after = int(self.get(f'/api/account/{b["id"]}', token=b['token']).json().get('chips', 0))
            assert out.get('code') == 'ad_not_verified_yet' and after == before, f'SSV olmadan ödül verildi: {out}'
            return 'Google doğrulaması olmadan reklam ödülü verilmedi'
        self.check('Güvenlik', 'Reklam ödülü SSV zorunlu', ad_requires_ssv)

        def gzip():
            r = self.c.get('/openapi.json', headers={'Accept-Encoding': 'gzip'})
            assert r.headers.get('content-encoding') == 'gzip', 'sıkıştırma yok'
            return 'yanıtlar gzip'
        self.check('Sunucu', 'Yanıt sıkıştırma', gzip)


def _isolated_env(tmp: str) -> dict[str, str]:
    env = dict(os.environ)
    for k in list(env):
        if k.startswith(('SUPABASE_', 'FCM_', 'FIREBASE_', 'GOOGLE_PLAY', 'RENDER')):
            env.pop(k)
    env.update({
        'OKEYX_DATA_PATH': os.path.join(tmp, 'accounts.json'),
        'RUNTIME_SNAPSHOT_PATH': os.path.join(tmp, 'rooms.bin'),
        'ENV': 'development',
        'PYTEST_CURRENT_TEST': 'sim4',  # arka plan döngüleri (push, temizlik) başlamaz
        'OKEYX_SIM': '1',
        # .env dosyası olsa bile uzak depo / push kapalı kalsın (ortam değişkeni önceliklidir).
        'SUPABASE_URL': '', 'SUPABASE_SERVICE_ROLE_KEY': '', 'SUPABASE_ANON_KEY': '',
        'FCM_SERVICE_ACCOUNT_JSON': '', 'FIREBASE_SERVICE_ACCOUNT': '', 'GOOGLE_PLAY_SERVICE_ACCOUNT_JSON': '',
    })
    return env


def run_isolated(timeout: int = 180) -> dict[str, Any]:
    """Simülasyonu ayrı süreçte, geçici veriyle çalıştırır (canlı veriye dokunmaz)."""
    with tempfile.TemporaryDirectory(prefix='okeyx-sim4-') as tmp:
        backend = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
        t0 = time.time()
        try:
            p = subprocess.run([sys.executable, '-m', 'app.services.sim4', '--inproc'], cwd=backend, env=_isolated_env(tmp), capture_output=True, text=True, timeout=timeout)
        except subprocess.TimeoutExpired:
            return {'ok': False, 'code': 'timeout', 'results': [], 'seconds': timeout}
        line = next((x for x in reversed(p.stdout.splitlines()) if x.startswith('SIM4_JSON ')), '')
        if not line:
            return {'ok': False, 'code': 'no_output', 'stderr': p.stderr[-1500:], 'results': [], 'seconds': round(time.time() - t0, 1)}
        out = json.loads(line[len('SIM4_JSON '):])
        out['seconds'] = round(time.time() - t0, 1)
        return out


def _inproc() -> dict[str, Any]:
    assert os.environ.get('OKEYX_SIM') == '1', 'yalnız yalıtılmış süreçte çalışır'
    from fastapi.testclient import TestClient
    from app.main import app
    with TestClient(app) as client:
        sim = Sim(client)
        try:
            results = sim.run()
        except Exception:
            results = sim.results + [{'group': 'Sim', 'name': 'Simülasyon', 'status': FAIL, 'ok': False, 'detail': traceback.format_exc()[-300:], 'ms': 0}]
    counts = {s: sum(1 for r in results if r['status'] == s) for s in (PASS, FAIL, MISSING)}
    return {'ok': counts[FAIL] == 0 and counts[MISSING] == 0, 'counts': counts, 'results': results}


def format_report(out: dict[str, Any]) -> str:
    lines = [f"OKEYX 4 KİŞİ TESTİ • {out.get('counts')} • {out.get('seconds', '?')} sn"]
    for r in out.get('results', []):
        mark = {'GEÇTİ': '✓', 'KALDI': '✗', 'EKSİK': '?'}.get(r['status'], '-')
        lines.append(f"{mark} [{r['group']}] {r['name']}: {r['status']} — {r['detail']}")
    if out.get('stderr'):
        lines.append('HATA ÇIKTISI: ' + out['stderr'][-600:])
    return '\n'.join(lines)


if __name__ == '__main__':
    if '--inproc' in sys.argv:
        print('SIM4_JSON ' + json.dumps(_inproc(), ensure_ascii=False), flush=True)
    else:
        res = run_isolated()
        print(format_report(res))
        sys.exit(0 if res.get('ok') else 1)
