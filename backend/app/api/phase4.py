from __future__ import annotations

import logging
import secrets
from fastapi import APIRouter, Header, HTTPException
import hashlib
import hmac
from pydantic import BaseModel, Field

from app.core.config import settings
from app.services.account_store import STORE
from app.services.phase4_service import Phase4Service

router = APIRouter(tags=["phase4"])


def _svc() -> Phase4Service:
    return Phase4Service(STORE)


def _require(player_id: str, token: str | None) -> None:
    if not STORE.ready:
        raise HTTPException(503, "storage_unavailable")
    if not STORE.get(player_id):
        raise HTTPException(404, "account_not_found")
    if not STORE.verify(player_id, token):
        raise HTTPException(401, "invalid_account_token")


def _require_active(player_id: str, token: str | None) -> None:
    """Banlı hesap mağaza ve şans salonunu kullanamaz."""
    _require(player_id, token)
    if _svc().active_sanctions(player_id).get("banned"):
        raise HTTPException(403, "account_banned")


def _admin(key: str | None) -> None:
    if not settings.admin_enabled:
        raise HTTPException(503, "admin_disabled")
    if not key or not secrets.compare_digest(key.encode("utf-8"), settings.admin_key.encode("utf-8")):
        raise HTTPException(401, "admin_key_invalid")


class ItemIn(BaseModel):
    player_id: str
    item_id: str


class PurchaseTestIn(BaseModel):
    player_id: str
    sku: str
    receipt_id: str
    amount_minor: int
    currency: str = "TRY"


class RefundIn(BaseModel):
    provider: str = "test"
    receipt_id: str
    reason: str = "refund"


class PassClaimIn(BaseModel):
    player_id: str
    level: int
    premium: bool = False


class PassTaskIn(BaseModel):
    player_id: str
    task_id: str


class AdStartIn(BaseModel):
    player_id: str
    reward_kind: str = "coins"


class AdProblemIn(BaseModel):
    player_id: str
    code: str = Field(default="", max_length=40)
    detail: str = Field(default="", max_length=600)


class AdClaimIn(BaseModel):
    player_id: str
    token: str


class SideGameIn(BaseModel):
    player_id:str
    game:str
    choice:int|None=None
    wager:int|None=None
    use_voucher:bool=False
    action:str|None=None
    challenge_id:str|None=None
    active_lines:list[int]|None=None


class VoiceIn(BaseModel):
    player_id: str
    enabled: bool | None = None
    mute_player_id: str | None = None
    muted: bool | None = None


class ModReportIn(BaseModel):
    player_id: str
    target_id: str
    reason: str = "other"
    room_id: str | None = None
    source: str = "voice"


class ConfigPatchIn(BaseModel):
    patch: dict
    actor: str = "admin"

class LiveEventIn(BaseModel):
    id: str | None = None
    title: str
    subtitle: str = ""
    starts_at: int | None = None
    ends_at: int | None = None
    enabled: bool = True
    kind: str = "seasonal"
    config: dict = {}
    actor: str = "admin"
    image_url: str = ""
    featured: bool = False
    mode: str = "all"
    requirements: dict = {}
    max_claims: int = 0
    tasks: list = []

class StaffRewardConfigIn(BaseModel):
    actor_id:str
    config:dict={}

class StaffSanctionIn(BaseModel):
    actor_id:str;player_id:str;sanction_type:str;duration_minutes:int=0;reason:str=""
class StaffWalletIn(BaseModel):
    actor_id:str;player_id:str;currency:str;amount:int;reason:str=""
class StaffRtpIn(BaseModel):
    actor_id:str;game:str;percent:float;event_title:str=""

@router.get("/phase4/{player_id}/hub")
def phase4_hub(player_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    return _svc().hub(player_id)


@router.post("/phase4/store/buy")
def phase4_buy(body: ItemIn, x_account_token: str | None = Header(None)):
    _require_active(body.player_id, x_account_token)
    return _svc().buy_cosmetic(body.player_id, body.item_id)


async def _cosmetics_changed(player_id: str) -> None:
    """Kozmetik değişikliği anında yansır: oyuncunun kendisi, arkadaşları ve
    bulunduğu masalar canlı bildirim alır (sohbet, profil, masa koltuğu)."""
    try:
        from app.services import live_hub
        from app.services.community import Community
        a = STORE.get(player_id) or {}
        ev = {"type": "cosmetics_changed", "player_id": player_id, "cosmetics": Community(STORE).cosmetics_of(player_id),
              "equipped": a.get("equipped") or {}}
        live_hub.publish([player_id, *(a.get("friends") or [])], ev)
        from app.api.game import refresh_player_rooms
        await refresh_player_rooms([player_id])
    except Exception:
        pass


@router.post("/phase4/store/equip")
async def phase4_equip(body: ItemIn, x_account_token: str | None = Header(None)):
    _require(body.player_id, x_account_token)
    out = _svc().equip(body.player_id, body.item_id)
    if out.get("ok"):
        await _cosmetics_changed(body.player_id)
    return out


@router.post("/phase4/vip/{player_id}/daily")
def phase4_vip_daily(player_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    return _svc().claim_vip_daily(player_id)


@router.post("/phase4/vip/{player_id}/gift")
def phase4_vip_gift(player_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    return _svc().claim_vip_gifts(player_id)

@router.post("/phase4/event/{player_id}/{event_id}/claim")
def phase4_event_claim(player_id: str, event_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    return _svc().claim_live_event(player_id, event_id)


@router.post("/phase4/pass/task")
def phase4_pass_task(body: PassTaskIn, x_account_token: str | None = Header(None)):
    _require(body.player_id, x_account_token)
    return _svc().claim_pass_task(body.player_id, body.task_id)


@router.post("/phase4/pass/{player_id}/claim-all")
def phase4_pass_claim_all(player_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    return _svc().claim_pass_all(player_id)


@router.post("/phase4/pass/claim")
def phase4_pass_claim(body: PassClaimIn, x_account_token: str | None = Header(None)):
    _require(body.player_id, x_account_token)
    return _svc().claim_pass_level(body.player_id, body.level, body.premium)


@router.get("/phase4/side-games/catalog")
def phase4_side_catalog():
    return _svc().side_game_catalog()


@router.post("/phase4/side-games/play")
def phase4_side_play(body: SideGameIn, x_account_token: str | None = Header(None)):
    _require_active(body.player_id, x_account_token)
    return _svc().play_side_game(body.player_id,body.game,body.choice,body.wager,body.use_voucher,body.action,body.challenge_id,body.active_lines)


class SlotRoomIn(BaseModel):
    player_id: str
    text: str = ""


@router.post("/phase4/slot/room/join")
def slot_room_join(body: SlotRoomIn, x_account_token: str | None = Header(None)):
    """Sosyal slot salonu: boş yeri olan odaya oturur (yoksa yeni oda)."""
    _require_active(body.player_id, x_account_token)
    from app.services import slot_rooms
    svc = _svc()
    with svc.store._lock:
        a = svc._ensure_account(body.player_id)
        svc._salon_ensure(a)
        out = slot_rooms.join(body.player_id, a)
        out["ranking"] = slot_rooms.ranking(svc._global(), body.player_id)
    return out


@router.get("/phase4/slot/room")
def slot_room_state(player_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    from app.services import slot_rooms
    svc = _svc()
    out = slot_rooms.snapshot(player_id)
    out["ranking"] = slot_rooms.ranking(svc._global(), player_id)
    return out


@router.post("/phase4/slot/room/leave")
def slot_room_leave(body: SlotRoomIn, x_account_token: str | None = Header(None)):
    _require(body.player_id, x_account_token)
    from app.services import slot_rooms
    slot_rooms.leave(body.player_id)
    return {"ok": True}


@router.post("/phase4/slot/room/chat")
def slot_room_chat(body: SlotRoomIn, x_account_token: str | None = Header(None)):
    _require_active(body.player_id, x_account_token)
    from app.services import slot_rooms
    from app.services.phase4_service import Phase4Service
    san = Phase4Service(STORE).active_sanctions(body.player_id)
    if san.get("muted") or san.get("chat_locked"):
        return {"ok": False, "code": "account_muted"}
    text = body.text
    try:
        from app.api.game import _moderate_chat_text
        text = _moderate_chat_text(text)
    except Exception as e:  # moderasyon reddi
        code = getattr(e, "detail", None) or "message_rejected"
        return {"ok": False, "code": str(code)}
    return slot_rooms.chat(body.player_id, text)


@router.post("/phase4/slot/rank/claim")
def slot_rank_claim(body: SlotRoomIn, x_account_token: str | None = Header(None)):
    _require_active(body.player_id, x_account_token)
    from app.services import slot_rooms
    svc = _svc()
    with svc.store._lock:
        a = svc._ensure_account(body.player_id)
        svc._salon_ensure(a)
        out = slot_rooms.claim_rank_prize(svc._global(), body.player_id, a)
        if out.get("ok"):
            svc.store._save()
    return out


@router.post("/phase4/salon/claim/{player_id}")
def phase4_salon_claim(player_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    return _svc().salon_claim(player_id)


@router.post("/phase4/ads/transition/{player_id}")
def phase4_ad_transition(player_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    return _svc().match_transition_ad(player_id)


@router.post("/phase4/ads/start")
def phase4_ad_start(body: AdStartIn, x_account_token: str | None = Header(None)):
    _require(body.player_id, x_account_token)
    return _svc().start_ad_session(body.player_id, body.reward_kind)


@router.post("/phase4/ads/problem")
def phase4_ad_problem(body: AdProblemIn, x_account_token: str | None = Header(None)):
    """Reklam açılmadığında Google'ın verdiği sebebi sunucu kaydına yazar; ödül vermez."""
    _require(body.player_id, x_account_token)
    clean = lambda text: " ".join("".join(c if c.isprintable() else " " for c in text).split())
    logging.getLogger("okeyx").warning("ad_problem code=%s detail=%s", clean(body.code), clean(body.detail))
    return {"ok": True}


@router.post("/phase4/ads/claim")
def phase4_ad_claim(body: AdClaimIn, x_account_token: str | None = Header(None)):
    _require(body.player_id, x_account_token)
    return _svc().claim_ad_reward(body.player_id, body.token)


@router.post("/phase4/voice")
def phase4_voice(body: VoiceIn, x_account_token: str | None = Header(None)):
    _require(body.player_id, x_account_token)
    return _svc().set_voice(body.player_id, body.enabled, body.mute_player_id, body.muted)


@router.post("/phase4/moderation/report")
def phase4_mod_report(body: ModReportIn, x_account_token: str | None = Header(None)):
    _require(body.player_id, x_account_token)
    return _svc().moderate_report(body.player_id, body.target_id, body.reason, body.room_id, body.source)


class GoogleVerifyIn(BaseModel):
    player_id: str
    product_id: str
    purchase_token: str


_GOOGLE_CLIENT = None


def _google_client():
    global _GOOGLE_CLIENT
    if not settings.google_play_service_account_json:
        raise HTTPException(503, "billing_not_configured")
    if _GOOGLE_CLIENT is None:
        from app.services.google_play import GooglePlayClient, GooglePlayError
        try:
            _GOOGLE_CLIENT = GooglePlayClient(settings.google_play_service_account_json, settings.android_package)
        except GooglePlayError:
            raise HTTPException(503, "billing_not_configured")
    return _GOOGLE_CLIENT


@router.post("/phase4/store/google-verify")
def phase4_google_verify(body: GoogleVerifyIn, x_account_token: str | None = Header(None)):
    """Gerçek satın alma: Google'a sorulur, katalogdaki ürün/tutar uygulanır, aynı sipariş iki kez işlenmez."""
    _require(body.player_id, x_account_token)
    from app.services.google_play import GooglePlayError, price_hint_to_minor
    client = _google_client()
    svc = _svc()
    product = next((x for x in svc._global()["config"].get("billing_products", []) if x["sku"] == body.product_id), None)
    if not product:
        from app.services.phase4_service import DEFAULT_PHASE4_CONFIG
        product = next((x for x in DEFAULT_PHASE4_CONFIG.get("billing_products", []) if x["sku"] == body.product_id), None)
    if not product:
        raise HTTPException(404, "sku_not_found")
    subscription = product.get("kind") == "subscription" or body.product_id == "okeyx.elite.monthly"
    try:
        data = (client.verify_subscription(body.product_id, body.purchase_token) if subscription
                else client.verify_product(body.product_id, body.purchase_token))
    except GooglePlayError as exc:
        raise HTTPException(402, exc.code)
    external_ids = data.get("externalAccountIdentifiers") or {}
    bound_account = (external_ids.get("obfuscatedExternalAccountId") if isinstance(external_ids, dict) else None) or data.get("obfuscatedExternalAccountId")
    order_id = str(data.get("orderId") or "")
    expected_account = hashlib.sha256(body.player_id.encode("utf-8")).hexdigest()
    if bound_account and not hmac.compare_digest(str(bound_account), expected_account):
        raise HTTPException(403, "purchase_account_mismatch")
    if not bound_account:
        prior = svc._global().get("receipts", {}).get(f"google_play:{order_id}")
        if not prior or prior.get("player_id") != body.player_id:
            raise HTTPException(403, "purchase_account_binding_required")
    out = svc.grant_verified_purchase(
        body.player_id, body.product_id, order_id,
        price_hint_to_minor(str(product.get("price_hint", ""))), "TRY", "google_play",
        elite_expiry_epoch=data.get("expiryEpoch") if subscription else None,
    )
    if out.get("ok"):
        try:
            if subscription:
                client.acknowledge_subscription(body.product_id, body.purchase_token)
            else:
                client.acknowledge(body.product_id, body.purchase_token)
        except Exception:
            pass  # Google 3 gün içinde tekrar sorar; hediye zaten bir kez verildi
    return out


@router.post("/phase4/dev/verify-purchase")
def phase4_dev_purchase(body: PurchaseTestIn, x_account_token: str | None = Header(None)):
    _require(body.player_id, x_account_token)
    if not settings.allow_test_billing:
        raise HTTPException(403, "test_billing_disabled")
    return _svc().grant_verified_purchase(body.player_id, body.sku, body.receipt_id, body.amount_minor, body.currency, "test")


@router.get("/phase4/staff/{player_id}/me")
def staff_me(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token);return _svc().staff_me(player_id)

@router.get("/phase4/staff/{player_id}/snapshot")
def staff_snapshot(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token);svc=_svc()
    try:svc.require_staff(player_id,"moderate")
    except PermissionError:raise HTTPException(403,"staff_permission_denied")
    return {"ok":True,"staff":svc.staff_me(player_id),**svc.admin_snapshot()}

@router.get("/phase4/staff/{player_id}/players")
def staff_players(player_id:str,q:str="",x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    try:return {"ok":True,"players":_svc().staff_search_players(player_id,q)}
    except PermissionError:raise HTTPException(403,"staff_permission_denied")

@router.post("/phase4/staff/reward-config")
def staff_reward_config(body:StaffRewardConfigIn,x_account_token:str|None=Header(None)):
    _require(body.actor_id,x_account_token)
    try:return _svc().staff_reward_config(body.actor_id,body.config)
    except PermissionError as e:raise HTTPException(403,str(e))

class StaffFaqIn(BaseModel):
    actor_id:str
    rows:list[dict]=[]

@router.get("/phase4/staff/assistant-faq")
def staff_assistant_faq(actor_id:str,x_account_token:str|None=Header(None)):
    """Asistan hazır soru-cevapları (taslaklar dahil) — yönetim paneli için."""
    _require(actor_id,x_account_token)
    try:_svc().require_staff(actor_id,"staff")
    except PermissionError as e:raise HTTPException(403,str(e))
    from app.services.assistant import Assistant
    return {"ok":True,"rows":Assistant(STORE).faq()}

@router.post("/phase4/staff/assistant-faq")
def staff_assistant_faq_save(body:StaffFaqIn,x_account_token:str|None=Header(None)):
    _require(body.actor_id,x_account_token)
    try:_svc().require_staff(body.actor_id,"staff")
    except PermissionError as e:raise HTTPException(403,str(e))
    from app.services.assistant import Assistant
    rows=Assistant(STORE).set_faq(body.rows)
    _svc()._global()["admin_audit"].append({"actor":body.actor_id,"action":"assistant_faq_update","count":len(rows),"created_at":int(__import__('time').time())})
    return {"ok":True,"rows":rows}

@router.post("/phase4/staff/elite")
def staff_elite(body:StaffRewardConfigIn,x_account_token:str|None=Header(None)):
    """OkeyX Elite: puan oranı (1 TL başına) ve 30 seviye eşiği."""
    _require(body.actor_id,x_account_token)
    try:return _svc().staff_set_elite(body.actor_id,body.config)
    except PermissionError as e:raise HTTPException(403,str(e))
    except ValueError as e:raise HTTPException(400,str(e))

@router.post("/phase4/staff/sanction")
def staff_sanction(body:StaffSanctionIn,x_account_token:str|None=Header(None)):
    _require(body.actor_id,x_account_token)
    try:return _svc().staff_sanction(body.actor_id,body.player_id,body.sanction_type,body.duration_minutes,body.reason)
    except PermissionError:raise HTTPException(403,"staff_permission_denied")

class StaffDeleteIn(BaseModel):
    actor_id:str;player_id:str;reason:str=""

@router.post("/phase4/staff/delete-account")
def staff_delete_account(body:StaffDeleteIn,x_account_token:str|None=Header(None)):
    _require(body.actor_id,x_account_token)
    try:return _svc().staff_delete_account(body.actor_id,body.player_id,body.reason)
    except PermissionError:raise HTTPException(403,"staff_permission_denied")

@router.post("/phase4/staff/wallet")
def staff_wallet(body:StaffWalletIn,x_account_token:str|None=Header(None)):
    _require(body.actor_id,x_account_token)
    try:return _svc().staff_adjust_wallet(body.actor_id,body.player_id,body.currency,body.amount,body.reason)
    except PermissionError:raise HTTPException(403,"staff_permission_denied")

class StaffPatchIn(BaseModel):
    actor_id: str
    target: str = ""
    patch: dict = {}

@router.get("/phase4/staff/{player_id}/market")
def staff_market(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    try:return _svc().staff_market(player_id)
    except PermissionError:raise HTTPException(403,"staff_permission_denied")

@router.post("/phase4/staff/cosmetic")
def staff_cosmetic(body:StaffPatchIn,x_account_token:str|None=Header(None)):
    _require(body.actor_id,x_account_token)
    try:return _svc().staff_update_cosmetic(body.actor_id,body.target,body.patch)
    except PermissionError:raise HTTPException(403,"staff_permission_denied")

@router.get("/phase4/staff/{player_id}/cosmetics")
def staff_cosmetics(player_id:str,x_account_token:str|None=Header(None)):
    _require(player_id,x_account_token)
    try:return _svc().staff_cosmetics(player_id)
    except PermissionError:raise HTTPException(403,"staff_permission_denied")

class StaffGrantIn(BaseModel):
    actor_id: str
    player_id: str
    item_id: str
    reason: str = ""

@router.post("/phase4/staff/grant-cosmetic")
def staff_grant_cosmetic(body:StaffGrantIn,x_account_token:str|None=Header(None)):
    _require(body.actor_id,x_account_token)
    try:return _svc().staff_grant_cosmetic(body.actor_id,body.player_id,body.item_id,body.reason)
    except PermissionError:raise HTTPException(403,"staff_permission_denied")

@router.post("/phase4/staff/product")
def staff_product(body:StaffPatchIn,x_account_token:str|None=Header(None)):
    _require(body.actor_id,x_account_token)
    try:return _svc().staff_update_product(body.actor_id,body.target,body.patch)
    except PermissionError:raise HTTPException(403,"staff_permission_denied")

@router.post("/phase4/staff/economy")
def staff_economy(body:StaffPatchIn,x_account_token:str|None=Header(None)):
    _require(body.actor_id,x_account_token)
    try:return _svc().staff_update_economy(body.actor_id,body.patch)
    except PermissionError:raise HTTPException(403,"staff_permission_denied")

class MediaIn(BaseModel):
    actor_id: str
    kind: str
    filename: str = Field(..., max_length=120)
    data_b64: str = Field(..., max_length=1_500_000)


@router.post("/phase4/staff/media")
def staff_media_upload(body: MediaIn, x_account_token: str | None = Header(None)):
    """Ürün görseli/sesi/animasyonu yükle (madde 23); dönen adres ürüne yazılır."""
    _require(body.actor_id, x_account_token)
    svc = _svc()
    try: svc.require_staff(body.actor_id, "economy")
    except PermissionError: raise HTTPException(403, "staff_permission_denied")
    from app.services import store_media as SM
    try:
        out = SM.upload(body.kind, body.filename, body.data_b64)
    except SM.MediaError as e:
        return {"ok": False, "code": e.code}
    try: svc._audit(body.actor_id, "store_media_upload", kind=body.kind, url=out["url"], bytes=out["bytes"])
    except Exception: pass
    return {"ok": True, **out}


class BroadcastIn(BaseModel):
    actor_id: str
    title: str
    body: str
    audience: str = "all"
    send_at: float | None = None


@router.get("/phase4/staff/{player_id}/broadcasts")
def staff_broadcasts(player_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    try: _svc().require_staff(player_id, "staff")
    except PermissionError: raise HTTPException(403, "staff_permission_denied")
    from app.services import broadcasts as BC
    return BC.listing(_svc().store)


@router.post("/phase4/staff/broadcasts")
def staff_broadcast_create(body: BroadcastIn, x_account_token: str | None = Header(None)):
    _require(body.actor_id, x_account_token)
    svc = _svc()
    try: svc.require_staff(body.actor_id, "staff")
    except PermissionError: raise HTTPException(403, "staff_permission_denied")
    from app.services import broadcasts as BC
    out = BC.create(svc.store, body.actor_id, body.title, body.body, body.audience, body.send_at)
    if out.get("ok"):
        try: svc._audit(body.actor_id, "broadcast_create", id=out["broadcast"]["id"], audience=body.audience, title=out["broadcast"]["title"])
        except Exception: pass
    return out


@router.post("/phase4/staff/broadcasts/{bid}/cancel")
def staff_broadcast_cancel(bid: str, actor_id: str, x_account_token: str | None = Header(None)):
    _require(actor_id, x_account_token)
    svc = _svc()
    try: svc.require_staff(actor_id, "staff")
    except PermissionError: raise HTTPException(403, "staff_permission_denied")
    from app.services import broadcasts as BC
    return BC.cancel(svc.store, bid)


@router.post("/phase4/staff/rtp")
def staff_rtp(body:StaffRtpIn,x_account_token:str|None=Header(None)):
    _require(body.actor_id,x_account_token)
    try:return _svc().staff_set_rtp(body.actor_id,body.game,body.percent,body.event_title)
    except PermissionError:raise HTTPException(403,"staff_permission_denied")

@router.put("/phase4/staff/live-events")
def staff_event(body:LiveEventIn,actor_id:str,x_account_token:str|None=Header(None)):
    _require(actor_id,x_account_token);svc=_svc()
    try:svc.require_staff(actor_id,"events")
    except PermissionError:raise HTTPException(403,"staff_permission_denied")
    return svc.admin_upsert_live_event(body.model_dump(exclude_none=True),actor_id)

@router.delete("/phase4/staff/live-events/{event_id}")
def staff_event_delete(event_id:str,actor_id:str,x_account_token:str|None=Header(None)):
    _require(actor_id,x_account_token);svc=_svc()
    try:svc.require_staff(actor_id,"events")
    except PermissionError:raise HTTPException(403,"staff_permission_denied")
    return svc.admin_delete_live_event(event_id,actor_id)

@router.post("/phase4/admin/refund")
def phase4_admin_refund(body: RefundIn, x_admin_key: str | None = Header(None)):
    _admin(x_admin_key)
    return _svc().refund_purchase(body.provider, body.receipt_id, body.reason)


@router.get("/phase4/admin/snapshot")
def phase4_admin_snapshot(x_admin_key: str | None = Header(None)):
    _admin(x_admin_key)
    return _svc().admin_snapshot()


@router.get("/phase4/admin/ops")
def phase4_admin_ops(x_admin_key: str | None = Header(None)):
    """Canlı sağlık: oda/oyuncu sayısı, hata ve yavaş istek sayaçları, depolama durumu."""
    _admin(x_admin_key)
    from app.core.observability import snapshot
    from app.api import game as G
    from app.services.account_store import STORE
    humans = sum(1 for rid, r in list(G.ROOMS.items()) for seat, pid in (G.ROOM_META.get(rid, {}).get('player_ids') or {}).items() if pid and not r.state.players[int(seat)].bot)
    return {
        'rooms': len(G.ROOMS),
        'active_rooms': sum(1 for r in G.ROOMS.values() if r.state.started and not r.state.match_finished),
        'seated_humans': humans,
        'accounts': len(STORE._data.get('accounts', {})),
        'storage': STORE.remote_status(),
        **snapshot(),
    }


@router.patch("/phase4/admin/config")
def phase4_admin_config(body: ConfigPatchIn, x_admin_key: str | None = Header(None)):
    _admin(x_admin_key)
    return {"ok": True, "config": _svc().update_config(body.patch, body.actor)}

@router.get("/phase4/admin/live-events")
def phase4_admin_live_events(x_admin_key: str | None = Header(None)):
    _admin(x_admin_key)
    return {"ok": True, "events": _svc().admin_live_events()}


@router.put("/phase4/admin/live-events")
def phase4_admin_live_event_upsert(body: LiveEventIn, x_admin_key: str | None = Header(None)):
    _admin(x_admin_key)
    return _svc().admin_upsert_live_event(body.model_dump(exclude_none=True), body.actor)


@router.delete("/phase4/admin/live-events/{event_id}")
def phase4_admin_live_event_delete(event_id: str, actor: str = "admin", x_admin_key: str | None = Header(None)):
    _admin(x_admin_key)
    return _svc().admin_delete_live_event(event_id, actor)


# ---------------------------------------------------------------- sistem testi
class StaffSelfTestIn(BaseModel):
    actor_id: str
    games: int = 200
    push: bool = True


_SELFTEST: dict = {'running': False, 'result': None, 'progress': 0, 'total': 0, 'started_at': 0}


def _selftest_worker(actor_id: str, games: int, push: bool) -> None:
    import time as _t
    import random as _r
    from app.services import selftest as st
    checks: list[dict] = []
    started = _t.time()
    try:
        # 0) Özellik testleri (kurallar, izleyici gizliliği, moderasyon, sohbet,
        # destek, mağaza, müzik, canlı hat). Gerçek veriye dokunmaz.
        try:
            from app.services.feature_selftest import run_feature_checks
            checks.extend(run_feature_checks())
        except Exception as exc:  # noqa: BLE001
            checks.append({'group': 'Sistem', 'name': 'Özellik testleri', 'ok': False, 'detail': f'{type(exc).__name__}: {str(exc)[:140]}'})
        # 0b) 4 kişi testi: 4 sanal oyuncu gerçek uçlarla maç + sosyal + eğlence
        # akışını oynar. Ayrı süreçte, geçici veriyle (canlı veriye dokunmaz).
        try:
            from app.services import sim4
            sim = sim4.run_isolated(timeout=180)
            for r in sim.get('results', []):
                checks.append({'group': '4 Kişi Testi • ' + str(r.get('group', '')), 'name': r.get('name', ''), 'ok': r.get('status') == sim4.PASS,
                               'detail': f"{r.get('status')} — {r.get('detail', '')}"})
            if not sim.get('results'):
                checks.append({'group': '4 Kişi Testi', 'name': 'Simülasyon', 'ok': False, 'detail': str(sim.get('code') or sim.get('stderr', ''))[:200]})
        except Exception as exc:  # noqa: BLE001
            checks.append({'group': '4 Kişi Testi', 'name': 'Simülasyon', 'ok': False, 'detail': f'{type(exc).__name__}: {str(exc)[:140]}'})
        # 1) Botlarla maç simülasyonu (canlı masalara dokunmaz). Her maçtan sonra
        # kısa mola: testi çalıştırmak gerçek oyuncuların hamlelerini bekletmesin.
        base = _r.randrange(1, 9_000_000)
        played = passed = 0
        failures: list[dict] = []
        reasons: dict[str, int] = {}
        for i in range(games):
            cfg = st._CONFIGS[i % len(st._CONFIGS)]
            try:
                res = st.play_one(base + i, cfg)
            except Exception as exc:  # noqa: BLE001
                res = {'ok': False, 'seed': base + i, 'mode': st._label(cfg), 'error': f'{type(exc).__name__}: {str(exc)[:120]}'}
            played += 1
            if res.get('ok'):
                passed += 1
                reasons[str(res.get('reason') or 'bitti')] = reasons.get(str(res.get('reason') or 'bitti'), 0) + 1
            elif len(failures) < 15:
                failures.append(res)
            _SELFTEST['progress'] = played
            _t.sleep(0.02)
        checks.append({'name': f'Botlarla {games} maç', 'ok': played == passed,
                       'detail': f'{passed}/{played} sorunsuz bitti • tohum {base}', 'end_reasons': reasons, 'failures': failures})
        # 2) Depolama
        try:
            status = STORE.remote_status()
            checks.append({'name': 'Veritabanı (Supabase)', 'ok': bool(status.get('loaded')) and not status.get('error'),
                           'detail': f"{'bağlı' if status.get('enabled') else 'yerel dosya'}{(' • hata: ' + str(status.get('error'))) if status.get('error') else ''}"})
        except Exception as exc:  # noqa: BLE001
            checks.append({'name': 'Veritabanı (Supabase)', 'ok': False, 'detail': str(exc)[:120]})
        # 3) Oda kaydı (sunucu yeniden başlayınca masaların geri gelmesi)
        try:
            from app.api import game as _g
            from app.services.runtime_persistence import build_runtime_blob
            blob = build_runtime_blob(_g.ROOMS, _g.ROOM_META)
            checks.append({'name': 'Masa kaydı (yeniden başlatma koruması)', 'ok': len(blob) > 0, 'detail': f'{len(_g.ROOMS)} masa • {len(blob) // 1024} KB'})
        except Exception as exc:  # noqa: BLE001
            checks.append({'name': 'Masa kaydı (yeniden başlatma koruması)', 'ok': False, 'detail': f'{type(exc).__name__}: {str(exc)[:120]}'})
        # 4) Anlık bildirim
        if push:
            try:
                from app.api.ops_extra import fcm, push_to_player
                if not fcm():
                    checks.append({'name': 'Anlık bildirim', 'ok': False, 'detail': 'Firebase anahtarı sunucuda yok'})
                else:
                    acc = STORE.get(actor_id) or {}
                    tokens = len(acc.get('push_tokens') or [])
                    # Testi yapan uygulamada olduğu için "çevrimiçiyken push yok" kuralı atlanır.
                    sent = push_to_player(actor_id, 'OKEYX test bildirimi', 'Bu bildirimi görüyorsan anlık bildirim çalışıyor.', {'kind': 'admin'}, force=True)
                    err = getattr(fcm(), 'last_error', '')
                    checks.append({'name': 'Anlık bildirim', 'ok': sent > 0,
                                   'detail': f'{sent} cihaza gönderildi' if sent else (f'{tokens} kayıtlı cihaz var ama gönderilemedi • {err or "neden bilinmiyor"}' if tokens else 'Bu hesapta kayıtlı cihaz yok (oyunu açıp bildirim izni ver)')})
            except Exception as exc:  # noqa: BLE001
                checks.append({'name': 'Anlık bildirim', 'ok': False, 'detail': f'{type(exc).__name__}: {str(exc)[:120]}'})
    finally:
        _SELFTEST['result'] = {'checks': checks, 'seconds': round(_t.time() - started, 1), 'finished_at': int(_t.time()),
                               'ok': bool(checks) and all(c['ok'] for c in checks)}
        _SELFTEST['running'] = False


class StaffSim4In(BaseModel):
    actor_id: str


_SIM4_LOCK = __import__('threading').Lock()


@router.post("/phase4/staff/sim4")
def staff_sim4(body: StaffSim4In, x_account_token: str | None = Header(None)):
    """4 kişi testi: yalıtılmış süreçte 4 sanal oyuncu (birkaç saniye sürer)."""
    _require(body.actor_id, x_account_token)
    try:
        _svc().require_staff(body.actor_id, "moderate")
    except PermissionError:
        raise HTTPException(403, "staff_permission_denied")
    if not _SIM4_LOCK.acquire(blocking=False):
        return {'ok': False, 'code': 'sim4_running'}
    try:
        from app.services import sim4
        out = sim4.run_isolated(timeout=180)
        return {'ok': True, **out, 'report': sim4.format_report(out)}
    finally:
        _SIM4_LOCK.release()


@router.post("/phase4/staff/selftest")
def staff_selftest_start(body: StaffSelfTestIn, x_account_token: str | None = Header(None)):
    _require(body.actor_id, x_account_token)
    try:
        _svc().require_staff(body.actor_id, "moderate")
    except PermissionError:
        raise HTTPException(403, "staff_permission_denied")
    if _SELFTEST['running']:
        return {'ok': True, 'running': True, 'progress': _SELFTEST['progress'], 'total': _SELFTEST['total']}
    import threading
    import time as _t
    games = max(10, min(int(body.games), 500))
    _SELFTEST.update({'running': True, 'result': None, 'progress': 0, 'total': games, 'started_at': int(_t.time())})
    threading.Thread(target=_selftest_worker, args=(body.actor_id, games, bool(body.push)), daemon=True).start()
    return {'ok': True, 'running': True, 'progress': 0, 'total': games}


@router.get("/phase4/staff/{player_id}/selftest")
def staff_selftest_status(player_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    try:
        _svc().require_staff(player_id, "moderate")
    except PermissionError:
        raise HTTPException(403, "staff_permission_denied")
    return {'ok': True, 'running': _SELFTEST['running'], 'progress': _SELFTEST['progress'], 'total': _SELFTEST['total'], 'result': _SELFTEST['result']}


# ───────── Mağaza yönetimi ve envanter ─────────
class StoreItemIn(BaseModel):
    actor_id: str
    item: dict = {}

class StoreArchiveIn(BaseModel):
    actor_id: str
    item_id: str
    archived: bool = True

class UnequipIn(BaseModel):
    category: str


@router.get("/phase4/staff/store")
def staff_store(actor_id: str, x_account_token: str | None = Header(None)):
    _require(actor_id, x_account_token)
    try:return _svc().staff_store_list(actor_id)
    except PermissionError:raise HTTPException(403, "staff_permission_denied")


@router.post("/phase4/staff/store")
def staff_store_upsert(body: StoreItemIn, x_account_token: str | None = Header(None)):
    _require(body.actor_id, x_account_token)
    try:return _svc().staff_store_upsert(body.actor_id, body.item)
    except PermissionError:raise HTTPException(403, "staff_permission_denied")


@router.post("/phase4/staff/store/archive")
def staff_store_archive(body: StoreArchiveIn, x_account_token: str | None = Header(None)):
    _require(body.actor_id, x_account_token)
    try:return _svc().staff_store_archive(body.actor_id, body.item_id, body.archived)
    except PermissionError:raise HTTPException(403, "staff_permission_denied")


@router.get("/phase4/{player_id}/inventory")
def phase4_inventory(player_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    return _svc().inventory_view(player_id)


@router.post("/phase4/{player_id}/unequip")
async def phase4_unequip(player_id: str, body: UnequipIn, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    out = _svc().unequip(player_id, body.category)
    if out.get("ok"):
        await _cosmetics_changed(player_id)
    return out


@router.get("/phase4/staff/events")
def staff_events(actor_id: str, x_account_token: str | None = Header(None)):
    _require(actor_id, x_account_token)
    svc = _svc()
    try:svc.require_staff(actor_id, "events")
    except PermissionError:raise HTTPException(403, "staff_permission_denied")
    g = svc._global()
    stats = g.get("event_stats", {})
    import time as _t
    now = int(_t.time())
    rows = []
    for ev in g.get("live_events", []):
        state = "active" if ev.get("enabled", True) and int(ev.get("starts_at", 0) or 0) <= now < int(ev.get("ends_at", 0) or 0) else ("ended" if int(ev.get("ends_at", 0) or 0) <= now else ("scheduled" if ev.get("enabled", True) else "disabled"))
        rows.append({**ev, "state": state, "stats": stats.get(str(ev.get("id")), {"claims": 0, "coins": 0, "diamonds": 0})})
    return {"ok": True, "events": rows, "archive": list(reversed(g.get("event_archive", [])))[:50]}
