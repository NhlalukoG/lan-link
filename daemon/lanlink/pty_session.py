"""One login-shell PTY bridged to a WebSocket."""

from __future__ import annotations

import fcntl
import json
import os
import pty
import select
import signal
import struct
import subprocess
import termios
import threading
import time
from pathlib import Path

from .websocket import OP_BINARY, OP_CLOSE, OP_PING, OP_PONG, OP_TEXT, encode_frame, read_frame

IDLE_S = 15 * 60


class PtyBridge:
    def __init__(self, sock, rfile, wfile, home: Path) -> None:
        self.sock = sock
        self.rfile = rfile
        self.wfile = wfile
        self.home = home
        self.proc: subprocess.Popen | None = None
        self.fd = -1
        self._stop = threading.Event()
        self._write_lock = threading.Lock()

    def run(self) -> None:
        shell = os.environ.get("SHELL") or "/bin/bash"
        env = os.environ.copy()
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["HOME"] = str(self.home)
        master, slave = pty.openpty()

        def _preexec() -> None:
            os.setsid()
            fcntl.ioctl(slave, termios.TIOCSCTTY, 0)

        self.proc = subprocess.Popen(
            [shell, "-l"],
            stdin=slave,
            stdout=slave,
            stderr=slave,
            cwd=str(self.home),
            env=env,
            preexec_fn=_preexec,
            close_fds=True,
        )
        os.close(slave)
        self.fd = master
        self._resize(80, 24)
        self._send_json(
            {
                "type": "status",
                "message": f"Connected · {shell} · {self.home} · pid {self.proc.pid}",
            }
        )
        reader = threading.Thread(target=self._pty_to_ws, daemon=True)
        reader.start()
        try:
            self._ws_to_pty()
        finally:
            self.close()
            reader.join(timeout=1)

    def close(self) -> None:
        self._stop.set()
        if self.fd >= 0:
            try:
                os.close(self.fd)
            except OSError:
                pass
            self.fd = -1
        if self.proc and self.proc.poll() is None:
            try:
                os.killpg(self.proc.pid, signal.SIGHUP)
            except OSError:
                try:
                    self.proc.terminate()
                except OSError:
                    pass
            try:
                self.proc.wait(timeout=1)
            except subprocess.TimeoutExpired:
                self.proc.kill()
        self.proc = None

    def _resize(self, cols: int, rows: int) -> None:
        cols = min(max(int(cols), 20), 500)
        rows = min(max(int(rows), 5), 200)
        if self.fd < 0:
            return
        winsz = struct.pack("HHHH", rows, cols, 0, 0)
        try:
            fcntl.ioctl(self.fd, termios.TIOCSWINSZ, winsz)
        except OSError:
            pass

    def _send(self, payload: bytes, opcode: int) -> None:
        frame = encode_frame(payload, opcode=opcode, mask=False)
        with self._write_lock:
            try:
                self.wfile.write(frame)
                self.wfile.flush()
            except OSError:
                self._stop.set()

    def _send_json(self, payload: dict) -> None:
        self._send(json.dumps(payload).encode("utf-8"), OP_TEXT)

    def _pty_to_ws(self) -> None:
        while not self._stop.is_set() and self.fd >= 0:
            try:
                ready, _, _ = select.select([self.fd], [], [], 0.5)
            except (OSError, ValueError):
                break
            if not ready:
                if self.proc and self.proc.poll() is not None:
                    break
                continue
            try:
                data = os.read(self.fd, 8192)
            except OSError:
                break
            if not data:
                break
            self._send(data, OP_BINARY)
        self._send_json({"type": "status", "message": "Shell exited"})
        self._stop.set()

    def _ws_to_pty(self) -> None:
        idle_deadline = time.time() + IDLE_S
        while not self._stop.is_set():
            remaining = idle_deadline - time.time()
            if remaining <= 0:
                self._send_json({"type": "status", "message": "Idle timeout"})
                break
            try:
                ready, _, _ = select.select([self.sock], [], [], min(remaining, 1.0))
            except (OSError, ValueError):
                break
            if not ready:
                continue
            try:
                frame = read_frame(self.rfile)
            except OSError:
                break
            if frame is None:
                break
            opcode, payload = frame
            idle_deadline = time.time() + IDLE_S
            if opcode == OP_CLOSE:
                break
            if opcode == OP_PING:
                self._send(payload, OP_PONG)
                continue
            if opcode == OP_PONG:
                continue
            if opcode in (OP_TEXT, OP_BINARY):
                if opcode == OP_TEXT and payload.startswith(b"{"):
                    try:
                        msg = json.loads(payload.decode("utf-8"))
                    except ValueError:
                        msg = None
                    if isinstance(msg, dict):
                        if msg.get("type") == "resize":
                            self._resize(msg.get("cols") or 80, msg.get("rows") or 24)
                            continue
                        if msg.get("type") == "ping":
                            self._send_json({"type": "pong"})
                            continue
                if self.fd >= 0:
                    try:
                        os.write(self.fd, payload)
                    except OSError:
                        break
