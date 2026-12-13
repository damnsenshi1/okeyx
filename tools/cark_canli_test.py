"""Tek seferlik canlı çark doğrulaması (yalnız cark-canli-testi dalında çalışır).

• Kendi açtığı tek bir "e2e-cark-*" misafir hesabı kullanır (aramada görünmez).
• Önce sunucunun döndürdüğü çark ayarını okur; B (30/25/20/15/9/1, günlük 1)
  değilse ÇEVİRMEDEN durur.
• Tek çevirme yapar; ödülü, bakiyeyi ve uygulamadaki dilim formülüyle
  göstergedeki dilimi kontrol eder; ikinci çevirmenin reddedildiğini doğrular.
• Her durumda (finally) hesabı /account/{id}/delete ile siler.
Ayar değiştirmez, yönetici uçlarına istek atmaz.
"""
import json, math, random, sys, urllib.request, urllib.error, uuid, datetime

import os
BASE = os.environ.get('OKEYX_BASE', 'https://okeyx-mp-eu.onrender.com')
WANT = [(5000, 30), (10000, 25), (25000, 20), (50000, 15), (100000, 9), (1000000, 1)]


def call(method, path, body=None, token=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method)
    req.add_header('content-type', 'application/json')
    if token:
        req.add_header('x-account-token', token)
    try:
        with urllib.request.urlopen(req, timeout=90) as r:
            return r.status, json.loads(r.read() or b'{}')
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read() or b'{}')
        except Exception:
            return e.code, {}


def chips(obj):
    if not isinstance(obj, dict):
        return None
    if 'chips' in obj:
        return obj['chips']
    return (obj.get('account') or {}).get('chips')


out = {'hesap': f'e2e-cark-{uuid.uuid4().hex[:8]}'}
pid = out['hesap']
ok = False
token = ''
try:
    st, acc = call('POST', '/api/account/bootstrap', {'player_id': pid, 'name': 'e2e cark testi'})
    out['acilis'] = st
    token = acc.get('session_token', '')
    if st != 200 or not token:
        raise SystemExit('hesap acilamadi')
    st, rc = call('GET', f'/api/account/{pid}/reward-config', token=token)
    wheel = (rc or {}).get('wheel') or {}
    segs = [(int(x['reward']), int(x['weight'])) for x in wheel.get('segments', [])]
    out['sunucu_cark'] = {'segments': segs, 'daily_limit': wheel.get('daily_limit')}
    if segs != WANT or int(wheel.get('daily_limit', 0)) != 1:
        out['durdu'] = 'sunucu ayari B degil, cevirme yapilmadi'
        raise SystemExit(2)
    st, before = call('GET', f'/api/account/{pid}', token=token)
    b = chips(before)
    out['cevirme_oncesi_bakiye'] = b
    out['cevirme_zamani_utc'] = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='seconds')
    st, r = call('POST', f'/api/account/{pid}/wheel', token=token)
    out['cevirme'] = {k: r.get(k) for k in ('ok', 'reward', 'chips', 'daily_limit', 'code')}
    rs = [(int(x['reward']), int(x['weight'])) for x in r.get('segments', [])]
    out['cevirme_yanitindaki_dilimler_B'] = rs == WANT
    seg = [x for x, _ in rs]
    idx = seg.index(r['reward'])
    n = len(seg); sw = 1 / n
    jit = (random.random() - .5) * sw * .6
    rot = ((5 - ((idx + .5) * sw) + jit + 1) % 1) * 2 * math.pi
    k = math.floor((((-rot) / (2 * math.pi)) % 1) * n)
    out['gorsel'] = {'dilim_index': idx, 'dilim_sayisi': n, 'tutar_tekil': seg.count(r['reward']) == 1,
                     'gostergedeki_dilim': k, 'eslesme': k == idx}
    out['bakiye_tutarli'] = b is not None and r.get('chips') == b + r['reward']
    st, r2 = call('POST', f'/api/account/{pid}/wheel', token=token)
    out['ikinci_cevirme'] = {'ok': r2.get('ok'), 'code': r2.get('code')}
    st, after = call('GET', f'/api/account/{pid}', token=token)
    out['ikinci_sonrasi_bakiye'] = chips(after)
    ok = (r.get('ok') is True and out['cevirme_yanitindaki_dilimler_B'] and out['gorsel']['eslesme']
          and out['gorsel']['tutar_tekil'] and out['bakiye_tutarli'] and r2.get('ok') is False
          and out['ikinci_sonrasi_bakiye'] == r.get('chips'))
finally:
    if token:
        st, d = call('POST', f'/api/account/{pid}/delete', token=token)
        out['silme'] = {'status': st, 'yanit': d}
        st2, _ = call('GET', f'/api/account/{pid}', token=token)
        out['silme_sonrasi_hesap_okuma'] = st2
    out['sonuc'] = 'BASARILI' if ok else 'BASARISIZ'
    print('CARK_RAPOR ' + json.dumps(out, ensure_ascii=False))
sys.exit(0 if ok else 1)
