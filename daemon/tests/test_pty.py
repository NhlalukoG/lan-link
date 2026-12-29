import json
import os
import socket
import ssl
import tempfile
import threading
import time
import unittest
from pathlib import Path

from lanlink.server import STATE, TLSServer, Handler
from lanlink.tls import ensure_cert, ssl_context
from lanlink.websocket import OP_BINARY, OP_TEXT, accept_key, encode_frame, read_frame


class PtyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.tmp = tempfile.TemporaryDirectory()
        cls.home = Path(cls.tmp.name) / "home"
        cls.cfg = Path(cls.tmp.name) / "cfg"
        cls.home.mkdir()
        cls.cfg.mkdir()
        os.environ["LANLINK_HOME"] = str(cls.home)
        os.environ["LANLINK_CONFIG"] = str(cls.cfg)
        os.environ["LANLINK_AUTH"] = "test"
        os.environ["LANLINK_TEST_USER"] = "tester"
        os.environ["LANLINK_TEST_PASSWORD"] = "secret"
        ensure_cert()
        STATE.sessions.revoke_all()
        cls.httpd = TLSServer(("127.0.0.1", 0), Handler, ssl_context())
        cls.port = cls.httpd.server_address[1]
        STATE.port = cls.port
        STATE.fingerprint = "TEST"
        cls.thread = threading.Thread(target=cls.httpd.serve_forever, daemon=True)
        cls.thread.start()
        time.sleep(0.1)

    @classmethod
    def tearDownClass(cls) -> None:
        cls.httpd.shutdown()
        cls.httpd.server_close()
        cls.tmp.cleanup()

    def test_pty_pwd(self) -> None:
        ctx = ssl._create_unverified_context()
        raw = socket.create_connection(("127.0.0.1", self.port), timeout=5)
        sock = ctx.wrap_socket(raw, server_hostname="127.0.0.1")
        # login
        body = json.dumps({"username": "tester", "password": "secret"}).encode()
        req = (
            f"POST /api/auth/login HTTP/1.1\r\n"
            f"Host: 127.0.0.1\r\n"
            f"Content-Type: application/json\r\n"
            f"Content-Length: {len(body)}\r\n"
            f"Connection: close\r\n\r\n"
        ).encode() + body
        sock.sendall(req)
        data = b""
        while b"\r\n\r\n" not in data:
            chunk = sock.recv(4096)
            if not chunk:
                break
            data += chunk
        header, rest = data.split(b"\r\n\r\n", 1)
        length = 0
        for line in header.decode().split("\r\n"):
            if line.lower().startswith("content-length:"):
                length = int(line.split(":", 1)[1])
        while len(rest) < length:
            rest += sock.recv(4096)
        token = json.loads(rest[:length])["token"]
        sock.close()

        raw = socket.create_connection(("127.0.0.1", self.port), timeout=5)
        sock = ctx.wrap_socket(raw, server_hostname="127.0.0.1")
        key = "dGhlIHNhbXBsZSBub25jZQ=="
        handshake = (
            "GET /api/console/ws HTTP/1.1\r\n"
            "Host: 127.0.0.1\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            "Sec-WebSocket-Version: 13\r\n"
            f"Authorization: Bearer {token}\r\n"
            "\r\n"
        )
        sock.sendall(handshake.encode())
        hs = b""
        while b"\r\n\r\n" not in hs:
            hs += sock.recv(4096)
        self.assertIn(b"101", hs.split(b"\r\n", 1)[0])
        self.assertIn(accept_key(key).encode(), hs)

        rfile = sock.makefile("rb")
        # drain status
        deadline = time.time() + 3
        output = b""
        sock.sendall(encode_frame(b"pwd\n", opcode=OP_TEXT, mask=True))
        while time.time() < deadline:
            sock.settimeout(1)
            try:
                frame = read_frame(rfile)
            except Exception:
                continue
            if not frame:
                break
            opcode, payload = frame
            if opcode in (OP_BINARY, OP_TEXT):
                output += payload
            if str(self.home).encode() in output or b"home" in output:
                break
        sock.close()
        self.assertTrue(output, "expected PTY output")


if __name__ == "__main__":
    unittest.main()
