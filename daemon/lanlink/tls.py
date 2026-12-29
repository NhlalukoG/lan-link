"""Local TLS certificate helpers."""

from __future__ import annotations

import hashlib
import os
import ssl
import subprocess
from pathlib import Path


def config_dir() -> Path:
    override = os.environ.get("LANLINK_CONFIG", "").strip()
    if override:
        path = Path(override).expanduser()
    else:
        path = Path.home() / ".config" / "lan-link"
    path.mkdir(parents=True, exist_ok=True)
    os.chmod(path, 0o700)
    return path


def cert_paths() -> tuple[Path, Path]:
    root = config_dir()
    return root / "cert.pem", root / "key.pem"


def ensure_cert() -> tuple[Path, Path]:
    cert, key = cert_paths()
    if cert.exists() and key.exists():
        return cert, key
    cmd = [
        "openssl",
        "req",
        "-x509",
        "-newkey",
        "rsa:2048",
        "-keyout",
        str(key),
        "-out",
        str(cert),
        "-days",
        "3650",
        "-nodes",
        "-subj",
        "/CN=lan-link",
    ]
    subprocess.run(cmd, check=True, capture_output=True)
    os.chmod(key, 0o600)
    os.chmod(cert, 0o644)
    return cert, key


def fingerprint_sha256(cert_path: Path | None = None) -> str:
    cert = cert_path or cert_paths()[0]
    pem = cert.read_text(encoding="utf-8")
    lines = [
        line.strip()
        for line in pem.splitlines()
        if line and not line.startswith("-----")
    ]
    der = __import__("base64").b64decode("".join(lines))
    digest = hashlib.sha256(der).hexdigest().upper()
    return ":".join(digest[i : i + 2] for i in range(0, len(digest), 2))


def ssl_context() -> ssl.SSLContext:
    cert, key = ensure_cert()
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    ctx.load_cert_chain(certfile=str(cert), keyfile=str(key))
    return ctx
