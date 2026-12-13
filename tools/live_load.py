"""OKEYX canlı sunucu kontrollü yük testi (yalnız sahibin onayıyla, düşük trafik saatinde).

Güvenlik kuralları (kodla uygulanır):
  • Yalnız bu araçla açılan "e2e-yuk-*" misafir hesapları kullanılır; arama listesinde
    görünmezler (sunucu 'e2e' önekli hesapları aramadan çıkarır).
  • Yalnız ANTRENMAN masası (/lobby/practice): bahissiz, 3 botlu, gerçek oyuncu oturamaz,
    XP / lig / turnuva / altın etkisi yoktur. Hızlı masa (gerçek oyuncu eşleşmesi) KULLANILMAZ.
  • Kademeler: 10 → 20 → 25 → 50 sanal oyuncu, her biri 2 dk.
  • Durdurma: kademe içinde hata oranı > %2 ya da p95 > 1,5 sn olursa hemen durur.
    Gerçek oyuncu vekili ("kanarya": /healthz ve /lobby/rooms) gecikmesi test öncesi
    ölçülen değerin 3 katını ve 800 ms'yi aşarsa eşik beklenmeden durur.
  • Her durumda (normal bitiş, durdurma, hata) bütün test oyuncuları masadan çıkar ve
    hesapları silinir (/account/{id}/delete).
  • Sunucu ayarlarına dokunmaz; yalnız oyuncu uçlarını kullanır.

Kullanım: python tools/live_load.py --base https://okeyx-mp-eu.onrender.com
"""
from __future__ import annotations

import argparse
import asyncio
import json
import statistics
import time
import uuid

import httpx

try:
    import websockets
except ImportError:  # pragma: no cover
    websockets = None

STAGES = [10, 20, 25, 50]
STAGE_SECONDS = 120
MAX_ERR = 0.02
MAX_P95_MS = 1500


class Bucket:
    def __init__(self):
        self.lat: list[float] = []
        self.err: dict[str, int] = {}
        self.ok = 0
        self.moves = 0
        self.ws_open = 0
        self.ws_fail = 0
        self.ws_msgs = 0

    def add(self, dt, code=None):
        self.lat.append(dt)
        if code is None:
            self.ok += 1
        else:
            self.err[code] = self.err.get(code, 0) + 1

    @property
    def total(self):
        return self.ok + sum(self.err.values())

    def p(self, q):
        s = sorted(self.lat) or [0.0]
        return s[min(len(s) - 1, int(len(s) * q))] * 1000

    def err_rate(self):
        return (self.total - self.ok) / max(1, self.total)

    def summary(self):
        return {'istek': self.total, 'basarili': self.ok, 'hata_orani_yuzde': round(100 * self.err_rate(), 2), 'hatalar': self.err,
                'p50_ms': round(self.p(.5)), 'p95_ms': round(self.p(.95)), 'p99_ms': round(self.p(.99)),
                'ort_ms': round(statistics.mean(self.lat) * 1000) if self.lat else 0, 'hamle': self.moves,
                'ws_acik': self.ws_open, 'ws_hata': self.ws_fail, 'ws_mesaj': self.ws_msgs}


class Run:
    def __init__(self, base: str):
        self.base = base
        self.bucket = Bucket()
        self.stop = asyncio.Event()
        self.stop_reason = ''
        self.players: list[dict] = []
        self.canary: list[float] = []
        self.canary_base = 0.0

    async def call(self, c: httpx.AsyncClient, method, path, **kw):
        t = time.perf_counter()
        try:
            r = await c.request(method, path, **kw)
            dt = time.perf_counter() - t
            if r.status_code >= 400:
                self.bucket.add(dt, f'http_{r.status_code}')
                if r.status_code == 429:
                    await asyncio.sleep(2.0)
                return None
            self.bucket.add(dt, None)
            return r.json()
        except Exception as exc:  # noqa: BLE001
            self.bucket.add(time.perf_counter() - t, type(exc).__name__)
            return None

    async def create_player(self, c: httpx.AsyncClient, idx: int) -> dict | None:
        pid = f'e2e-yuk-{uuid.uuid4().hex[:10]}'
        acc = await self.call(c, 'POST', '/api/account/bootstrap', json={'player_id': pid, 'name': f'e2e yük {idx}'})
        if not acc:
            return None
        p = {'id': pid, 'token': acc.get('session_token', ''), 'room': None}
        self.players.append(p)
        return p

    async def ws_listener(self, p: dict):
        if websockets is None or not p.get('room'):
            return
        url = self.base.replace('https://', 'wss://').replace('http://', 'ws://') + f"/api/game/{p['room']}/ws?seat={p['seat']}"
        try:
            async with websockets.connect(url, additional_headers={'x-seat-token': p['rtok']}, open_timeout=10, ping_interval=None) as ws:
                self.bucket.ws_open += 1
                while not self.stop.is_set() and not p.get('done'):
                    try:
                        await asyncio.wait_for(ws.recv(), timeout=15)
                        self.bucket.ws_msgs += 1
                    except asyncio.TimeoutError:
                        await ws.send('ping')
        except Exception:  # noqa: BLE001
            self.bucket.ws_fail += 1

    async def play(self, p: dict):
        async with httpx.AsyncClient(base_url=self.base, timeout=15.0) as c:
            room = await self.call(c, 'POST', '/api/lobby/practice', json={'player_id': p['id'], 'account_token': p['token'], 'name': 'e2e yük'})
            if not room:
                return
            p.update(room=room['room_id'], seat=room['seat'], rtok=room['reconnect_token'])
            ws_task = asyncio.create_task(self.ws_listener(p))
            hdr = {'x-seat-token': p['rtok']}
            while not self.stop.is_set() and not p.get('done'):
                st = await self.call(c, 'GET', f"/api/game/{p['room']}", params={'seat': p['seat']}, headers=hdr)
                if st and st.get('phase') == 'finished':
                    # yeni antrenman masası (aynı yük sürsün)
                    room = await self.call(c, 'POST', '/api/lobby/practice', json={'player_id': p['id'], 'account_token': p['token'], 'name': 'e2e yük'})
                    if room:
                        p.update(room=room['room_id'], seat=room['seat'], rtok=room['reconnect_token'])
                        hdr = {'x-seat-token': p['rtok']}
                    continue
                if st and st.get('started') and st.get('current_seat') == p['seat']:
                    body = {'seat': p['seat'], 'reconnect_token': p['rtok'], 'request_id': uuid.uuid4().hex[:16]}
                    if st.get('phase') == 'draw':
                        await self.call(c, 'POST', f"/api/game/{p['room']}/action", json={**body, 'kind': 'draw_stock'})
                        continue
                    me = next((x for x in st.get('players', []) if x.get('seat') == p['seat']), {})
                    hand = [t for t in me.get('hand', []) if not t.get('joker')] or me.get('hand', [])
                    if hand and await self.call(c, 'POST', f"/api/game/{p['room']}/action", json={**body, 'kind': 'discard', 'payload': {'tile_id': hand[0]['id']}}) is not None:
                        self.bucket.moves += 1
                    continue
                await asyncio.sleep(1.0)  # gerçek istemci gibi: soket varken seyrek yoklama
            ws_task.cancel()

    async def canary_loop(self):
        async with httpx.AsyncClient(base_url=self.base, timeout=10.0) as c:
            while not self.stop.is_set():
                t = time.perf_counter()
                try:
                    await c.get('/healthz')
                    await c.get('/api/lobby/rooms')
                    self.canary.append((time.perf_counter() - t) * 1000)
                except Exception:  # noqa: BLE001
                    self.canary.append(9999)
                recent = self.canary[-4:]
                if self.canary_base and len(recent) == 4 and statistics.median(recent) > max(800, 3 * self.canary_base):
                    self.halt(f'gerçek oyuncu vekili yavaşladı: {statistics.median(recent):.0f} ms (öncesi {self.canary_base:.0f} ms)')
                await asyncio.sleep(5)

    def halt(self, reason: str):
        if not self.stop.is_set():
            self.stop_reason = reason
            self.stop.set()

    async def cleanup(self):
        async with httpx.AsyncClient(base_url=self.base, timeout=15.0) as c:
            left = deleted = 0
            for p in self.players:
                p['done'] = True
                if p.get('room'):
                    try:
                        r = await c.post(f"/api/game/{p['room']}/leave", json={'seat': p['seat'], 'reconnect_token': p['rtok']})
                        left += r.status_code < 400
                    except Exception:  # noqa: BLE001
                        pass
                for _ in range(3):
                    try:
                        r = await c.post(f"/api/account/{p['id']}/delete", headers={'x-account-token': p['token']})
                        if r.status_code == 200:
                            deleted += 1
                            break
                        await asyncio.sleep(2.5)
                    except Exception:  # noqa: BLE001
                        await asyncio.sleep(2.5)
                await asyncio.sleep(0.15)
            return {'olusturulan_hesap': len(self.players), 'masadan_cikan': left, 'silinen_hesap': deleted}


async def main():
    global STAGE_SECONDS
    ap = argparse.ArgumentParser()
    ap.add_argument('--base', required=True)
    ap.add_argument('--stages', default=','.join(map(str, STAGES)), help='yalnız yerel deneme için değiştir')
    ap.add_argument('--stage-seconds', type=int, default=STAGE_SECONDS)
    a = ap.parse_args()
    STAGE_SECONDS = a.stage_seconds
    STAGES[:] = [int(x) for x in a.stages.split(',')]
    run = Run(a.base.rstrip('/'))
    report = {'baslangic_utc': time.strftime('%Y-%m-%d %H:%M:%S', time.gmtime()), 'kademeler': []}
    # Test öncesi gerçek oyuncu vekili ölçümü
    async with httpx.AsyncClient(base_url=run.base, timeout=10.0) as c:
        base_lat = []
        for _ in range(6):
            t = time.perf_counter()
            try:
                await c.get('/healthz')
                await c.get('/api/lobby/rooms')
                base_lat.append((time.perf_counter() - t) * 1000)
            except Exception:  # noqa: BLE001
                pass
            await asyncio.sleep(2)
    run.canary_base = statistics.median(base_lat) if base_lat else 300
    report['kanarya_oncesi_ms'] = round(run.canary_base)
    canary = asyncio.create_task(run.canary_loop())
    tasks = []
    try:
        async with httpx.AsyncClient(base_url=run.base, timeout=15.0) as c:
            for target in STAGES:
                if run.stop.is_set():
                    break
                run.bucket = Bucket()
                while len(run.players) < target and not run.stop.is_set():
                    p = await run.create_player(c, len(run.players) + 1)
                    if p:
                        tasks.append(asyncio.create_task(run.play(p)))
                    await asyncio.sleep(1.2)  # hesap açma hız sınırına saygı (dakikada 60)
                start = time.time()
                while time.time() - start < STAGE_SECONDS and not run.stop.is_set():
                    await asyncio.sleep(5)
                    b = run.bucket
                    if b.total >= 50 and b.err_rate() > MAX_ERR:
                        run.halt(f'hata oranı %{100 * b.err_rate():.1f} > %2 ({target} oyuncu)')
                    elif b.total >= 50 and b.p(.95) > MAX_P95_MS:
                        run.halt(f'p95 {b.p(.95):.0f} ms > 1500 ms ({target} oyuncu)')
                s = run.bucket.summary()
                s.update({'oyuncu': len(run.players), 'sure_sn': round(time.time() - start), 'kanarya_son_ms': round(run.canary[-1]) if run.canary else None})
                report['kademeler'].append(s)
                print('KADEME', json.dumps(s, ensure_ascii=False), flush=True)
    finally:
        run.halt(run.stop_reason or 'plan tamamlandı')
        await asyncio.sleep(2)
        for t in tasks:
            t.cancel()
        canary.cancel()
        report['durdurma'] = run.stop_reason
        report['kanarya_max_ms'] = round(max(run.canary)) if run.canary else None
        report['temizlik'] = await run.cleanup()
        report['bitis_utc'] = time.strftime('%Y-%m-%d %H:%M:%S', time.gmtime())
        print('RAPOR ' + json.dumps(report, ensure_ascii=False), flush=True)


if __name__ == '__main__':
    asyncio.run(main())
