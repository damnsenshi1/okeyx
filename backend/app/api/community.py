"""Topluluk uçları: canlı hat (WebSocket), global/kulüp sohbeti, şikâyet ve
destek merkezi, roller. Her uç oyuncu oturum anahtarıyla doğrulanır; yetkiler
sunucudaki topluluk merkezinde kontrol edilir (istemciye güvenilmez)."""
from __future__ import annotations

import asyncio
from typing import Any

from fastapi import APIRouter, Header, HTTPException, WebSocket, WebSocketDisconnect
from pydantic import BaseModel, Field

from app.services import live_hub
from app.services.account_store import STORE
from app.services.community import (COMPLAINT_CATEGORIES, COMPLAINT_STATUSES, PERMISSIONS, TICKET_CATEGORIES,
                                     TICKET_STATUSES, Community, CommunityError)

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
    text: str = Field(..., max_length=400)


class ChatDeleteIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    channel: str = Field(..., pattern='^(global|club)$')
    message_id: str = Field(..., max_length=40)
    reason: str = Field('', max_length=200)


class ChatReportIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    channel: str = Field(..., pattern='^(global|club)$')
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
    return _run(svc.global_post, body.player_id, body.text)


@router.get('/chat/club')
def club_history(player_id: str, before: str = '', limit: int = 30, x_account_token: str | None = Header(None)):
    svc = _active(player_id, x_account_token)
    return _run(svc.club_history, player_id, before, limit)


@router.post('/chat/club')
def club_post(body: ChatPostIn, x_account_token: str | None = Header(None)):
    svc = _active(body.player_id, x_account_token)
    return _run(svc.club_post, body.player_id, body.text)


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


@router.post('/chat/report')
def chat_report(body: ChatReportIn, x_account_token: str | None = Header(None)):
    svc = _active(body.player_id, x_account_token)
    return _run(svc.report_message, body.player_id, body.channel, body.message_id, body.category, body.text)


# ───────────────────────────── şikâyet (oyuncu) ─────────────────────────────
class ComplaintIn(BaseModel):
    player_id: str = Field(..., max_length=80)
    target_id: str = Field(..., max_length=80)
    category: str = Field('other', max_length=24)
    text: str = Field('', max_length=600)
    room_id: str | None = Field(None, max_length=64)


@router.post('/complaints')
def file_complaint(body: ComplaintIn, x_account_token: str | None = Header(None)):
    _auth(body.player_id, x_account_token)
    return _run(_svc().file_complaint, body.player_id, body.target_id, body.category, body.text, body.room_id, 'player')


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
    return {'permissions': PERMISSIONS}


# ───────────────────────────── sesli sohbet sinyali ─────────────────────────────
# WebRTC teklif/yanıt/ICE mesajları kendi canlı hattımızdan iletilir (Supabase
# Realtime aboneliği bazı cihazlarda kurulamıyor, ses hiç bağlanmıyordu).
class VoiceSignalIn(BaseModel):
    player_id: str
    room_id: str
    to: str = ''
    data: dict = Field(default_factory=dict)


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
