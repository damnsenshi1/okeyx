"""§10-14, §20-21, §24-25: roller, cezalar, şikâyet/ticket merkezi, sohbetler."""
import time

import pytest
from fastapi.testclient import TestClient

from app.api import account as acc_api
from app.main import app
from app.services import live_hub
from app.services.account_store import AccountStore
from app.services.community import Community, CommunityError

client = TestClient(app)


@pytest.fixture()
def env(tmp_path, monkeypatch):
    s = AccountStore(tmp_path / 'c.json')
    for pid in ('own', 'adm', 'mod', 'sup', 'p1', 'p2', 'p3'):
        s.ensure(pid, pid.upper(), None, None, is_guest=False)
    s._save()
    monkeypatch.setattr(acc_api, 'STORE', s)
    roles = s._data.setdefault('phase4', {}).setdefault('staff_roles', {})
    roles.update({'own': 'owner', 'adm': 'admin', 'mod': 'moderator', 'sup': 'support'})
    Community._rate.clear(); Community._last_text.clear()
    live_hub.reset_for_tests()
    return s, Community(s)


def tok(s, pid):
    return {'x-account-token': s.get(pid)['session_token']}


# ── roller ──
def test_no_self_escalation_and_rank_rules(env):
    s, c = env
    with pytest.raises(CommunityError) as e:
        c.set_role('adm', 'adm', 'owner')
    assert e.value.code == 'cannot_change_own_role'
    with pytest.raises(CommunityError):
        c.set_role('adm', 'p1', 'owner')          # owner verilemez
    with pytest.raises(CommunityError):
        c.set_role('adm', 'own', None)            # üst rütbeye dokunamaz
    with pytest.raises(CommunityError):
        c.set_role('mod', 'p1', 'moderator')      # rol yetkisi yok
    assert c.set_role('adm', 'p1', 'moderator')['ok']
    assert c.role_of('p1') == 'moderator'
    assert c.set_role('own', 'p1', None)['ok'] and c.role_of('p1') is None
    acts = [x['action'] for x in c.audit_log('own')]
    assert acts.count('role_change') == 2


def test_custom_role_cannot_grant_missing_permission(env):
    s, c = env
    with pytest.raises(CommunityError):
        c.save_custom_role('adm', None, 'Süper', 50, ['accounts.delete'])  # adminde yok
    out = c.save_custom_role('adm', None, 'Sohbet Bekçisi', 20, ['chat.moderate', 'sanction.warn'])
    c.set_role('adm', 'p2', out['role'])
    assert c.perms_of('p2') == {'chat.moderate', 'sanction.warn'}
    with pytest.raises(CommunityError):
        c.sanction('p2', 'p1', 'mute', 10, 'x')     # susturma yetkisi yok
    assert c.sanction('p2', 'p1', 'warn', 0, 'uyarı')['ok']


def test_staff_list_and_history(env):
    s, c = env
    c.sanction('mod', 'p1', 'warn', 0, 'dil')
    rows = c.staff_list('own')
    assert {r['id'] for r in rows} >= {'own', 'adm', 'mod', 'sup'}
    hist = c.staff_history('own', 'mod')
    assert hist and hist[0]['action'] == 'warn'


# ── cezalar ──
def test_moderator_can_mute_but_not_ban_and_not_staff(env):
    s, c = env
    assert c.sanction('mod', 'p1', 'mute', 30, 'küfür')['ok']
    with pytest.raises(CommunityError):
        c.sanction('mod', 'p1', 'ban', 0, 'x')
    with pytest.raises(CommunityError):
        c.sanction('mod', 'adm', 'mute', 10, 'x')     # üst rütbe
    with pytest.raises(CommunityError):
        c.sanction('mod', 'p1', 'mute', 10, '')       # gerekçe zorunlu
    a = c.active_sanctions('p1')
    assert a['muted'] and a['mute']['permanent'] is False and a['mute']['ends_at'] > time.time()


def test_mute_expires_automatically_and_history_kept(env):
    s, c = env
    c.sanction('mod', 'p1', 'mute', 1, 'spam')
    row = s._data['phase4']['sanctions'][-1]
    row['ends_at'] = int(time.time()) - 1
    assert not c.active_sanctions('p1')['muted']
    hist = c.sanction_history('mod', 'p1')
    assert hist[0]['state'] == 'expired' and hist[0]['actor'] == 'mod' and hist[0]['reason'] == 'spam'


def test_mute_blocks_global_club_and_unmute_restores(env):
    s, c = env
    c.sanction('mod', 'p1', 'mute', 0, 'kalıcı susturma')
    with pytest.raises(CommunityError) as e:
        c.global_post('p1', 'merhaba')
    assert e.value.code == 'account_muted'
    s.club_create('p1', 'Kahvehane')
    with pytest.raises(CommunityError):
        c.club_post('p1', 'selam')
    c.sanction('mod', 'p1', 'unmute', 0, 'af')
    assert c.global_post('p1', 'merhaba')['ok']


def test_ban_blocks_api_and_shows_on_bootstrap(env):
    s, c = env
    c.sanction('adm', 'p1', 'ban', 60, 'hile')
    r = client.get('/api/chat/global', params={'player_id': 'p1'}, headers=tok(s, 'p1'))
    assert r.status_code == 403 and r.json()['detail'] == 'account_banned'
    r = client.post('/api/account/bootstrap', json={'player_id': 'p1', 'name': 'P1', 'session_token': s.get('p1')['session_token']})
    if r.status_code == 200:
        assert r.json()['restriction']['banned'] is True


# ── şikâyet merkezi ──
def test_complaint_lifecycle_without_auto_punish(env):
    s, c = env
    cid = c.file_complaint('p1', 'p2', 'insult', 'bana küfretti')['complaint_id']
    assert not c.active_sanctions('p2')['muted']           # otomatik ceza yok
    lst = c.list_complaints('own', status='new')
    assert lst['rows'][0]['id'] == cid and lst['rows'][0]['target']['name'] == 'P2'
    c.complaint_assign('own', cid, 'mod')
    d = c.complaint_detail('mod', cid)
    assert d['status'] == 'assigned' and d['assignee'] == 'mod'
    c.complaint_note('mod', cid, 'sohbet kaydı inceleniyor')
    with pytest.raises(CommunityError):
        c.complaint_status('mod', cid, 'rejected', '')           # gerekçe şart
    c.complaint_status('mod', cid, 'rejected', 'kanıt yetersiz')
    c.complaint_status('mod', cid, 'reviewing', 'yeni kanıt')    # yeniden aç
    c.complaint_status('mod', cid, 'resolved', 'uyarı verildi')
    d = c.complaint_detail('own', cid)
    actions = [h['action'] for h in d['history']]
    assert actions == ['assign', 'note', 'status', 'reopen', 'status']
    assert d['resolution'] == 'uyarı verildi'
    with pytest.raises(CommunityError):
        c.list_complaints('p3')                                   # oyuncu göremez


def test_complaint_assign_requires_permission(env):
    s, c = env
    cid = c.file_complaint('p1', 'p2', 'spam')['complaint_id']
    with pytest.raises(CommunityError):
        c.complaint_assign('mod', cid, 'sup')                     # moderatör atayamaz
    c.complaint_assign('mod', cid, None)                          # kendine alabilir
    assert c.complaint_detail('mod', cid)['assignee'] == 'mod'


def test_target_history_shows_previous_complaints(env):
    s, c = env
    c.file_complaint('p1', 'p2', 'spam')
    cid = c.file_complaint('p3', 'p2', 'insult')['complaint_id']
    d = c.complaint_detail('own', cid)
    assert d['target_history']['complaint_count'] == 1


# ── ticket merkezi ──
def test_ticket_flow_player_and_staff(env):
    s, c = env
    tid = c.open_ticket('p1', 'balance', 'Altınım eksik', 'Dün 50 bin altınım kayboldu')['ticket_id']
    mine = c.my_tickets('p1')['rows']
    assert mine[0]['id'] == tid and mine[0]['status'] == 'new'
    c.ticket_note('sup', tid, 'iç not: işlem geçmişine bak')
    c.staff_reply('sup', tid, 'İnceliyoruz, sipariş numaranı yazar mısın?')
    v = c.my_tickets('p1')['rows'][0]
    assert v['status'] == 'awaiting_reply'
    assert all('iç not' not in m['text'] for m in v['messages'])  # dahili not oyuncuya gitmez
    c.player_reply('p1', tid, 'GPA.1234')
    assert c.my_tickets('p1')['rows'][0]['status'] == 'reviewing'
    with pytest.raises(CommunityError):
        c.ticket_status('sup', tid, 'solved', '')                 # çözüm yazılmalı
    c.ticket_status('sup', tid, 'solved', 'Düzeltildi')
    c.ticket_status('sup', tid, 'closed')
    c.ticket_status('sup', tid, 'reviewing')                      # yeniden aç
    assert c.ticket_detail('own', tid)['history'][-1]['action'] == 'reopen'


def test_wallet_change_requires_transaction_review(env):
    s, c = env
    tid = c.open_ticket('p1', 'balance', '', 'altın eksik görünüyor')['ticket_id']
    before = s.get('p1')['chips']
    with pytest.raises(CommunityError) as e:
        c.ticket_wallet_adjust('adm', tid, 'coins', 50000, 'iade düzeltmesi')
    assert e.value.code == 'review_transactions_first'
    c.ticket_transactions('adm', tid)
    out = c.ticket_wallet_adjust('adm', tid, 'coins', 50000, 'iade düzeltmesi')
    assert out['ok'] and s.get('p1')['chips'] == before + 50000
    with pytest.raises(CommunityError):
        c.ticket_wallet_adjust('sup', tid, 'coins', 1, 'destek yetkisi yok')


def test_ticket_and_complaint_are_separate_but_linked(env):
    s, c = env
    cid = c.file_complaint('p1', 'p2', 'cheat')['complaint_id']
    tid = c.open_ticket('p1', 'complaint', '', 'şikâyetimin durumu nedir', complaint_id=cid)['ticket_id']
    assert c.complaint_detail('own', cid)['linked_tickets'][0]['id'] == tid
    assert c.ticket_detail('own', tid)['linked_complaint_id'] == cid
    assert c.ticket_detail('own', tid)['status'] == 'new' and c.complaint_detail('own', cid)['status'] == 'new'


# ── sohbet ──
def test_global_chat_paging_spam_filter_and_block(env):
    s, c = env
    ids = []
    for i in range(35):
        Community._rate.clear(); Community._last_text.clear()
        ids.append(c.global_post('p1' if i % 2 else 'p2', f'mesaj {i}')['message']['id'])
    page = c.global_history('p3', limit=20)
    assert len(page['messages']) == 20 and page['has_more'] and page['messages'][-1]['text'] == 'mesaj 34'
    older = c.global_history('p3', before=page['messages'][0]['id'], limit=20)
    assert older['messages'][-1]['text'] == 'mesaj 14' and not older['has_more']
    with pytest.raises(CommunityError):
        c.global_post('p2', 'mesaj 34')                           # aynı mesaj tekrarı / hız
    Community._rate.clear()
    m = c.global_post('p3', 'amk bu ne')['message']
    assert 'amk' not in m['text']                                 # küfür maskelenir
    s._data['accounts']['p3']['blocked'] = ['p1']
    assert all(x['player_id'] != 'p1' for x in c.global_history('p3', limit=50)['messages'])


def test_message_delete_hides_but_keeps_record_and_report(env):
    s, c = env
    mid = c.global_post('p1', 'reklam sitesi')['message']['id']
    rep = c.report_message('p2', 'global', mid)
    d = c.complaint_detail('own', rep['complaint_id'])
    assert d['evidence']['message']['id'] == mid and d['source'] == 'global_chat'
    with pytest.raises(CommunityError):
        c.delete_message('p2', 'global', mid)
    c.delete_message('mod', 'global', mid, 'reklam')
    view = c.global_history('p3')['messages'][-1]
    assert view['deleted'] and view['text'] == ''
    raw = s._data['community']['global_chat'][-1]
    assert raw['text'] == 'reklam sitesi' and raw['deleted_by'] == 'mod'


def test_club_chat_members_only_and_officer_delete(env):
    s, c = env
    cid = s.club_create('p1', 'Kahvehane')['club']['id']
    s.club_join('p2', cid)
    with pytest.raises(CommunityError):
        c.club_history('p3')
    mid = c.club_post('p2', 'selam kulüp')['message']['id']
    owner_mid = c.club_post('p1', 'hoş geldin')['message']['id']
    # 20.11.24: üye başkasının mesajını silemez, kendi mesajını silebilir.
    with pytest.raises(CommunityError):
        c.delete_message('p2', 'club', owner_mid)
    assert c.delete_message('p2', 'club', mid)['own'] is True
    c.club_set_officer('p1', 'p2', True)
    h = c.club_history('p1')
    assert h['my_role'] == 'owner'
    assert any(m.get('club_role') == 'officer' for m in h['messages'] if m.get('player_id') == 'p2')
    assert c.delete_message('p2', 'club', owner_mid)['ok']


def test_live_hub_delivers_invite_notification(env):
    s, c = env
    import asyncio
    async def run():
        live_hub.attach_loop(asyncio.get_running_loop())
        sid, q = live_hub.subscribe('p2')
        s.add_notification('p2', 'Masa daveti', 'P1 seni çağırıyor', 'invite', {'room_id': 'r1'})
        msg = await asyncio.wait_for(q.get(), 1)
        live_hub.unsubscribe('p2', sid)
        return msg
    msg = asyncio.run(run())
    assert '"invite"' in msg and 'r1' in msg


def test_http_staff_endpoints_enforce_permissions(env):
    s, c = env
    cid = c.file_complaint('p1', 'p2', 'other')['complaint_id']
    r = client.get('/api/staff2/complaints', params={'actor_id': 'p3'}, headers=tok(s, 'p3'))
    assert r.status_code == 403
    r = client.get('/api/staff2/complaints', params={'actor_id': 'own'}, headers=tok(s, 'own'))
    assert r.status_code == 200 and r.json()['rows'][0]['id'] == cid
    r = client.post('/api/staff2/op', json={'actor_id': 'sup', 'op': 'sanction', 'target': 'p1', 'status': 'ban', 'reason': 'x'}, headers=tok(s, 'sup'))
    assert r.status_code == 403
    r = client.post('/api/staff2/op', json={'actor_id': 'own', 'op': 'complaint_status', 'target': cid, 'status': 'resolved', 'reason': 'tamam'}, headers=tok(s, 'own'))
    assert r.status_code == 200 and r.json()['ok']


def test_global_chat_shows_only_last_24h(env):
    s, c = env
    Community._rate.clear(); Community._last_text.clear()
    old = c.global_post('p1', 'dünkü mesaj')['message']
    # mesajı 25 saat öncesine çek (kayıt silinmez, yalnız görünmez)
    for m in c._root()['global_chat']:
        if m['id'] == old['id']:
            m['at'] = m['at'] - 25 * 3600
    Community._rate.clear(); Community._last_text.clear()
    c.global_post('p2', 'yeni mesaj')
    page = c.global_history('p3', limit=30)
    texts = [m['text'] for m in page['messages']]
    assert texts == ['yeni mesaj'] and not page['has_more']
    assert any(m['id'] == old['id'] for m in c._root()['global_chat'])
