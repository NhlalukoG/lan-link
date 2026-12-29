import json
import os
import ssl
import tempfile
import threading
import time
import unittest
from http.client import HTTPSConnection
from pathlib import Path

from lanlink.auth import RateLimiter
from lanlink.server import STATE, TLSServer, Handler
from lanlink.tls import ensure_cert, ssl_context


def _request(port: int, method: str, path: str, body=None, token=None, headers=None):
    ctx = ssl._create_unverified_context()
    conn = HTTPSConnection("127.0.0.1", port, context=ctx, timeout=5)
    hdrs = dict(headers or {})
    payload = None
    if token:
        hdrs["Authorization"] = f"Bearer {token}"
    if isinstance(body, (dict, list)):
        payload = json.dumps(body).encode("utf-8")
        hdrs["Content-Type"] = "application/json"
    elif isinstance(body, (bytes, bytearray)):
        payload = bytes(body)
    conn.request(method, path, body=payload, headers=hdrs)
    resp = conn.getresponse()
    data = resp.read()
    conn.close()
    return resp.status, data, dict(resp.getheaders())


class ServerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.tmp = tempfile.TemporaryDirectory()
        cls.home = Path(cls.tmp.name) / "home"
        cls.cfg = Path(cls.tmp.name) / "cfg"
        cls.home.mkdir()
        cls.cfg.mkdir()
        (cls.home / "readme.txt").write_text("lanlink", encoding="utf-8")
        os.environ["LANLINK_HOME"] = str(cls.home)
        os.environ["LANLINK_CONFIG"] = str(cls.cfg)
        os.environ["LANLINK_AUTH"] = "test"
        os.environ["LANLINK_TEST_USER"] = "tester"
        os.environ["LANLINK_TEST_PASSWORD"] = "secret"
        ensure_cert()
        STATE.sessions.revoke_all()
        STATE.limiter.reset()
        STATE.port = 0
        cls.httpd = TLSServer(("127.0.0.1", 0), Handler, ssl_context())
        cls.port = cls.httpd.server_address[1]
        STATE.port = cls.port
        STATE.fingerprint = "TEST"
        STATE.write_local_token()
        cls.thread = threading.Thread(target=cls.httpd.serve_forever, daemon=True)
        cls.thread.start()
        time.sleep(0.1)

    @classmethod
    def tearDownClass(cls) -> None:
        cls.httpd.shutdown()
        cls.httpd.server_close()
        cls.tmp.cleanup()
        for key in (
            "LANLINK_HOME",
            "LANLINK_CONFIG",
            "LANLINK_AUTH",
            "LANLINK_TEST_USER",
            "LANLINK_TEST_PASSWORD",
        ):
            os.environ.pop(key, None)

    def test_status_unauthenticated(self) -> None:
        status, data, _ = _request(self.port, "GET", "/api/status")
        self.assertEqual(status, 200)
        payload = json.loads(data)
        self.assertEqual(payload["name"], "lan-link")

    def test_login_fail_and_success(self) -> None:
        status, data, _ = _request(
            self.port,
            "POST",
            "/api/auth/login",
            {"username": "tester", "password": "wrong"},
        )
        self.assertEqual(status, 401)
        status, data, _ = _request(
            self.port,
            "POST",
            "/api/auth/login",
            {"username": "tester", "password": "secret"},
        )
        self.assertEqual(status, 200)
        token = json.loads(data)["token"]
        status, data, _ = _request(self.port, "GET", "/api/files", token=token)
        self.assertEqual(status, 200)
        names = [e["name"] for e in json.loads(data)["entries"]]
        self.assertIn("readme.txt", names)
        status, data, _ = _request(
            self.port, "GET", "/api/files/content?path=readme.txt", token=token
        )
        self.assertEqual(json.loads(data)["file"]["content"], "lanlink")

    def test_upload_download(self) -> None:
        status, data, _ = _request(
            self.port,
            "POST",
            "/api/auth/login",
            {"username": "tester", "password": "secret"},
        )
        token = json.loads(data)["token"]
        status, data, _ = _request(
            self.port,
            "PUT",
            "/api/files/upload?path=&name=up.bin",
            body=b"abcd",
            token=token,
            headers={"X-Filename": "up.bin"},
        )
        self.assertEqual(status, 201)
        status, data, _ = _request(
            self.port, "GET", "/api/files/download?path=up.bin", token=token
        )
        self.assertEqual(status, 200)
        self.assertEqual(data, b"abcd")

    def test_files_require_auth(self) -> None:
        status, _, _ = _request(self.port, "GET", "/api/files")
        self.assertEqual(status, 401)

    def test_empty_login_is_400_and_does_not_lock(self) -> None:
        STATE.limiter.reset()
        for _ in range(10):
            status, data, _ = _request(
                self.port,
                "POST",
                "/api/auth/login",
                {"username": "", "password": ""},
            )
            self.assertEqual(status, 400)
            self.assertIn("required", json.loads(data)["error"])
        status, data, _ = _request(
            self.port,
            "POST",
            "/api/auth/login",
            {"username": "tester", "password": "secret"},
        )
        self.assertEqual(status, 200)
        self.assertIn("token", json.loads(data))

    def test_rate_limit_cools_down(self) -> None:
        previous = STATE.limiter
        STATE.limiter = RateLimiter(max_fail=2, window_s=1)
        try:
            for _ in range(2):
                status, _, _ = _request(
                    self.port,
                    "POST",
                    "/api/auth/login",
                    {"username": "tester", "password": "wrong"},
                )
                self.assertEqual(status, 401)
            status, data, headers = _request(
                self.port,
                "POST",
                "/api/auth/login",
                {"username": "tester", "password": "secret"},
            )
            self.assertEqual(status, 429)
            payload = json.loads(data)
            self.assertIn("Try again", payload["error"])
            self.assertGreaterEqual(int(payload["retryAfter"]), 1)
            self.assertIn("Retry-After", headers)
            time.sleep(1.2)
            status, data, _ = _request(
                self.port,
                "POST",
                "/api/auth/login",
                {"username": "tester", "password": "secret"},
            )
            self.assertEqual(status, 200)
            self.assertIn("token", json.loads(data))
        finally:
            STATE.limiter = previous
            STATE.limiter.reset()

    def test_update_manifest_and_apk(self) -> None:
        updates = self.cfg / "updates"
        updates.mkdir(exist_ok=True)
        apk = updates / "lan-link.apk"
        apk.write_bytes(b"PK" + b"x" * 120000)
        (updates / "latest.json").write_text(
            json.dumps(
                {
                    "versionCode": 2,
                    "versionName": "1.1.0",
                    "apkFile": "lan-link.apk",
                    "releaseNotes": "sort and updates",
                }
            ),
            encoding="utf-8",
        )
        status, data, _ = _request(self.port, "GET", "/api/updates/latest")
        self.assertEqual(status, 200)
        payload = json.loads(data)
        self.assertEqual(payload["versionCode"], 2)
        self.assertEqual(payload["apkUrl"], "/api/updates/lan-link.apk")
        status, data, headers = _request(self.port, "GET", "/api/updates/lan-link.apk")
        self.assertEqual(status, 200)
        self.assertEqual(len(data), 120002)
        self.assertIn("Content-Length", headers)
        status, _, _ = _request(self.port, "GET", "/api/updates/../latest.json")
        self.assertIn(status, (400, 404))

    def test_chunked_login_body(self) -> None:
        STATE.limiter.reset()
        payload = json.dumps({"username": "tester", "password": "secret"}).encode(
            "utf-8"
        )
        chunk = f"{len(payload):x}\r\n".encode("ascii") + payload + b"\r\n0\r\n\r\n"
        ctx = ssl._create_unverified_context()
        sock = __import__("socket").create_connection(("127.0.0.1", self.port), timeout=5)
        raw = ctx.wrap_socket(sock, server_hostname="127.0.0.1")
        try:
            request = (
                b"POST /api/auth/login HTTP/1.1\r\n"
                b"Host: 127.0.0.1\r\n"
                b"Content-Type: application/json\r\n"
                b"Transfer-Encoding: chunked\r\n"
                b"Connection: close\r\n"
                b"\r\n" + chunk
            )
            raw.sendall(request)
            response = b""
            while True:
                piece = raw.recv(4096)
                if not piece:
                    break
                response += piece
        finally:
            raw.close()
        header, _, body = response.partition(b"\r\n\r\n")
        self.assertIn(b"200", header.split(b"\r\n", 1)[0])
        self.assertIn(b"token", body)


if __name__ == "__main__":
    unittest.main()
