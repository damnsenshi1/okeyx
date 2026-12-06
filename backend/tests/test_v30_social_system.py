"""20.11.24 sistem aşaması: sohbet (yanıt, çıkartma, kendi mesajını silme,
kozmetik), özel mesaj, şikâyet spam koruması, masa yasağı, itiraz, oyuncu
arama, transfer kuralları, bakiye hareket kaydı, yönetici oyuncu dosyası,
OkeyX Asistan, Elite 80 seviye yapısı ve VIP'e özel kozmetikler."""
import time

import pytest
from fastapi.testclient import TestClient

from app.api import account as acc_api
from app.api import game as game_api
from app.main import app
from app.services import live_hub
from app.services.account_store import AccountStore, ledger_reason
from app.services.assistant import Assistant, AssistantError
from app.services.community import Community, CommunityError
from app.services.phase4_service import Phase4Service, elite_thresholds

client = TestClient(app)


@pytest.fixture()
def env(tmp_path, monkeypatch):
    s = AccountStore(tmp_path / 's.json')
    for pid in ('own', 'adm', 'mod', 'sup', 'p1', 'p2', 'p3'):
        s.ensure(pid, pid.upper(), None, None, is_guest=False)
    s._save()
    monkeypatch.setattr(acc_api, 'STORE', s)
    monkeypatch.setattr(game_api, 'STORE', s)
    monkeypatch.setattr(game_api, '_persist_runtime', lambda force=False: None)
    roles = s._data.setdefault('phase4', {}).setdefault('staff_roles', {})
    roles.update({'own': 'owner', 'adm': 'admin', 'mod': 'moderator', 'sup': 'support'})
    Community._rate.clear(); Community._last_text.clear()
    live_hub.reset_for_tests()
    return s, Community(s)


def tok(s, pid):
    return {'x-account-token': s.get(pid)['session_token']}


def calm():
    """Testte art arda mesaj: sohbet spam sayaçlarını sıfırla (gerçekte 1,5 sn bekleme)."""
    Community._rate.clear(); Community._last_text.clear()


def befriend(s, a, b):
    s._data['accounts'][a].setdefault('friends', []).append(b)
    s._data['accounts'][b].setdefault('friends', []).append(a)


# ───────────── bakiye hareket kaydı ─────────────
def test_ledger_records_every_balance_change_with_source(env):
    s, _ = env
    s.credit('p1', 5000)
    with ledger_reason('test:kaynak'):
        s.debit('p1', 1200)
    rows = s.ledger_view('p1')
    assert rows[0]['coins'] == -1200 and rows[0]['source'] == 'test:kaynak'
    assert rows[1]['coins'] == 5000
    assert rows[0]['coins_after'] == s.get('p1')['chips']
    # Doğrudan alan değişikliği de (servislerin çoğu böyle yapar) kayda düşer.
    s._data['accounts']['p1']['diamonds'] = int(s._data['accounts']['p1'].get('diamonds', 0)) + 7
    s._save()
    assert s.ledger_view('p1')[0]['diamonds'] == 7


def test_ledger_http_source_from_middleware(env):
    s, _ = env
    r = client.post('/api/account/p1/wheel', headers=tok(s, 'p1'))
    assert r.status_code == 200
    rows = client.get('/api/account/p1/wallet-history', headers=tok(s, 'p1')).json()['ledger']
    if r.json().get('ok') and (r.json().get('reward') or 0):
        assert rows and rows[0]['source'].startswith('POST /api/account/:id/wheel') or rows[0]['source'].startswith('POST /api/account/p1/wheel')
        assert rows[0]['label'] in ('Şans çarkı', 'Diğer')


# ───────────── arama ─────────────
def test_search_no_random_uuid_matches_and_filters(env):
    s, _ = env
    s.ensure('3f9a2c1e-aaaa-bbbb-cccc-0123456789ab', 'Zeynep', None, None, is_guest=False)
    s.ensure('7c1d-guest-0000-1111-2222', 'Oyuncu', None, None, is_guest=True)   # isimsiz, oynamamış misafir
    s.ensure('test-bot-1', 'TestHesap', None, None, is_guest=False)
    s.ensure('deleted-1', 'Silik', None, None, is_guest=False)
    s._data['accounts']['deleted-1']['deleted'] = True
    s._save()
    # Tek harf ya da UUID parçası rastgele hesap getirmez.
    assert s.search_players('a', 'p1') == []
    assert s.search_players('aaaa', 'p1') == []
    # İsim baş/içinde
    assert [x['name'] for x in s.search_players('zey', 'p1')] == ['Zeynep']
    # Oyuncu ID'si tam ve yalnız rakamla
    pub = s.get('3f9a2c1e-aaaa-bbbb-cccc-0123456789ab')['public_id']
    assert s.search_players(pub, 'p1')[0]['name'] == 'Zeynep'
    assert s.search_players(pub.split('-')[1], 'p1')[0]['name'] == 'Zeynep'
    # Filtreler
    assert s.search_players('oyuncu', 'p1') == []
    assert s.search_players('testhesap', 'p1') == []
    assert s.search_players('silik', 'p1') == []


def test_search_blocking_and_ranking(env):
    s, _ = env
    s.ensure('x1', 'Ali', None, None); s.ensure('x2', 'Alican', None, None); s.ensure('x3', 'Kalia', None, None)
    rows = [x['name'] for x in s.search_players('ali', 'p1')]
    assert rows[:3] == ['Ali', 'Alican', 'Kalia']          # tam > baş > içinde
    s._data['accounts']['x1']['blocked'] = ['p1']            # Ali, p1'i engellemiş → görünmez
    s._data['accounts']['p1']['blocked'] = ['x2']            # p1, Alican'ı engellemiş → işaretli
    rows = s.search_players('ali', 'p1')
    assert [x['name'] for x in rows] == ['Alican', 'Kalia']
    assert rows[0]['blocked_by_me'] is True


# ───────────── transfer ─────────────
def test_transfer_unlimited_but_guarded(env):
    s, _ = env
    befriend(s, 'p1', 'p2')
    s._data['accounts']['p1']['chips'] = 50_000_000
    assert s.transfer_coins('p1', 'p2', 12_000_000)['review'] is True          # büyük tutar → inceleme
    assert s.transfer_coins('p1', 'p2', 6_000_000)['ok']                       # günlük sınır yok
    assert s._data['transfer_log'][-2]['review'] is True
    for _ in range(6):
        assert s.transfer_coins('p1', 'p2', 1_000)['ok']
    assert s.transfer_coins('p1', 'p2', 1_000)['code'] == 'transfer_too_frequent'
    # Aynı cihazdaki hesaplar arası transfer yok
    befriend(s, 'p1', 'p3')
    s._data['accounts']['p1']['device_ids'] = ['dev-A']
    s._data['accounts']['p3']['device_ids'] = ['dev-A']
    assert s.transfer_coins('p3', 'p1', 1_000)['code'] == 'transfer_same_device'


def test_transfer_review_notifies_staff_via_http(env):
    s, c = env
    befriend(s, 'p1', 'p2')
    s._data['accounts']['p1']['chips'] = 20_000_000
    r = client.post('/api/social/transfer-coins', json={'from_id': 'p1', 'to_id': 'p2', 'amount': 15_000_000}, headers=tok(s, 'p1'))
    assert r.status_code == 200 and r.json()['ok'] and r.json()['review']
    assert any(x['action'] == 'transfer_review' for x in c._root()['audit'])
    led = s.ledger_view('p1')[0]
    assert led['coins'] == -15_000_000 and led['source'].startswith('transfer:') and led['label'] == 'Altın transferi'


# ───────────── sohbet ─────────────
def test_chat_reply_sticker_and_own_delete(env):
    s, c = env
    m1 = c.global_post('p1', 'Masa açan var mı?')['message']
    m2 = c.global_post('p2', 'Ben açtım gel', reply_to=m1['id'])['message']
    assert m2['reply']['id'] == m1['id'] and m2['reply']['text'].startswith('Masa açan')
    m3 = c.global_post('p3', '', sticker='tea')['message']
    assert m3['sticker']['emoji'] == '🍵' and m3['text'] == ''
    with pytest.raises(CommunityError) as e:
        c.global_post('p3', '', sticker='yok')
    assert e.value.code == 'invalid_sticker'
    with pytest.raises(CommunityError):
        c.delete_message('p2', 'global', m1['id'])                 # başkasının mesajı
    assert c.delete_message('p1', 'global', m1['id'])['own']        # kendi mesajı
    h = c.global_history('p3')['messages']
    assert next(x for x in h if x['id'] == m1['id'])['deleted'] is True
    meta = client.get('/api/chat/meta').json()
    assert len(meta['stickers']) >= 10 and meta['quick_messages']


def test_chat_author_shows_equipped_cosmetics(env):
    s, c = env
    p4 = Phase4Service(s)
    s._data['accounts']['p1']['chips'] = 1_000_000
    s._data['accounts']['p1']['diamonds'] = 500
    for item in ('badge_crown', 'name_gold', 'title_okey_hunter', 'chat_fx_sparkle', 'frame_gold'):
        assert p4.buy_cosmetic('p1', item)['ok'], item
        assert p4.equip('p1', item)['ok']
    msg = c.global_post('p1', 'selam')['message']
    cos = msg['cosmetics']
    assert cos['badge']['emoji'] == '👑' and cos['name_color']['color'] == '#FFD45A'
    assert cos['title']['name'] == 'Okey Avcısı' and cos['chat_fx']['id'] == 'chat_fx_sparkle' and cos['frame']['id'] == 'frame_gold'
    # Varsayılanlar boş döner
    assert c.cosmetics_of('p2')['badge'] is None


def test_vip_only_cosmetics_require_level(env):
    s, _ = env
    p4 = Phase4Service(s)
    assert p4.buy_cosmetic('p1', 'name_vip') == {'ok': False, 'code': 'vip_required', 'required': 10}
    s._data['accounts']['p1'].setdefault('vip', {})['level'] = 10
    s._data['accounts']['p1']['vip']['lifetime_spend_minor'] = 10 ** 9
    p4._recompute_vip = lambda a: a['vip']['level']  # seviye sabit kalsın
    assert p4.buy_cosmetic('p1', 'name_vip')['ok']


# ───────────── özel mesaj ─────────────
def test_dm_flow_unread_read_delete_and_report(env):
    s, c = env
    befriend(s, 'p1', 'p2')
    calm()
    out = c.dm_send('p1', 'p2', 'Selam! Masaya gel')
    cid = out['conversation_id']
    calm()
    c.dm_send('p1', 'p2', '', sticker='wave')
    conv = c.dm_conversations('p2')
    assert conv['unread_total'] == 2 and conv['conversations'][0]['player']['id'] == 'p1'
    h = c.dm_history('p2', 'p1')
    assert [m['mine'] for m in h['messages']] == [False, False] and h['conversation_id'] == cid
    assert c.dm_conversations('p2')['unread_total'] == 0
    calm()
    reply = c.dm_send('p2', 'p1', 'Geliyorum', reply_to=h['messages'][0]['id'])['message']
    assert reply['reply']['text'] == 'Selam! Masaya gel'
    with pytest.raises(CommunityError):
        c.dm_delete('p1', 'p2', reply['id'])                         # başkasının mesajı
    assert c.dm_delete('p2', 'p1', reply['id'])['ok']
    assert c.dm_history('p1', 'p2')['messages'][-1]['deleted'] is True
    rep = c.report_message('p2', 'dm', h['messages'][0]['id'], 'harassment', 'rahatsız ediyor')
    row = c._find_complaint(rep['complaint_id'])
    assert row['target_id'] == 'p1' and row['evidence']['channel'] == 'dm'


def test_dm_blocks_prefs_and_first_contact_limit(env):
    s, c = env
    for i in range(3):
        calm()
        c.dm_send('p1', 'p3', f'merhaba {i}')
    with pytest.raises(CommunityError) as e:
        calm()
        c.dm_send('p1', 'p3', 'cevap ver')
    assert e.value.code == 'dm_wait_reply'
    calm()
    c.dm_send('p3', 'p1', 'efendim?')
    calm()
    assert c.dm_send('p1', 'p3', 'tamam')['ok']                       # yanıt gelince serbest
    c.dm_set_pref('p2', 'friends')
    with pytest.raises(CommunityError) as e:
        calm()
        c.dm_send('p1', 'p2', 'selam')
    assert e.value.code == 'dm_closed'
    befriend(s, 'p1', 'p2')
    calm()
    assert c.dm_send('p1', 'p2', 'selam')['ok']
    s._data['accounts']['p2']['blocked'] = ['p1']
    with pytest.raises(CommunityError) as e:
        calm()
        c.dm_send('p1', 'p2', 'neden?')
    assert e.value.code == 'relationship_blocked'
    # Engellenen kişinin sohbeti listede görünmez
    assert all(x['player']['id'] != 'p1' for x in c.dm_conversations('p2')['conversations'])


def test_dm_http_and_muted_player_cannot_send(env):
    s, c = env
    befriend(s, 'p1', 'p2')
    r = client.post('/api/dm/send', json={'player_id': 'p1', 'to_id': 'p2', 'text': 'naber'}, headers=tok(s, 'p1'))
    assert r.status_code == 200 and r.json()['ok']
    r = client.get('/api/dm/conversations', params={'player_id': 'p2'}, headers=tok(s, 'p2'))
    assert r.json()['unread_total'] == 1
    c.sanction('mod', 'p1', 'mute', 30, 'küfür')
    r = client.post('/api/dm/send', json={'player_id': 'p1', 'to_id': 'p2', 'text': 'yine ben'}, headers=tok(s, 'p1'))
    assert r.status_code == 403 and r.json()['detail'] == 'account_muted'


# ───────────── şikâyet ─────────────
def test_complaint_spam_guard_scam_category_and_evidence(env):
    s, c = env
    r = client.post('/api/complaints', json={'player_id': 'p1', 'target_id': 'p2', 'category': 'scam', 'text': 'altın istedi',
                                            'evidence_note': 'Sohbette "altını gönder iki katını veririm" dedi', 'source': 'profile'},
                    headers=tok(s, 'p1'))
    assert r.status_code == 200
    row = c._find_complaint(r.json()['complaint_id'])
    assert row['category'] == 'scam' and 'iki katını' in row['evidence']['note'] and row['source'] == 'profile'
    with pytest.raises(CommunityError) as e:
        c.file_complaint('p1', 'p2', 'scam', 'yine')                   # aynı kategori tekrar
    assert e.value.code == 'already_reported'
    c.file_complaint('p1', 'p2', 'insult', 'küfür etti')
    c.file_complaint('p1', 'p2', 'cheat', 'hile')
    with pytest.raises(CommunityError):
        c.file_complaint('p1', 'p2', 'spam', 'spam')                    # aynı hedefe 3'ten fazla açık şikâyet yok
    assert c.file_complaint('p3', 'p2', 'spam', 'spam')['ok']          # başka oyuncu şikâyet edebilir


# ───────────── cezalar ve itiraz ─────────────
def test_table_ban_blocks_tables_not_practice(env):
    s, c = env
    c.sanction('adm', 'p1', 'table_ban', 60, 'masa terk')
    body = {'player_id': 'p1', 'account_token': s.get('p1')['session_token'], 'name': 'P1'}
    assert client.post('/api/lobby/quick', json=body).json()['detail'] == 'table_banned'
    assert client.post('/api/lobby/rooms', json={**body, 'room_name': 'x'}).status_code == 403
    r = client.post('/api/lobby/practice', json=body)
    assert r.status_code == 200
    assert c.active_sanctions('p1')['table_banned'] is True
    with pytest.raises(CommunityError):
        c.sanction('mod', 'p2', 'table_ban', 60, 'x')                  # moderatörün ban yetkisi yok


def test_sanction_expires_automatically(env):
    s, c = env
    out = c.sanction('mod', 'p1', 'mute', 5, 'spam')
    assert c.active_sanctions('p1')['muted']
    for x in c._sanctions():
        if x['id'] == out['sanction']['id']:
            x['ends_at'] = int(time.time()) - 1
    assert not c.active_sanctions('p1')['muted']
    with pytest.raises(CommunityError) as e:
        c.sanction('mod', 'p1', 'mute', 5, '')
    assert e.value.code == 'reason_required'


def test_appeal_flow_banned_player_can_appeal_and_staff_decides(env):
    s, c = env
    sid = c.sanction('adm', 'p1', 'ban', 0, 'hile şüphesi')['sanction']['id']
    r = client.post('/api/appeals', json={'player_id': 'p1', 'sanction_id': sid, 'text': 'Hile yapmadım, maç kaydına bakın lütfen.'},
                    headers=tok(s, 'p1'))
    assert r.status_code == 200
    aid = r.json()['appeal']['id']
    with pytest.raises(CommunityError) as e:
        c.appeal_file('p1', sid, 'tekrar itiraz ediyorum burada')
    assert e.value.code == 'appeal_exists'
    mine = client.get('/api/appeals/mine', params={'player_id': 'p1'}, headers=tok(s, 'p1')).json()
    assert mine['appeals'][0]['status'] == 'pending' and mine['active']['banned']
    # Destek rolü itiraz inceleyemez; moderatörün ban kaldırma yetkisi yok.
    assert client.get('/api/staff2/appeals', params={'actor_id': 'sup'}, headers=tok(s, 'sup')).status_code == 403
    s._data['community']['custom_roles']  # kök var
    with pytest.raises(CommunityError):
        c.appeal_decide('mod', aid, True, 'kabul')
    with pytest.raises(CommunityError) as e:
        c.appeal_decide('adm', aid, True, '')
    assert e.value.code == 'reason_required'
    r = client.post('/api/staff2/op', json={'actor_id': 'adm', 'op': 'appeal_accept', 'target': aid, 'reason': 'Kayıt temiz'}, headers=tok(s, 'adm'))
    assert r.status_code == 200 and r.json()['appeal']['status'] == 'accepted'
    assert not c.active_sanctions('p1')['banned']
    assert any(x['action'] == 'appeal_accept' for x in c._root()['audit'])


def test_appeal_reject_keeps_sanction(env):
    s, c = env
    sid = c.sanction('mod', 'p2', 'mute', 60, 'küfür')['sanction']['id']
    aid = c.appeal_file('p2', sid, 'Yanlış anlaşıldı, şaka yapıyordum')['appeal']['id']
    c.appeal_decide('mod', aid, False, 'Kayıtta açık hakaret var')
    assert c.active_sanctions('p2')['muted']
    assert c.appeals_mine('p2')[0]['status'] == 'rejected'


# ───────────── yönetici oyuncu dosyası ─────────────
def test_staff_dossier_and_search(env):
    s, c = env
    befriend(s, 'p1', 'p2')
    s._data['accounts']['p1']['chips'] = 5_000_000
    s._save()
    s.transfer_coins('p1', 'p2', 100_000)
    c.file_complaint('p2', 'p1', 'insult', 'küfür')
    c.sanction('mod', 'p1', 'mute', 30, 'küfür')
    r = client.get('/api/staff2/player/p1', params={'actor_id': 'mod'}, headers=tok(s, 'mod'))
    d = r.json()
    assert r.status_code == 200
    assert d['account']['coins'] == s.get('p1')['chips'] and d['complaints_against'][0]['category'] == 'insult'
    assert d['sanctions'][0]['type'] == 'mute' and d['transfers'][0]['amount'] == 100_000
    assert d['ledger'] and any(x['id'] == '5m' for x in d['sanction_presets'])
    assert client.get('/api/staff2/player/p1', params={'actor_id': 'p3'}, headers=tok(s, 'p3')).status_code == 403
    r = client.get('/api/staff2/search', params={'actor_id': 'mod', 'q': 'P1'}, headers=tok(s, 'mod'))
    assert r.json()['players'][0]['id'] == 'p1'
    summ = client.get('/api/staff2/summary', params={'actor_id': 'own'}, headers=tok(s, 'own')).json()
    assert 'appeals_pending' in summ and 'transfers_review_24h' in summ


# ───────────── OkeyX Asistan ─────────────
def test_assistant_intents_context_followup_and_no_repeat(env):
    s, _ = env
    a = Assistant(s)
    r = a.reply('p1', 'Selam')
    assert r['intent'] == 'greeting' and 'P1' in r['reply']
    r = a.reply('p1', '101 de nasıl açılır elimi açamıyorum')
    assert r['intent'] == 'rules_open' and '101' in r['reply']
    first = r['reply']
    r = a.reply('p1', 'peki nasıl?')
    assert r['intent'] == 'rules_open' and r['reply'] != first           # devam sorusu, farklı anlatım
    r3 = a.reply('p1', 'peki?')
    assert r3['reply'] not in (first, r['reply'])                         # üçüncüde de tekrar yok
    assert a.reply('p1', 'çift açmak için kaç çift lazım')['intent'] == 'rules_pairs'
    assert a.reply('p1', 'klasik okeyde 12 13 1 olur mu')['intent'] == 'rules_klasik'
    assert a.reply('p1', 'vip seviyem kaç')['intent'] == 'vip'
    assert a.reply('p1', 'masa nasıl kurarım')['intent'] == 'table'
    assert a.reply('p1', 'eksik altın var param gitti')['actions'][0]['type'] == 'open_ticket'
    assert len(a.history('p1')['turns']) <= 20


def test_assistant_personal_facts_safety_and_unknown(env):
    s, c = env
    a = Assistant(s)
    s._data['accounts']['p2']['chips'] = 1_234_567
    assert '1.234.567' in a.reply('p2', 'bakiyem ne kadar altın')['reply'] or '1.234.567' in a.reply('p2', 'altın nasıl kazanırım')['reply']
    c.sanction('mod', 'p2', 'mute', 60, 'spam yaptı')
    r = a.reply('p2', 'neden susturuldum itiraz etmek istiyorum')
    assert r['intent'] == 'moderation' and 'Susturma' in r['reply'] and any(x['type'] == 'appeal' for x in r['actions'])
    assert 'paylaşma' in a.reply('p2', 'şifremi sana vereyim mi')['reply']
    assert 'Hile' in a.reply('p2', 'bedava altın hilesi var mı')['reply']
    assert 'Küfür' in a.reply('p2', 'amk bu oyun')['reply']
    a.reset('p3')
    r1 = a.reply('p3', 'xqzt blorp')
    r2 = a.reply('p3', 'flimflam zork')
    assert r1['intent'] is None and r2['actions'] and r2['actions'][0]['type'] == 'open_ticket'


def test_assistant_rate_limit_and_ai_fallback(env, monkeypatch):
    s, _ = env
    from app.core import config
    monkeypatch.setattr(config.settings, 'assistant_api_key', 'test-anahtar')
    monkeypatch.setattr(config.settings, 'assistant_ai_enabled', True)
    import httpx

    def boom(*a, **k):
        raise httpx.ConnectError('yok')
    monkeypatch.setattr(httpx, 'post', boom)
    a = Assistant(s)
    r = a.reply('p1', 'masa nasıl kurarım')
    assert r['source'] in ('kb', 'faq') and 'Oda Kur' in r['reply']   # model hatasında bilgi tabanı / onaylı hazır cevap

    class Ok:
        status_code = 200

        @staticmethod
        def json():
            return {'content': [{'type': 'text', 'text': 'Oda Kur ile masanı kurabilirsin.'}]}
    seen = {}

    def ok(url, **k):
        seen.update(k)
        return Ok()
    monkeypatch.setattr(httpx, 'post', ok)
    r = a.reply('p1', 'bot nasıl eklenir masaya')
    assert r['source'] == 'ai' and r['reply'].startswith('Oda Kur')
    assert 'OkeyX' in seen['json']['system'] and seen['json']['messages'][-1]['role'] == 'user'
    for _ in range(25):
        try:
            a.reply('p1', 'merhaba')
        except AssistantError as e:
            assert e.code == 'slow_down'
            break
    else:
        pytest.fail('hız sınırı çalışmadı')


def test_assistant_http(env):
    s, _ = env
    r = client.post('/api/assistant/message', json={'player_id': 'p1', 'text': 'kazı kazan nasıl oynanır'}, headers=tok(s, 'p1'))
    assert r.status_code == 200 and r.json()['intent'] == 'chance'
    h = client.get('/api/assistant/history', params={'player_id': 'p1'}, headers=tok(s, 'p1')).json()
    assert h['turns'][-1]['role'] == 'assistant'


# ───────────── Elite 80 ─────────────
def test_elite_structure_expands_to_80_without_changing_first_30():
    from app.services.phase4_service import DEFAULT_PHASE4_CONFIG
    base = DEFAULT_PHASE4_CONFIG['elite']
    th30 = elite_thresholds(base)
    assert len(th30) == 30 and th30 == base['thresholds']
    th80 = elite_thresholds({**base, 'max_level': 80})
    assert len(th80) == 80 and th80[:30] == base['thresholds']
    assert all(b > a for a, b in zip(th80, th80[1:]))
    assert elite_thresholds({**base, 'max_level': 500})[-1] == th80[-1]   # en fazla 80
    assert any(t['to'] == 80 for t in base['tiers'])
