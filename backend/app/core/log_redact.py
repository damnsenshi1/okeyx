"""Loglarda gizli bilgi maskeleme.

Uvicorn erişim ve WebSocket logları adresi sorgu parametreleriyle birlikte
yazar; eski istemciler masa/hesap anahtarını adreste gönderdiği için bu
değerler Render loglarına düşüyordu. Bu filtre her log satırında token,
anahtar, parola benzeri parametrelerin değerini *** ile değiştirir.
"""
from __future__ import annotations

import logging
import re

_SECRET_KEYS = r'(?:reconnect_token|account_token|seat_token|access_token|refresh_token|id_token|token|apikey|api_key|secret|credential|password|authorization)'
_PATTERN = re.compile(r'(?i)(\b' + _SECRET_KEYS + r'=)([^&\s"\'#]+)')


def redact(text: str) -> str:
    if not text or '=' not in text:
        return text
    return _PATTERN.sub(r'\1***', text)


class RedactFilter(logging.Filter):
    def filter(self, record: logging.LogRecord) -> bool:
        try:
            if isinstance(record.msg, str):
                record.msg = redact(record.msg)
            if record.args:
                if isinstance(record.args, tuple):
                    record.args = tuple(redact(a) if isinstance(a, str) else a for a in record.args)
                elif isinstance(record.args, dict):
                    record.args = {k: (redact(v) if isinstance(v, str) else v) for k, v in record.args.items()}
        except Exception:
            pass
        return True


_FILTER = RedactFilter()
_LOGGERS = ('', 'uvicorn', 'uvicorn.access', 'uvicorn.error', 'okeyx', 'fastapi', 'httpx')


def install() -> None:
    for name in _LOGGERS:
        lg = logging.getLogger(name)
        if _FILTER not in lg.filters:
            lg.addFilter(_FILTER)
        for h in lg.handlers:
            if _FILTER not in h.filters:
                h.addFilter(_FILTER)
