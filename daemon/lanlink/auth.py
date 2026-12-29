"""Linux PAM login, session tokens, and rate limiting."""

from __future__ import annotations

import ctypes
import ctypes.util
import hashlib
import hmac
import os
import pwd
import secrets
import threading
import time
from dataclasses import dataclass, field


class AuthError(Exception):
    def __init__(self, message: str, status: int = 401, retry_after: int | None = None) -> None:
        super().__init__(message)
        self.message = message
        self.status = status
        self.retry_after = retry_after


def current_username() -> str:
    return pwd.getpwuid(os.getuid()).pw_name


def _pam_authenticate(username: str, password: str) -> bool:
    libpam_name = ctypes.util.find_library("pam") or "pam"
    libpam = ctypes.CDLL(libpam_name)
    libc = ctypes.CDLL(ctypes.util.find_library("c") or "c")
    libc.malloc.restype = ctypes.c_void_p
    libc.malloc.argtypes = [ctypes.c_size_t]
    libc.calloc.restype = ctypes.c_void_p
    libc.calloc.argtypes = [ctypes.c_size_t, ctypes.c_size_t]

    pam_prompt_echo_off = 1
    pam_prompt_echo_on = 2

    class PamMessage(ctypes.Structure):
        _fields_ = [("msg_style", ctypes.c_int), ("msg", ctypes.c_char_p)]

    class PamResponse(ctypes.Structure):
        _fields_ = [("resp", ctypes.c_void_p), ("resp_retcode", ctypes.c_int)]

    conv_func = ctypes.CFUNCTYPE(
        ctypes.c_int,
        ctypes.c_int,
        ctypes.POINTER(ctypes.POINTER(PamMessage)),
        ctypes.POINTER(ctypes.POINTER(PamResponse)),
        ctypes.c_void_p,
    )

    class PamConv(ctypes.Structure):
        _fields_ = [("conv", conv_func), ("appdata_ptr", ctypes.c_void_p)]

    secret = password.encode("utf-8")
    user_bytes = username.encode("utf-8")

    @conv_func
    def conv(n_msg, messages, out_resp, _appdata):
        addr = libc.calloc(n_msg, ctypes.sizeof(PamResponse))
        if not addr:
            return 1
        array = ctypes.cast(addr, ctypes.POINTER(PamResponse))
        for i in range(n_msg):
            style = messages[i].contents.msg_style
            if style in (pam_prompt_echo_off, pam_prompt_echo_on):
                buf = libc.malloc(len(secret) + 1)
                if not buf:
                    return 1
                ctypes.memmove(buf, secret + b"\0", len(secret) + 1)
                array[i].resp = buf
            else:
                array[i].resp = None
            array[i].resp_retcode = 0
        out_resp[0] = array
        return 0

    handle = ctypes.c_void_p()
    pam_conv = PamConv(conv, None)
    libpam.pam_start.restype = ctypes.c_int
    libpam.pam_authenticate.restype = ctypes.c_int
    libpam.pam_acct_mgmt.restype = ctypes.c_int
    libpam.pam_end.restype = ctypes.c_int

    last_error = "PAM start failed"
    libpam.pam_start.argtypes = [
        ctypes.c_char_p,
        ctypes.c_char_p,
        ctypes.POINTER(PamConv),
        ctypes.POINTER(ctypes.c_void_p),
    ]
    libpam.pam_authenticate.argtypes = [ctypes.c_void_p, ctypes.c_int]
    libpam.pam_acct_mgmt.argtypes = [ctypes.c_void_p, ctypes.c_int]
    libpam.pam_end.argtypes = [ctypes.c_void_p, ctypes.c_int]
    for service in (b"login", b"system-auth"):
        handle = ctypes.c_void_p()
        rc = libpam.pam_start(
            service, user_bytes, ctypes.byref(pam_conv), ctypes.byref(handle)
        )
        if rc != 0:
            last_error = f"PAM start failed ({rc})"
            continue
        rc = libpam.pam_authenticate(handle, 0)
        if rc == 0:
            rc = libpam.pam_acct_mgmt(handle, 0)
        libpam.pam_end(handle, rc)
        if rc == 0:
            return True
        last_error = "Authentication failure"
        # Wrong password should not try other stacks forever; still try next
        # service in case this stack is unavailable for the daemon user.
        if rc == 7:  # PAM_AUTH_ERR
            return False
    raise AuthError(last_error, 500)


def normalize_login_username(username: str) -> str:
    return username.strip()


def username_matches_daemon(username: str) -> bool:
    expected = current_username()
    got = normalize_login_username(username)
    return got == expected or got.casefold() == expected.casefold()


def verify_password(username: str, password: str) -> bool:
    ok, _reason = verify_password_detail(username, password)
    return ok


def verify_password_detail(username: str, password: str) -> tuple[bool, str]:
    mode = os.environ.get("LANLINK_AUTH", "pam").strip().lower()
    expected_user = os.environ.get("LANLINK_TEST_USER", current_username())
    got_user = normalize_login_username(username)
    if mode == "test":
        expected_pass = os.environ.get("LANLINK_TEST_PASSWORD", "")
        user_ok = hmac.compare_digest(got_user, expected_user)
        pass_ok = hmac.compare_digest(password, expected_pass)
        if not user_ok:
            return False, "username_mismatch"
        if not pass_ok:
            return False, "password_mismatch"
        return True, "ok"
    if not username_matches_daemon(got_user):
        return False, "username_mismatch"
    if not password:
        return False, "empty_password"
    try:
        if _pam_authenticate(current_username(), password):
            return True, "ok"
        return False, "pam_rejected"
    except AuthError as exc:
        return False, f"pam_error:{exc.message}"


@dataclass
class Session:
    token: str
    user: str
    created_at: float
    last_seen: float
    client_ip: str
    user_agent: str
    local: bool = False
    id: str = field(default_factory=lambda: secrets.token_hex(8))


class SessionStore:
    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._sessions: dict[str, Session] = {}
        self.local_token = secrets.token_urlsafe(32)

    def create(
        self,
        user: str,
        client_ip: str,
        user_agent: str,
        *,
        local: bool = False,
    ) -> Session:
        token = secrets.token_urlsafe(32)
        now = time.time()
        session = Session(
            token=token,
            user=user,
            created_at=now,
            last_seen=now,
            client_ip=client_ip,
            user_agent=user_agent,
            local=local,
        )
        with self._lock:
            self._sessions[token] = session
        return session

    def get(self, token: str | None) -> Session | None:
        if not token:
            return None
        with self._lock:
            session = self._sessions.get(token)
            if session is None:
                return None
            session.last_seen = time.time()
            return session

    def is_local_token(self, token: str | None) -> bool:
        return bool(token) and hmac.compare_digest(token, self.local_token)

    def list_public(self) -> list[dict]:
        with self._lock:
            items = list(self._sessions.values())
        items.sort(key=lambda s: s.last_seen, reverse=True)
        return [
            {
                "id": s.id,
                "user": s.user,
                "clientIp": s.client_ip,
                "userAgent": s.user_agent,
                "createdAt": int(s.created_at * 1000),
                "lastSeen": int(s.last_seen * 1000),
                "local": s.local,
            }
            for s in items
        ]

    def revoke_token(self, token: str) -> bool:
        with self._lock:
            return self._sessions.pop(token, None) is not None

    def revoke_id(self, session_id: str) -> bool:
        with self._lock:
            for token, session in list(self._sessions.items()):
                if session.id == session_id:
                    del self._sessions[token]
                    return True
        return False

    def revoke_all(self) -> int:
        with self._lock:
            count = len(self._sessions)
            self._sessions.clear()
            return count


class RateLimiter:
    def __init__(self, max_fail: int = 8, window_s: int = 60) -> None:
        self.max_fail = max_fail
        self.window_s = window_s
        self._lock = threading.Lock()
        self._fails: dict[str, list[float]] = {}

    def _fresh(self, key: str, now: float) -> list[float]:
        stamps = [t for t in self._fails.get(key, []) if now - t < self.window_s]
        self._fails[key] = stamps
        return stamps

    def retry_after(self, key: str) -> int:
        now = time.time()
        with self._lock:
            stamps = self._fresh(key, now)
            if len(stamps) < self.max_fail:
                return 0
            oldest = min(stamps)
            return max(1, int(self.window_s - (now - oldest)) + 1)

    def check(self, key: str) -> None:
        wait = self.retry_after(key)
        if wait > 0:
            raise AuthError(
                f"Too many login attempts. Try again in {wait}s",
                429,
                retry_after=wait,
            )

    def fail(self, key: str) -> None:
        with self._lock:
            self._fails.setdefault(key, []).append(time.time())

    def success(self, key: str) -> None:
        with self._lock:
            self._fails.pop(key, None)

    def reset(self) -> None:
        with self._lock:
            self._fails.clear()


def token_fingerprint(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()[:12]
