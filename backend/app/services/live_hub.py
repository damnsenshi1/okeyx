"""Oyuncu başına canlı hat (WebSocket) — davet, sohbet ve bildirimleri anında iter.

Tek Render örneğinde süreç içi yayın: her bağlı oyuncunun bir veya birkaç
soketi olabilir (telefon + tablet). Senkron FastAPI uçları iş parçacığı
havuzunda çalıştığı için yayın, olay döngüsüne `call_soon_threadsafe` ile
aktarılır. Bağlı olmayan oyuncuya hiçbir şey birikmez; kalıcı kayıt zaten
bildirim/sohbet geçmişindedir ve istemci yeniden bağlanınca sayfalı okur.
"""
from __future__ import annotations

import asyncio
import json
import threading
import time
from typing import Any

_lock = threading.Lock()
_loop: asyncio.AbstractEventLoop | None = None
# player_id -> {queue_id: asyncio.Queue}
_subs: dict[str, dict[int, asyncio.Queue]] = {}
_last_seen: dict[str, float] = {}
_seq = 0


def attach_loop(loop: asyncio.AbstractEventLoop) -> None:
    global _loop
    _loop = loop


def subscribe(player_id: str) -> tuple[int, asyncio.Queue]:
    global _seq
    q: asyncio.Queue = asyncio.Queue(maxsize=200)
    with _lock:
        _seq += 1
        sid = _seq
        _subs.setdefault(player_id, {})[sid] = q
        _last_seen[player_id] = time.time()
    return sid, q


def unsubscribe(player_id: str, sid: int) -> None:
    with _lock:
        rows = _subs.get(player_id)
        if rows is not None:
            rows.pop(sid, None)
            if not rows:
                _subs.pop(player_id, None)
        _last_seen[player_id] = time.time()


def is_online(player_id: str) -> bool:
    with _lock:
        return bool(_subs.get(player_id))


def online_ids() -> set[str]:
    with _lock:
        return {pid for pid, rows in _subs.items() if rows}


def online_count() -> int:
    return len(online_ids())


def _put(q: asyncio.Queue, payload: str) -> None:
    try:
        q.put_nowait(payload)
    except asyncio.QueueFull:
        # Yavaş istemci: en eski olayı at, yenisini koy (donma yok).
        try:
            q.get_nowait()
            q.put_nowait(payload)
        except Exception:
            pass


def publish(player_ids: Any, event: dict) -> int:
    """Olayı verilen oyunculara iter. Gönderilen soket sayısını döner."""
    if isinstance(player_ids, str):
        player_ids = [player_ids]
    payload = json.dumps(event, ensure_ascii=False, default=str)
    with _lock:
        queues = [q for pid in set(player_ids) for q in _subs.get(pid, {}).values()]
    if not queues:
        return 0
    loop = _loop
    for q in queues:
        if loop is not None and loop.is_running():
            try:
                if _in_loop(loop):
                    _put(q, payload)
                else:
                    loop.call_soon_threadsafe(_put, q, payload)
            except RuntimeError:
                pass
        else:
            _put(q, payload)
    return len(queues)


def broadcast(event: dict, exclude: set[str] | None = None) -> int:
    ids = online_ids() - (exclude or set())
    return publish(ids, event)


def _in_loop(loop: asyncio.AbstractEventLoop) -> bool:
    try:
        return asyncio.get_running_loop() is loop
    except RuntimeError:
        return False


def reset_for_tests() -> None:
    with _lock:
        _subs.clear()
        _last_seen.clear()
