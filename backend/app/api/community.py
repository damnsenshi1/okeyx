"""Topluluk uçları: canlı hat (WebSocket), global/kulüp sohbeti, şikâyet ve
destek merkezi, roller. Her uç oyuncu oturum anahtarıyla doğrulanır; yetkiler
sunucudaki topluluk merkezinde kontrol edilir (istemciye güvenilmez)."""
from __future__ import annotations

from app.core.player_names import is_auto

import time

import asyncio
from typing import Any

from fastapi import APIRouter, Header, HTTPException, WebSocket, WebSocketDisconnect
from pydantic import BaseModel, Field

from app.services import live_hub
from app.services.account_store import STORE
from app.services.community import (APPEAL_STATUSES, COMPLAINT_CATEGORIES, COMPLAINT_STATUSES, PERMISSIONS,
                                     SANCTION_LABELS, SANCTION_PRESETS, TICKET_CATEGORIES, TICKET_STATUSES, Community,
                                     CommunityError)

router = APIRouter(tags=['community'])


def _svc() -> Community:
    from app.api import account as acc
    return Community(acc.STORE)


def _store():
    from app.api import account as acc
    return acc.STORE


def _auth(pid: str, token: str | None) -> None:
    st = _store()
    if not st.ready:
        raise HTTPException(503, 'storage_unavailable')
    if not st.get(pid):
        raise HTTPException(404, 'account_not_found')
    if not st.verify(pid, token):
        raise HTTPException(401, 'invalid_account_token')


def _run(fn, *a, **kw) -> Any:
    try:
        return fn(*a, **kw)
    except CommunityError as e:
        raise HTTPException(e.status, e.code)


def _active(pid: str, token: str | None) -> Community:
    _auth(pid, token)
    svc = _svc()
    if svc.active_sanctions(pid).get('banned'):
        raise HTTPException(403, 'account_banned')
    return svc


# ───────────────────────────── canlı hat ─────────────────────────────
@router.websocket('/live/ws')
async def live_ws(ws: WebSocket, player_id: str = '', token: str = ''):
    token = ws.headers.get('x-account-token') or token
    st = _store()
    if not player_id or not st.get(player_id) or not st.verify(player_id, token):
        await ws.close(code=4401)
        return
    await ws.accept()
    live_hub.attach_loop(asyncio.get_running_loop())
    sid, q = live_hub.subscribe(player_id)
    try:
        STORE.touch_presence(player_id)
    except Exception:
        pass
    await ws.send_json({'type': 'hello', 'online': live_hub.online_count()})

    async def pump():
        while True:
            payload = await q.get()
            await ws.send_text(payload)

    sender = asyncio.create_task(pump())
    try:
        while True:
            msg = await ws.receive_text()
            if msg == 'ping':
                await ws.send_text('pong')
                try:
                    STORE.touch_presence(player_id)
                except Exception:
                    pass
    except (WebSocketDisconnect, RuntimeError):
        pass
    finally:
        sender.cancel()
        live_hub.unsubscribe(player_id, sid)


# ───────────────────────────── sohbet ─────────────────────────────
class ChatPostIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    text: str = Field('', max_length=600)
    reply_to: str = Field('', max_length=40)
    sticker: str = Field('', max_length=24)


class ChatDeleteIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    channel: str = Field(..., pattern='^(global|club)$')
    message_id: str = Field(..., max_length=40)
    reason: str = Field('', max_length=200)


class ChatClearIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    channel: str = Field(..., pattern='^(global|club)$')


class ChatDeleteManyIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    channel: str = Field(..., pattern='^(global|club)$')
    message_ids: list[str] = Field(..., min_length=1, max_length=50)


class ChatReportIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    channel: str = Field(..., pattern='^(global|club|dm)$')
    message_id: str = Field(..., max_length=40)
    category: str = Field('chat', max_length=24)
    text: str = Field('', max_length=400)


@router.get('/chat/global')
def global_history(player_id: str, before: str = '', limit: int = 30, x_account_token: str | None = Header(None)):
    svc = _active(player_id, x_account_token)
    return _run(svc.global_history, player_id, before, limit)


@router.post('/chat/global')
def global_post(body: ChatPostIn, x_account_token: str | None = Header(None)):
    svc = _active(body.player_id, x_account_token)
    return _run(svc.global_post, body.player_id, body.text, body.reply_to, body.sticker)


@router.get('/chat/club')
def club_history(player_id: str, before: str = '', limit: int = 30, x_account_token: str | None = Header(None)):
    svc = _active(player_id, x_account_token)
    return _run(svc.club_history, player_id, before, limit)


@router.post('/chat/club')
def club_post(body: ChatPostIn, x_account_token: str | None = Header(None)):
    svc = _active(body.player_id, x_account_token)
    return _run(svc.club_post, body.player_id, body.text, body.reply_to, body.sticker)


class ClubOfficerIn(BaseModel):
    player_id: str
    target_id: str
    officer: bool = True


@router.post('/chat/club/officer')
def club_officer(body: ClubOfficerIn, x_account_token: str | None = Header(None)):
    svc = _active(body.player_id, x_account_token)
    return _run(svc.club_set_officer, body.player_id, body.target_id, body.officer)


@router.post('/chat/delete')
def chat_delete(body: ChatDeleteIn, x_account_token: str | None = Header(None)):
    svc = _active(body.player_id, x_account_token)
    return _run(svc.delete_message, body.player_id, body.channel, body.message_id, body.reason)


@router.post('/chat/delete-many')
def chat_delete_many(body: ChatDeleteManyIn, x_account_token: str | None = Header(None)):
    svc = _active(body.player_id, x_account_token)
    return _run(svc.delete_messages, body.player_id, body.channel, body.message_ids)


@router.post('/chat/clear')
def chat_clear(body: ChatClearIn, x_account_token: str | None = Header(None)):
    svc = _active(body.player_id, x_account_token)
    return _run(svc.clear_chat, body.player_id, body.channel)


@router.post('/chat/report')
def chat_report(body: ChatReportIn, x_account_token: str | None = Header(None)):
    svc = _active(body.player_id, x_account_token)
    return _run(svc.report_message, body.player_id, body.channel, body.message_id, body.category, body.text)


# ───────────────────────────── OkeyX Asistan ─────────────────────────────
class AssistantIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    text: str = Field(..., min_length=1, max_length=500)


def _assistant_run(fn, *a):
    from app.services.assistant import AssistantError
    try:
        return fn(*a)
    except AssistantError as e:
        raise HTTPException(e.status, e.code)


@router.post('/assistant/message')
def assistant_message(body: AssistantIn, x_account_token: str | None = Header(None)):
    # Banlı oyuncu da cezasını sorabilmeli: yalnız oturum doğrulanır.
    _auth(body.player_id, x_account_token)
    from app.services.assistant import Assistant
    return _assistant_run(Assistant(_store()).reply, body.player_id, body.text)


@router.get('/assistant/history')
def assistant_history(player_id: str, x_account_token: str | None = Header(None)):
    _auth(player_id, x_account_token)
    from app.services.assistant import Assistant
    return Assistant(_store()).history(player_id)


@router.post('/assistant/reset')
def assistant_reset(body: AssistantIn, x_account_token: str | None = Header(None)):
    _auth(body.player_id, x_account_token)
    from app.services.assistant import Assistant
    return Assistant(_store()).reset(body.player_id)


@router.get('/chat/meta')
def chat_meta():
    """Çıkartmalar ve hazır mesajlar (herkese açık, sabit katalog)."""
    return _svc().chat_meta()


# ───────────────────────────── özel mesaj ─────────────────────────────
class DmSendIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    to_id: str = Field(..., max_length=80)
    text: str = Field('', max_length=800)
    reply_to: str = Field('', max_length=40)
    sticker: str = Field('', max_length=24)


class DmTargetIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    other_id: str = Field(..., max_length=80)
    message_id: str = Field('', max_length=40)


class DmDeleteManyIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    other_id: str = Field(..., max_length=80)
    message_ids: list[str] = Field(..., min_length=1, max_length=50)


class DmPrefIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    pref: str = Field(..., pattern='^(everyone|friends|nobody)$')


@router.get('/dm/conversations')
def dm_conversations(player_id: str, x_account_token: str | None = Header(None)):
    svc = _active(player_id, x_account_token)
    return _run(svc.dm_conversations, player_id)


@router.get('/dm/history')
def dm_history(player_id: str, other_id: str, before: str = '', limit: int = 40, x_account_token: str | None = Header(None)):
    svc = _active(player_id, x_account_token)
    return _run(svc.dm_history, player_id, other_id, before, limit)


@router.post('/dm/send')
def dm_send(body: DmSendIn, x_account_token: str | None = Header(None)):
    svc = _active(body.player_id, x_account_token)
    return _run(svc.dm_send, body.player_id, body.to_id, body.text, body.reply_to, body.sticker)


@router.post('/dm/delete')
def dm_delete(body: DmTargetIn, x_account_token: str | None = Header(None)):
    svc = _active(body.player_id, x_account_token)
    return _run(svc.dm_delete, body.player_id, body.other_id, body.message_id)


@router.post('/dm/delete-many')
def dm_delete_many(body: DmDeleteManyIn, x_account_token: str | None = Header(None)):
    svc = _active(body.player_id, x_account_token)
    return _run(svc.dm_delete_many, body.player_id, body.other_id, body.message_ids)


@router.post('/dm/clear')
def dm_clear(body: DmTargetIn, x_account_token: str | None = Header(None)):
    svc = _active(body.player_id, x_account_token)
    return _run(svc.dm_clear, body.player_id, body.other_id)


@router.post('/dm/hide')
def dm_hide(body: DmTargetIn, x_account_token: str | None = Header(None)):
    svc = _active(body.player_id, x_account_token)
    return _run(svc.dm_hide, body.player_id, body.other_id)


@router.post('/dm/pref')
def dm_pref(body: DmPrefIn, x_account_token: str | None = Header(None)):
    svc = _active(body.player_id, x_account_token)
    return _run(svc.dm_set_pref, body.player_id, body.pref)


# ───────────────────────────── ceza itirazı (oyuncu) ─────────────────────────────
class AppealIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    sanction_id: str = Field(..., max_length=40)
    text: str = Field(..., min_length=10, max_length=800)


@router.post('/appeals')
def appeal_file(body: AppealIn, x_account_token: str | None = Header(None)):
    # Banlı oyuncu da itiraz edebilmeli: yalnız oturum doğrulanır.
    _auth(body.player_id, x_account_token)
    return _run(_svc().appeal_file, body.player_id, body.sanction_id, body.text)


@router.get('/appeals/mine')
def appeals_mine(player_id: str, x_account_token: str | None = Header(None)):
    _auth(player_id, x_account_token)
    svc = _svc()
    return {'appeals': svc.appeals_mine(player_id), 'active': svc.active_sanctions(player_id), 'statuses': APPEAL_STATUSES,
            'labels': SANCTION_LABELS}


# ───────────────────────────── şikâyet (oyuncu) ─────────────────────────────
class ComplaintIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    target_id: str = Field(..., max_length=80)
    category: str = Field('other', max_length=24)
    text: str = Field('', max_length=600)
    room_id: str | None = Field(None, max_length=64)
    # Kanıt: oyuncunun yazdığı açıklama + isteğe bağlı mesaj kimlikleri.
    evidence_note: str = Field('', max_length=600)
    message_ids: list[str] = Field(default_factory=list, max_length=10)
    source: str = Field('player', max_length=24)


@router.post('/complaints')
def file_complaint(body: ComplaintIn, x_account_token: str | None = Header(None)):
    _auth(body.player_id, x_account_token)
    ev = {}
    if body.evidence_note.strip():
        ev['note'] = body.evidence_note
    if body.message_ids:
        ev['message_ids'] = [m[:40] for m in body.message_ids]
    src = body.source if body.source in ('player', 'profile', 'table', 'search', 'chat', 'dm') else 'player'
    return _run(_svc().file_complaint, body.player_id, body.target_id, body.category, body.text, body.room_id, src, '', ev or None)


@router.get('/complaints/meta')
def complaint_meta():
    return {'categories': COMPLAINT_CATEGORIES, 'statuses': COMPLAINT_STATUSES,
            'ticket_categories': TICKET_CATEGORIES, 'ticket_statuses': TICKET_STATUSES}


# ───────────────────────────── destek (oyuncu) ─────────────────────────────
class TicketIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    category: str = Field('other', max_length=24)
    subject: str = Field('', max_length=80)
    text: str = Field(..., min_length=5, max_length=1200)
    order_id: str = Field('', max_length=64)
    complaint_id: str = Field('', max_length=24)


class TicketReplyIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    ticket_id: str = Field(..., max_length=24)
    text: str = Field(..., min_length=1, max_length=1200)


@router.post('/tickets')
def open_ticket(body: TicketIn, x_account_token: str | None = Header(None)):
    _auth(body.player_id, x_account_token)
    return _run(_svc().open_ticket, body.player_id, body.category, body.subject, body.text, body.order_id, body.complaint_id)


@router.get('/tickets/mine')
def my_tickets(player_id: str, x_account_token: str | None = Header(None)):
    _auth(player_id, x_account_token)
    return _svc().my_tickets(player_id)


@router.post('/tickets/reply')
def player_reply(body: TicketReplyIn, x_account_token: str | None = Header(None)):
    _auth(body.player_id, x_account_token)
    return _run(_svc().player_reply, body.player_id, body.ticket_id, body.text)


# ───────────────────────────── yönetim ─────────────────────────────
class StaffOpIn(BaseModel):
    actor_id: str = Field(..., max_length=80)
    op: str = Field(..., max_length=40)
    target: str = Field('', max_length=80)
    value: str = Field('', max_length=1200)
    status: str = Field('', max_length=24)
    reason: str = Field('', max_length=600)
    minutes: int = 0
    amount: int = 0
    currency: str = Field('', max_length=16)
    rank: int = 0
    perms: list[str] = Field(default_factory=list)


def _staff(actor: str, token: str | None) -> Community:
    svc = _active(actor, token)
    if not svc.me(actor)['enabled']:
        raise HTTPException(403, 'staff_permission_denied')
    return svc


@router.get('/staff2/summary')
def staff_summary(actor_id: str, x_account_token: str | None = Header(None)):
    svc = _staff(actor_id, x_account_token)
    return svc.staff_summary(actor_id)


@router.get('/staff2/complaints')
def staff_complaints(actor_id: str, status: str = '', category: str = '', assignee: str = '', q: str = '', target: str = '',
                     x_account_token: str | None = Header(None)):
    svc = _staff(actor_id, x_account_token)
    return _run(svc.list_complaints, actor_id, status, category, assignee, q, target)


@router.get('/staff2/complaints/{cid}')
def staff_complaint(cid: str, actor_id: str, x_account_token: str | None = Header(None)):
    svc = _staff(actor_id, x_account_token)
    return _run(svc.complaint_detail, actor_id, cid)


@router.get('/staff2/tickets')
def staff_tickets(actor_id: str, status: str = '', category: str = '', assignee: str = '', q: str = '', player: str = '',
                  x_account_token: str | None = Header(None)):
    svc = _staff(actor_id, x_account_token)
    return _run(svc.list_tickets, actor_id, status, category, assignee, q, player)


@router.get('/staff2/tickets/{tid}')
def staff_ticket(tid: str, actor_id: str, x_account_token: str | None = Header(None)):
    svc = _staff(actor_id, x_account_token)
    return _run(svc.ticket_detail, actor_id, tid)


@router.get('/staff2/risk')
def staff_risk(actor_id: str, x_account_token: str | None = Header(None)):
    """Hile/kötüye kullanma şüphesi: tek yönlü altın akan ikililer ve çok hesaplı cihazlar."""
    svc = _staff(actor_id, x_account_token)
    _run(svc.require, actor_id, 'players.view')
    from app.services.account_store import STORE
    return {'pairs': STORE.suspicious_pairs(100), 'devices': STORE.multi_account_devices(100), 'integrity': STORE.integrity_flagged(100)}


@router.get('/staff2/roles')
def staff_roles(actor_id: str, x_account_token: str | None = Header(None)):
    svc = _staff(actor_id, x_account_token)
    out = _run(svc.role_catalog, actor_id)
    out['staff'] = _run(svc.staff_list, actor_id)
    return out


@router.get('/staff2/audit')
def staff_audit(actor_id: str, actor: str = '', action: str = '', limit: int = 200, x_account_token: str | None = Header(None)):
    svc = _staff(actor_id, x_account_token)
    if actor:
        return {'rows': _run(svc.staff_history, actor_id, actor, limit)}
    return {'rows': _run(svc.audit_log, actor_id, limit, action)}


@router.get('/staff2/sanctions')
def staff_sanctions(actor_id: str, player_id: str, x_account_token: str | None = Header(None)):
    svc = _staff(actor_id, x_account_token)
    return {'rows': _run(svc.sanction_history, actor_id, player_id), 'active': svc.active_sanctions(player_id)}


@router.post('/staff2/op')
def staff_op(body: StaffOpIn, x_account_token: str | None = Header(None)):
    """Tek giriş noktası: her işlem sunucuda yetki + rütbe kontrolünden geçer."""
    svc = _staff(body.actor_id, x_account_token)
    a, t = body.actor_id, body.target
    ops = {
        'complaint_assign': lambda: svc.complaint_assign(a, t, body.value or None),
        'complaint_note': lambda: svc.complaint_note(a, t, body.value),
        'complaint_status': lambda: svc.complaint_status(a, t, body.status, body.reason),
        'ticket_assign': lambda: svc.ticket_assign(a, t, body.value or None),
        'ticket_reply': lambda: svc.staff_reply(a, t, body.value, body.status or 'awaiting_reply'),
        'ticket_note': lambda: svc.ticket_note(a, t, body.value),
        'ticket_status': lambda: svc.ticket_status(a, t, body.status, body.reason),
        'ticket_transactions': lambda: svc.ticket_transactions(a, t),
        'ticket_wallet': lambda: svc.ticket_wallet_adjust(a, t, body.currency, body.amount, body.reason),
        'sanction': lambda: svc.sanction(a, t, body.status, body.minutes, body.reason, body.value),
        'appeal_accept': lambda: svc.appeal_decide(a, t, True, body.reason),
        'appeal_reject': lambda: svc.appeal_decide(a, t, False, body.reason),
        'set_role': lambda: svc.set_role(a, t, body.value or None),
        'save_role': lambda: svc.save_custom_role(a, t or None, body.value, body.rank, body.perms),
        'delete_role': lambda: svc.delete_custom_role(a, t),
    }
    fn = ops.get(body.op)
    if not fn:
        raise HTTPException(400, 'unknown_op')
    return _run(fn)


@router.get('/staff2/permissions')
def permission_catalog():
    return {'permissions': PERMISSIONS, 'sanction_types': SANCTION_LABELS, 'sanction_presets': SANCTION_PRESETS,
            'appeal_statuses': APPEAL_STATUSES}


@router.get('/staff2/appeals')
def staff_appeals(actor_id: str, status: str = '', x_account_token: str | None = Header(None)):
    svc = _staff(actor_id, x_account_token)
    return {'appeals': _run(svc.appeals_list, actor_id, status), 'statuses': APPEAL_STATUSES}


@router.get('/staff2/player/{player_id}')
def staff_player(player_id: str, actor_id: str, x_account_token: str | None = Header(None)):
    """Oyuncu dosyası: hesap, bakiye hareketleri, satın almalar, transferler, oyunlar,
    şikâyetler, cezalar, itirazlar, destek talepleri ve denetim kaydı."""
    svc = _staff(actor_id, x_account_token)
    return _run(svc.player_dossier, actor_id, player_id)


@router.get('/staff2/search')
def staff_search(actor_id: str, q: str, x_account_token: str | None = Header(None)):
    """Yönetici araması: oyuncu ID'si, iç kimlik ya da isim; test hesapları da görünür."""
    svc = _staff(actor_id, x_account_token)
    _run(svc.require, actor_id, 'players.view')
    q = (q or '').strip()
    if len(q) < 2:
        return {'players': []}
    st = _store()
    ql = q.casefold()
    pub = q.upper()
    rows = []
    with st._lock:
        for pid, a in st._data.get('accounts', {}).items():
            name = str(a.get('name') or '').casefold()
            if pid == q or str(a.get('public_id') or '').upper() == pub or ql in name:
                rows.append({'id': pid, 'public_id': a.get('public_id'), 'name': a.get('name'), 'level': int(a.get('level', 1) or 1),
                             'coins': int(a.get('chips', 0) or 0), 'diamonds': int(a.get('diamonds', 0) or 0),
                             'is_guest': bool(a.get('is_guest')), 'searchable': st.searchable(a), 'online': live_hub.is_online(pid),
                             'sanctions': svc.active_sanctions(pid)})
            if len(rows) >= 50:
                break
    return {'players': rows}


# ───────────────────────────── toplu oyuncu işlemleri ─────────────────────────────
def _player_row(st, svc, pid: str, a: dict) -> dict:
    stats = a.get('stats') or {}
    return {'id': pid, 'public_id': a.get('public_id'), 'name': a.get('name'), 'level': int(a.get('level', 1) or 1),
            'coins': int(a.get('chips', 0) or 0), 'is_guest': bool(a.get('is_guest')), 'emulator': bool(a.get('emulator')),
            'games': int(stats.get('games', 0) or 0), 'created_at': int(a.get('created_at', 0) or 0),
            'last_seen': int(a.get('last_seen', 0) or 0), 'has_email': bool(a.get('email')),
            'friends': len(a.get('friends') or []), 'role': svc.role_of(pid), 'online': live_hub.is_online(pid),
            'searchable': st.searchable(a), 'sanctions': svc.active_sanctions(pid)}


def _is_idle_guest(a: dict) -> bool:
    """Kimliği belirsiz, oynamayan misafir: e-postasız, arkadaşsız, en fazla 2 oyun,
    satın alması yok ve hesabı açıldıktan sonra 1 saatten kısa kullanılmış."""
    if not a.get('is_guest') or a.get('email') or (a.get('friends') or []) or (a.get('purchase_history') or []):
        return False
    games = int((a.get('stats') or {}).get('games', 0) or 0)
    used = int(a.get('last_seen', 0) or 0) - int(a.get('created_at', 0) or 0)
    return games <= 2 and used < 3600


@router.get('/staff2/players')
def staff_players_list(actor_id: str, filter: str = 'all', q: str = '', limit: int = 200, x_account_token: str | None = Header(None)):
    """Toplu işlem için oyuncu listesi. filter: all | guest_idle | emulator | named_oyuncu."""
    svc = _staff(actor_id, x_account_token)
    _run(svc.require, actor_id, 'players.view')
    st = _store()
    ql = (q or '').strip().casefold()
    rows = []
    with st._lock:
        for pid, a in st._data.get('accounts', {}).items():
            if filter == 'guest_idle' and not _is_idle_guest(a):
                continue
            if filter == 'emulator' and not a.get('emulator'):
                continue
            if filter == 'named_oyuncu' and not is_auto(a.get('name')):
                continue
            if ql and ql not in str(a.get('name') or '').casefold() and ql not in str(a.get('public_id') or '').casefold():
                continue
            rows.append(_player_row(st, svc, pid, a))
    rows.sort(key=lambda r: -r['created_at'])
    return {'players': rows[:max(1, min(1000, int(limit)))], 'total': len(rows)}


class StaffBulkIn(BaseModel):
    actor_id: str
    op: str
    targets: list[str] = Field(default_factory=list)
    reason: str = ''
    minutes: int = 0


@router.post('/staff2/bulk')
def staff_bulk(body: StaffBulkIn, x_account_token: str | None = Header(None)):
    """Seçili oyunculara tek seferde işlem: delete | ban | unban | mute | unmute.
    Her hedef ayrı ayrı yetki + rütbe kontrolünden geçer; yetkili hesaplar ve
    kendin atlanır. Satın alma makbuzları ve denetim kayıtları silinmez."""
    svc = _staff(body.actor_id, x_account_token)
    targets = list(dict.fromkeys(t for t in body.targets if t))[:300]
    if body.op not in ('delete', 'ban', 'unban', 'mute', 'unmute'):
        raise HTTPException(400, 'invalid_bulk_op')
    reason = (body.reason or 'Toplu yönetim işlemi').strip()[:160]
    results = []
    if body.op == 'delete':
        from app.services.phase4_service import Phase4Service
        p4 = Phase4Service(_store())
        for t in targets:
            if svc.role_of(t):
                results.append({'id': t, 'ok': False, 'code': 'cannot_delete_staff'})
                continue
            try:
                out = p4.staff_delete_account(body.actor_id, t, reason)
                results.append({'id': t, 'ok': bool(out.get('ok')), 'code': out.get('code')})
            except PermissionError:
                raise HTTPException(403, 'staff_permission_denied')
    else:
        for t in targets:
            try:
                svc.sanction(body.actor_id, t, body.op, int(body.minutes or 0), reason)
                results.append({'id': t, 'ok': True})
            except CommunityError as e:
                if e.code == 'staff_permission_denied':
                    raise HTTPException(403, e.code)
                results.append({'id': t, 'ok': False, 'code': e.code})
    done = sum(1 for r in results if r['ok'])
    return {'ok': True, 'done': done, 'failed': len(results) - done, 'results': results}


# ───────────────────────────── sesli sohbet sinyali ─────────────────────────────
# WebRTC teklif/yanıt/ICE mesajları kendi canlı hattımızdan iletilir (Supabase
# Realtime aboneliği bazı cihazlarda kurulamıyor, ses hiç bağlanmıyordu).
class VoiceSignalIn(BaseModel):
    player_id: str
    room_id: str
    to: str = ''
    data: dict = Field(default_factory=dict)


class VoiceSignalBatchIn(BaseModel):
    player_id: str
    room_id: str
    to: str = ''
    data: list[dict] = Field(default_factory=list, max_length=24)


@router.post('/live/voice')
def voice_signal(body: VoiceSignalIn, x_account_token: str | None = Header(None)):
    _auth(body.player_id, x_account_token)
    from app.api.game import ROOM_META
    m = ROOM_META.get(body.room_id) or {}
    seated = {str(p) for p in (m.get('player_ids') or {}).values() if p}
    if body.player_id not in seated:
        raise HTTPException(403, 'not_at_table')
    if len(str(body.data)) > 12000:
        raise HTTPException(413, 'signal_too_large')
    targets = [body.to] if body.to else sorted(seated - {body.player_id})
    targets = [t for t in targets if t in seated and t != body.player_id]
    sent = live_hub.publish(targets, {'type': 'voice_signal', 'room_id': body.room_id, 'from': body.player_id, 'to': body.to, 'data': body.data})
    return {'ok': True, 'delivered': sent}


@router.post('/live/voice/batch')
def voice_signal_batch(body: VoiceSignalBatchIn, x_account_token: str | None = Header(None)):
    """Batch ICE candidates from one caller; keep the event format understood by old clients."""
    _auth(body.player_id, x_account_token)
    from app.api.game import ROOM_META
    m = ROOM_META.get(body.room_id) or {}
    seated = {str(p) for p in (m.get('player_ids') or {}).values() if p}
    if body.player_id not in seated:
        raise HTTPException(403, 'not_at_table')
    if not body.data or len(str(body.data)) > 12000:
        raise HTTPException(413, 'signal_batch_too_large')
    if any(row.get('type') != 'candidate' or not row.get('candidate') for row in body.data):
        raise HTTPException(400, 'invalid_signal_batch')
    targets = [body.to] if body.to else sorted(seated - {body.player_id})
    targets = [t for t in targets if t in seated and t != body.player_id]
    # Publish individual, backwards-compatible voice_signal events in order.
    delivered = 0
    for data in body.data:
        delivered += live_hub.publish(targets, {
            'type': 'voice_signal', 'room_id': body.room_id,
            'from': body.player_id, 'to': body.to, 'data': data,
        })
    return {'ok': True, 'delivered': delivered, 'signals': len(body.data)}


@router.post('/live/voice/diag')
def voice_diag(body: VoiceSignalIn, x_account_token: str | None = Header(None)):
    """Sesli sohbet tanı kaydı: gerçek cihazlarda bağlantının kurulup kurulmadığı
    ve hangi yoldan (doğrudan / aracı TURN) geçtiği. Son 300 kayıt tutulur."""
    _auth(body.player_id, x_account_token)
    st = _store()
    allowed = ('state', 'peer', 'local', 'remote', 'proto', 'relay_cands', 'srflx_cands', 'host_cands', 'turn_servers', 'mic',
               'in_tracks', 'out_tracks', 'bytes_in', 'packets_in', 'lost_in', 'level_in', 'bytes_out', 'remote_tracks', 'remote_enabled')
    row = {k: body.data.get(k) for k in allowed if k in body.data}
    row.update({'at': int(time.time()), 'player': body.player_id[:8], 'room': body.room_id[:12]})
    with st._lock:
        rows = st._data.setdefault('voice_diag', [])
        rows.append(row)
        del rows[:-300]
        st._save()
    return {'ok': True}
