"""Boğaz Kupası ekranı, günlük bilet ve elmasla bilet uçları. Masaya giriş: /lobby/cup."""
from __future__ import annotations

from fastapi import APIRouter, Header
from pydantic import BaseModel

from app.api.phase4 import _require, _require_active
from app.services.account_store import STORE
from app.services.cup import Cup

router = APIRouter(tags=["cup"])


class CupIn(BaseModel):
    player_id: str
    pack_id: str = ""


def _heal(player_id: str) -> None:
    from app.api.game import ROOM_META, ROOMS
    run = ((STORE.get(player_id) or {}).get("cup") or {}).get("run") or {}
    room = ROOMS.get(run.get("room") or "")
    seated = player_id in (ROOM_META.get(run.get("room") or "") or {}).get("player_ids", {}).values()
    if run:
        Cup(STORE).heal(player_id, room is not None and seated)


@router.get("/cup/{player_id}")
def cup_view(player_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    _heal(player_id)
    return Cup(STORE).view(player_id)


@router.post("/cup/daily")
def cup_daily(body: CupIn, x_account_token: str | None = Header(None)):
    _require_active(body.player_id, x_account_token)
    return Cup(STORE).claim_daily(body.player_id)


@router.post("/cup/buy")
def cup_buy(body: CupIn, x_account_token: str | None = Header(None)):
    _require_active(body.player_id, x_account_token)
    return Cup(STORE).buy(body.player_id, body.pack_id)
