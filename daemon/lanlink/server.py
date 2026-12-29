"""TLS HTTP + WebSocket daemon for LanLink."""

from __future__ import annotations

import json
import os
import socket
import ssl
import threading
import traceback
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

from . import __version__
from .auth import (
    AuthError,
    RateLimiter,
    SessionStore,
    current_username,
    verify_password,
    verify_password_detail,
)
from .discovery import Discovery, lan_addresses
from .files import (
    create_entry,
    download_file,
    list_directory,
    list_trash,
    move_entry,
    read_text_file,
    restore_trash,
    trash_entry,
    upload_file,
    write_text_file,
)
from .netinfo import daemon_port, hostname
from .paths import FileBrowserError, home_root
from .pty_session import PtyBridge
from .tls import config_dir, ensure_cert, fingerprint_sha256, ssl_context
from .updates import load_manifest, safe_apk_path
from .websocket import handshake_headers

MAX_JSON_BYTES = 2 * 1024 * 1024
MAX_UPLOAD_BYTES = 512 * 1024 * 1024


class LanLinkState:
    def __init__(self) -> None:
        self.sessions = SessionStore()
        self.limiter = RateLimiter()
        self.port = daemon_port()
        self.fingerprint = ""
        self.discovery: Discovery | None = None
        self._local_session = None
        self._local_lock = threading.Lock()

    def local_session(self, client_ip: str, user_agent: str):
        with self._local_lock:
            if self._local_session is None or self.sessions.get(self._local_session.token) is None:
                self._local_session = self.sessions.create(
                    current_username(),
                    client_ip,
                    user_agent or "local-gui",
                    local=True,
                )
            return self._local_session

    def write_local_token(self) -> Path:
        path = config_dir() / "local.token"
        path.write_text(self.sessions.local_token + "\n", encoding="utf-8")
        os.chmod(path, 0o600)
        return path


STATE = LanLinkState()


def _audit_login(ip: str, username: str, password_len: int, ok: bool, reason: str) -> None:
    try:
        path = config_dir() / "login.log"
        line = json.dumps(
            {
                "ip": ip,
                "username": username,
                "passwordLen": password_len,
                "ok": ok,
                "reason": reason,
                "daemonUser": current_username(),
            }
        )
        with path.open("a", encoding="utf-8") as handle:
            handle.write(line + "\n")
        os.chmod(path, 0o600)
    except OSError:
        pass


def _json_bytes(payload: dict, status: int = 200) -> tuple[int, bytes, str]:
    body = json.dumps(payload).encode("utf-8")
    return status, body, "application/json; charset=utf-8"


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = f"LanLink/{__version__}"

    def log_message(self, fmt: str, *args) -> None:
        sys_stderr = __import__("sys").stderr
        sys_stderr.write("%s - %s\n" % (self.address_string(), fmt % args))

    def _client_ip(self) -> str:
        return self.client_address[0]

    def _is_loopback(self) -> bool:
        ip = self._client_ip()
        return ip in {"127.0.0.1", "::1"}

    def _bearer(self) -> str | None:
        header = self.headers.get("Authorization", "")
        if header.lower().startswith("bearer "):
            return header[7:].strip()
        return None

    def _query(self) -> dict[str, list[str]]:
        return parse_qs(urlparse(self.path).query)

    def _query_one(self, name: str, default: str = "") -> str:
        values = self._query().get(name)
        if not values:
            return default
        return values[0]

    def _read_chunked(self, limit: int) -> bytes:
        chunks = bytearray()
        while True:
            line = self.rfile.readline(128)
            if not line:
                raise FileBrowserError("Truncated chunked body", 400)
            size_token = line.split(b";", 1)[0].strip()
            try:
                size = int(size_token, 16)
            except ValueError as exc:
                raise FileBrowserError("Invalid chunked body", 400) from exc
            if size < 0 or len(chunks) + size > limit:
                raise FileBrowserError("Request body too large", 413)
            if size == 0:
                while True:
                    trailer = self.rfile.readline(65536)
                    if trailer in (b"", b"\r\n", b"\n"):
                        break
                break
            data = self.rfile.read(size)
            if len(data) != size:
                raise FileBrowserError("Truncated chunked body", 400)
            chunks.extend(data)
            ending = self.rfile.read(2)
            if ending not in (b"\r\n", b"\n"):
                raise FileBrowserError("Invalid chunked body", 400)
        return bytes(chunks)

    def _read_body(self, limit: int) -> bytes:
        encoding = (self.headers.get("Transfer-Encoding") or "").lower()
        if "chunked" in encoding:
            return self._read_chunked(limit)
        length = int(self.headers.get("Content-Length") or "0")
        if length < 0 or length > limit:
            raise FileBrowserError("Request body too large", 413)
        if length == 0:
            return b""
        return self.rfile.read(length)

    def _read_json(self) -> dict:
        raw = self._read_body(MAX_JSON_BYTES)
        if not raw:
            return {}
        try:
            data = json.loads(raw.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError) as exc:
            raise FileBrowserError("Invalid JSON", 400) from exc
        if not isinstance(data, dict):
            raise FileBrowserError("JSON object required", 400)
        return data

    def _send(self, status: int, body: bytes, content_type: str, extra: dict | None = None) -> None:
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        if extra:
            for key, value in extra.items():
                self.send_header(key, value)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def _send_json(self, payload: dict, status: int = 200) -> None:
        status, body, ctype = _json_bytes(payload, status)
        self._send(status, body, ctype)

    def _send_file(
        self,
        path,
        content_type: str,
        extra: dict | None = None,
    ) -> None:
        size = path.stat().st_size
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(size))
        self.send_header("Cache-Control", "no-store")
        if extra:
            for key, value in extra.items():
                self.send_header(key, value)
        self.end_headers()
        if self.command == "HEAD":
            return
        with path.open("rb") as handle:
            while True:
                chunk = handle.read(64 * 1024)
                if not chunk:
                    break
                self.wfile.write(chunk)

    def _error(self, message: str, status: int) -> None:
        self._send_json({"error": message}, status)

    def _session(self):
        token = self._bearer()
        session = STATE.sessions.get(token)
        if session:
            return session
        if token and self._is_loopback() and STATE.sessions.is_local_token(token):
            return STATE.local_session(
                self._client_ip(),
                self.headers.get("User-Agent", "local-gui"),
            )
        return None

    def _require_session(self):
        session = self._session()
        if session is None:
            raise AuthError("Unauthorized", 401)
        return session

    def do_GET(self) -> None:  # noqa: N802
        self._dispatch()

    def do_POST(self) -> None:  # noqa: N802
        self._dispatch()

    def do_PUT(self) -> None:  # noqa: N802
        self._dispatch()

    def do_PATCH(self) -> None:  # noqa: N802
        self._dispatch()

    def do_DELETE(self) -> None:  # noqa: N802
        self._dispatch()

    def do_HEAD(self) -> None:  # noqa: N802
        self._dispatch()

    def _dispatch(self) -> None:
        parsed = urlparse(self.path)
        path = parsed.path
        try:
            if path == "/api/console/ws" and self.headers.get("Upgrade", "").lower() == "websocket":
                try:
                    self._handle_ws()
                except OSError:
                    self.close_connection = True
                return
            if self.command in {"GET", "HEAD"} and path == "/api/status":
                self._send_json(self._status_payload())
                return
            if self.command in {"GET", "HEAD"} and path == "/api/updates/latest":
                self._send_json(load_manifest())
                return
            if self.command in {"GET", "HEAD"} and path.startswith("/api/updates/"):
                apk_name = path.rsplit("/", 1)[-1]
                apk_path = safe_apk_path(apk_name)
                self._send_file(
                    apk_path,
                    "application/vnd.android.package-archive",
                    extra={
                        "Content-Disposition": f'attachment; filename="{apk_path.name}"',
                    },
                )
                return
            if self.command == "POST" and path == "/api/auth/login":
                self._login()
                return
            if self.command == "POST" and path == "/api/auth/logout":
                self._logout()
                return
            if self.command == "GET" and path == "/api/auth/session":
                session = self._require_session()
                self._send_json(
                    {
                        "ok": True,
                        "user": session.user,
                        "home": str(home_root()),
                        "id": session.id,
                    }
                )
                return
            if self.command == "GET" and path == "/api/sessions":
                self._require_session()
                self._send_json({"sessions": STATE.sessions.list_public()})
                return
            if self.command == "POST" and path == "/api/sessions/revoke":
                self._require_session()
                body = self._read_json()
                session_id = str(body.get("id") or "")
                if session_id == "*":
                    count = STATE.sessions.revoke_all()
                    self._send_json({"ok": True, "revoked": count})
                    return
                ok = STATE.sessions.revoke_id(session_id)
                self._send_json({"ok": ok}, 200 if ok else 404)
                return
            if self.command == "GET" and path == "/api/files":
                self._require_session()
                self._send_json(list_directory(self._query_one("path")))
                return
            if self.command == "POST" and path == "/api/files":
                self._require_session()
                body = self._read_json()
                entry = create_entry(
                    str(body.get("path") or ""),
                    str(body.get("name") or ""),
                    "directory" if body.get("kind") == "directory" else "file",
                )
                self._send_json({"entry": entry}, 201)
                return
            if self.command == "PATCH" and path == "/api/files":
                self._require_session()
                body = self._read_json()
                self._send_json(
                    move_entry(str(body.get("from") or ""), str(body.get("to") or ""))
                )
                return
            if self.command == "DELETE" and path == "/api/files":
                self._require_session()
                body = self._read_json()
                self._send_json(trash_entry(str(body.get("path") or "")))
                return
            if self.command == "GET" and path == "/api/files/content":
                self._require_session()
                self._send_json({"file": read_text_file(self._query_one("path"))})
                return
            if self.command == "PUT" and path == "/api/files/content":
                self._require_session()
                body = self._read_json()
                file_obj = write_text_file(
                    str(body.get("path") or ""),
                    str(body.get("content") if body.get("content") is not None else ""),
                    int(body.get("mtimeMs") or 0),
                )
                self._send_json({"file": file_obj})
                return
            if self.command == "GET" and path == "/api/files/trash":
                self._require_session()
                self._send_json(list_trash())
                return
            if self.command == "POST" and path == "/api/files/trash/restore":
                self._require_session()
                body = self._read_json()
                self._send_json(restore_trash(str(body.get("id") or "")))
                return
            if self.command == "GET" and path == "/api/files/download":
                self._require_session()
                abs_path, stat = download_file(self._query_one("path"))
                self._send_file(
                    abs_path,
                    "application/octet-stream",
                    extra={
                        "Content-Disposition": f'attachment; filename="{abs_path.name}"',
                        "X-File-Size": str(stat.st_size),
                    },
                )
                return
            if self.command == "PUT" and path == "/api/files/upload":
                self._require_session()
                name = self.headers.get("X-Filename") or self._query_one("name")
                parent = self._query_one("path")
                data = self._read_body(MAX_UPLOAD_BYTES)
                self._send_json({"entry": upload_file(parent, name, data)}, 201)
                return
            self._error("Not found", 404)
        except AuthError as exc:
            extra = {}
            if exc.retry_after:
                extra["Retry-After"] = str(exc.retry_after)
            status, body, ctype = _json_bytes(
                {
                    "error": exc.message,
                    **({"retryAfter": exc.retry_after} if exc.retry_after else {}),
                },
                exc.status,
            )
            self._send(status, body, ctype, extra or None)
        except FileBrowserError as exc:
            self._error(exc.message, exc.status)
        except Exception:
            traceback.print_exc()
            self._error("Internal error", 500)

    def _status_payload(self) -> dict:
        return {
            "ok": True,
            "name": "lan-link",
            "version": __version__,
            "hostname": hostname(),
            "user": current_username(),
            "home": str(home_root()),
            "port": STATE.port,
            "fingerprint": STATE.fingerprint,
            "addresses": lan_addresses(),
        }

    def _login(self) -> None:
        ip = self._client_ip()
        # Read the body first so a 429 cannot leave keep-alive bytes on the socket.
        body = self._read_json()
        STATE.limiter.check(ip)
        username = str(body.get("username") or "").strip()
        password = str(body.get("password") or "")
        if not username or not password:
            _audit_login(ip, username, len(password), False, "missing_credentials")
            raise AuthError("Username and password required", 400)
        ok, reason = verify_password_detail(username, password)
        _audit_login(ip, username, len(password), ok, reason)
        if not ok:
            STATE.limiter.fail(ip)
            raise AuthError("Invalid username or password", 401)
        STATE.limiter.success(ip)
        session = STATE.sessions.create(
            current_username(),
            ip,
            self.headers.get("User-Agent", ""),
        )
        self._send_json(
            {
                "token": session.token,
                "user": session.user,
                "home": str(home_root()),
                "fingerprint": STATE.fingerprint,
                "id": session.id,
            }
        )

    def _logout(self) -> None:
        token = self._bearer()
        if token:
            STATE.sessions.revoke_token(token)
        self._send_json({"ok": True})

    def _handle_ws(self) -> None:
        token = self._bearer() or self._query_one("token")
        session = STATE.sessions.get(token)
        if session is None and token and self._is_loopback() and STATE.sessions.is_local_token(token):
            session = STATE.local_session(self._client_ip(), "local-gui")
        if session is None:
            self._error("Unauthorized", 401)
            return
        key = self.headers.get("Sec-WebSocket-Key")
        if not key:
            self._error("Missing Sec-WebSocket-Key", 400)
            return
        self.close_connection = True
        self.wfile.write(handshake_headers(key))
        self.wfile.flush()
        bridge = PtyBridge(self.connection, self.rfile, self.wfile, home_root())
        try:
            bridge.run()
        except OSError:
            bridge.close()


class TLSServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(self, addr, handler, context: ssl.SSLContext) -> None:
        super().__init__(addr, handler)
        self.context = context

    def get_request(self):
        sock, addr = self.socket.accept()
        wrapped = self.context.wrap_socket(sock, server_side=True)
        return wrapped, addr


def serve(host: str = "0.0.0.0", port: int | None = None) -> None:
    ensure_cert()
    STATE.port = port or daemon_port()
    STATE.fingerprint = fingerprint_sha256()
    STATE.write_local_token()
    discovery = Discovery(STATE.port, hostname(), __version__)
    STATE.discovery = discovery
    discovery.start()
    httpd = TLSServer((host, STATE.port), Handler, ssl_context())
    print(f"LanLink {__version__} listening on https://{host}:{STATE.port}")
    print(f"user {current_username()} home {home_root()}")
    print(f"fingerprint {STATE.fingerprint}")
    for ip in lan_addresses():
        print(f"  https://{ip}:{STATE.port}")
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        print("\nstopping")
    finally:
        discovery.stop()
        httpd.server_close()
