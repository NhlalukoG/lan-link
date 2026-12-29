"""Small helpers for bind address and request identity."""

from __future__ import annotations

import os
import socket

DEFAULT_PORT = 8743


def daemon_port() -> int:
    raw = os.environ.get("LANLINK_PORT", str(DEFAULT_PORT)).strip()
    try:
        port = int(raw)
    except ValueError:
        return DEFAULT_PORT
    return port if 1 <= port <= 65535 else DEFAULT_PORT


def hostname() -> str:
    return socket.gethostname()
