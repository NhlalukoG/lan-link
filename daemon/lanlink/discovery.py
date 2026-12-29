"""LAN discovery: UDP beacon, probe replies, plus optional Avahi mDNS."""

from __future__ import annotations

import json
import socket
import subprocess
import threading
import time

BEACON_PORT = 8744
MDNS_TYPE = "_lanlink._tcp"


def lan_addresses() -> list[str]:
    addresses: list[str] = []
    try:
        hostname = socket.gethostname()
        for info in socket.getaddrinfo(hostname, None, socket.AF_INET):
            ip = info[4][0]
            if ip not in addresses and not ip.startswith("127."):
                addresses.append(ip)
    except OSError:
        pass
    try:
        probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        probe.connect(("1.1.1.1", 80))
        ip = probe.getsockname()[0]
        probe.close()
        if ip not in addresses and not ip.startswith("127."):
            addresses.insert(0, ip)
    except OSError:
        pass
    return addresses


class Discovery:
    def __init__(self, http_port: int, hostname: str, version: str) -> None:
        self.http_port = http_port
        self.hostname = hostname
        self.version = version
        self._stop = threading.Event()
        self._thread: threading.Thread | None = None
        self._avahi: subprocess.Popen | None = None

    def start(self) -> None:
        self._thread = threading.Thread(target=self._beacon_loop, daemon=True)
        self._thread.start()
        self._start_avahi()

    def stop(self) -> None:
        self._stop.set()
        if self._avahi and self._avahi.poll() is None:
            self._avahi.terminate()
            try:
                self._avahi.wait(timeout=2)
            except subprocess.TimeoutExpired:
                self._avahi.kill()

    def payload_dict(self) -> dict:
        return {
            "service": "lan-link",
            "hostname": self.hostname,
            "port": self.http_port,
            "version": self.version,
            "addresses": lan_addresses(),
        }

    def _payload(self) -> bytes:
        return json.dumps(self.payload_dict()).encode("utf-8")

    def _beacon_loop(self) -> None:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        try:
            sock.bind(("0.0.0.0", BEACON_PORT))
        except OSError:
            sock.bind(("0.0.0.0", 0))
        sock.settimeout(0.4)
        last_send = 0.0
        while not self._stop.is_set():
            now = time.time()
            payload = self._payload()
            if now - last_send >= 2.0:
                try:
                    sock.sendto(payload, ("255.255.255.255", BEACON_PORT))
                except OSError:
                    pass
                last_send = now
            try:
                data, addr = sock.recvfrom(2048)
            except socket.timeout:
                continue
            except OSError:
                if self._stop.is_set():
                    break
                continue
            try:
                message = json.loads(data.decode("utf-8"))
            except (UnicodeDecodeError, json.JSONDecodeError):
                continue
            if not isinstance(message, dict):
                continue
            if message.get("service") != "lan-link":
                continue
            if message.get("op") != "discover":
                continue
            try:
                sock.sendto(payload, addr)
            except OSError:
                pass
        sock.close()

    def _start_avahi(self) -> None:
        try:
            self._avahi = subprocess.Popen(
                [
                    "avahi-publish-service",
                    f"LanLink {self.hostname}",
                    MDNS_TYPE,
                    str(self.http_port),
                    f"version={self.version}",
                ],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except OSError:
            self._avahi = None
