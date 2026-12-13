"""Eğlence Köyü (evcil hayvan, çiftlik), günlük sandık ve ELITE üyelik uçları."""
from __future__ import annotations

from fastapi import APIRouter, Header
from pydantic import BaseModel

from app.api.phase4 import _require, _require_active
from app.services.account_store import STORE
from app.services.fun_world import FunWorld

router = APIRouter(tags=["fun"])


def _fw() -> FunWorld:
    return FunWorld(STORE)


class PetIn(BaseModel):
    player_id: str
    kind: str
    action: str = ""
    name: str = ""


class FarmIn(BaseModel):
    player_id: str
    slot: int | None = None
    crop: str = ""
    kind: str = ""
    friend_id: str = ""


class PlayerIn(BaseModel):
    player_id: str


class FoodIn(BaseModel):
    player_id: str
    pack_id: str = ""


@router.get("/fun/{player_id}/summary")
def fun_summary(player_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    return _fw().summary(player_id)


@router.get("/fun/{player_id}/pets")
def pets(player_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    return _fw().pets(player_id)


@router.post("/fun/pets/adopt")
def adopt(body: PetIn, x_account_token: str | None = Header(None)):
    _require_active(body.player_id, x_account_token)
    return _fw().adopt(body.player_id, body.kind, body.name)


@router.post("/fun/pets/action")
def pet_action(body: PetIn, x_account_token: str | None = Header(None)):
    _require_active(body.player_id, x_account_token)
    return _fw().pet_action(body.player_id, body.kind, body.action)


@router.post("/fun/pets/collect")
def pet_collect(body: PetIn, x_account_token: str | None = Header(None)):
    _require_active(body.player_id, x_account_token)
    return _fw().pet_collect(body.player_id, body.kind)


@router.get("/fun/{player_id}/farm")
def farm(player_id: str, owner_id: str = "", x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    owner = owner_id or player_id
    if owner != player_id and owner not in ((STORE.get(player_id) or {}).get("friends") or []):
        return {"ok": False, "code": "friends_only"}
    return _fw().farm_view(owner, viewer=player_id)


@router.get("/fun/{player_id}/neighbors")
def neighbors(player_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    return _fw().neighbors(player_id)


@router.post("/fun/farm/{op}")
def farm_op(op: str, body: FarmIn, x_account_token: str | None = Header(None)):
    _require_active(body.player_id, x_account_token)
    fw = _fw()
    if op == "plant":
        return fw.plant(body.player_id, int(body.slot if body.slot is not None else -1), body.crop)
    if op == "water":
        return fw.water(body.player_id, int(body.slot if body.slot is not None else -1))
    if op == "harvest":
        return fw.harvest(body.player_id, body.slot)
    if op == "buy_plot":
        return fw.buy_plot(body.player_id)
    if op == "buy_animal":
        return fw.buy_animal(body.player_id, body.kind)
    if op == "collect_animals":
        return fw.collect_animals(body.player_id)
    if op == "feed_animals":
        return fw.feed_animals(body.player_id, body.kind)
    if op == "help":
        return fw.help_friend(body.player_id, body.friend_id)
    return {"ok": False, "code": "farm_op_invalid"}


@router.get("/fun/{player_id}/daily-chest")
def daily_chest(player_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    return _fw().daily_chest(player_id)


@router.post("/fun/daily-chest/claim")
def claim_daily_chest(body: PlayerIn, x_account_token: str | None = Header(None)):
    _require_active(body.player_id, x_account_token)
    return _fw().claim_daily_chest(body.player_id)


@router.post("/fun/elite/daily")
def elite_daily(body: PlayerIn, x_account_token: str | None = Header(None)):
    _require_active(body.player_id, x_account_token)
    return _fw().claim_elite_daily(body.player_id)


@router.get("/fun/{player_id}/food")
def food(player_id: str, x_account_token: str | None = Header(None)):
    _require(player_id, x_account_token)
    return _fw().food(player_id)


@router.post("/fun/food/free")
def food_free(body: FoodIn, x_account_token: str | None = Header(None)):
    _require_active(body.player_id, x_account_token)
    return _fw().claim_free_food(body.player_id)


@router.post("/fun/food/chest")
def food_chest(body: FoodIn, x_account_token: str | None = Header(None)):
    _require_active(body.player_id, x_account_token)
    return _fw().claim_food_chest(body.player_id)


@router.post("/fun/food/match_seen")
def food_match_seen(body: FoodIn, x_account_token: str | None = Header(None)):
    _require_active(body.player_id, x_account_token)
    return _fw().take_match_food(body.player_id)


@router.post("/fun/food/buy")
def food_buy(body: FoodIn, x_account_token: str | None = Header(None)):
    _require_active(body.player_id, x_account_token)
    return _fw().buy_food(body.player_id, body.pack_id)
