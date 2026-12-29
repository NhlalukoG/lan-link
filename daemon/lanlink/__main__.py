"""LanLink command entry: serve, setup, status."""

from __future__ import annotations

import argparse
import json
import sys

from . import __version__
from .auth import current_username
from .discovery import lan_addresses
from .netinfo import daemon_port
from .paths import home_root
from .server import serve
from .setup_cmd import run_setup
from .tls import cert_paths, fingerprint_sha256
from .updates import parse_pubspec_version, publish_apk


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="lan-link")
    sub = parser.add_subparsers(dest="cmd", required=True)

    serve_p = sub.add_parser("serve", help="Run the LAN daemon")
    serve_p.add_argument("--host", default="0.0.0.0")
    serve_p.add_argument("--port", type=int, default=None)

    setup_p = sub.add_parser("setup", help="Install cert, user unit, firewall allowlist")
    setup_p.add_argument("--dry-run", action="store_true")
    setup_p.add_argument("--port", type=int, default=None)

    sub.add_parser("status", help="Print daemon config status")

    pub_p = sub.add_parser("publish-apk", help="Stage an Android APK for LAN updates")
    pub_p.add_argument("apk", help="Path to the APK")
    pub_p.add_argument("--notes", default="")
    pub_p.add_argument("--version-code", type=int, default=None)
    pub_p.add_argument("--version-name", default=None)

    args = parser.parse_args(argv)
    if args.cmd == "serve":
        serve(host=args.host, port=args.port)
        return 0
    if args.cmd == "setup":
        return run_setup(dry_run=args.dry_run, port=args.port or daemon_port())
    if args.cmd == "status":
        cert, key = cert_paths()
        payload = {
            "version": __version__,
            "user": current_username(),
            "home": str(home_root()),
            "port": daemon_port(),
            "addresses": lan_addresses(),
            "cert": str(cert) if cert.exists() else None,
            "key": str(key) if key.exists() else None,
            "fingerprint": fingerprint_sha256() if cert.exists() else None,
        }
        json.dump(payload, sys.stdout, indent=2)
        sys.stdout.write("\n")
        return 0
    if args.cmd == "publish-apk":
        from pathlib import Path

        apk = Path(args.apk)
        code = args.version_code
        name = args.version_name
        if code is None or not name:
            pubspec = Path(__file__).resolve().parents[2] / "app" / "pubspec.yaml"
            parsed_code, parsed_name = parse_pubspec_version(pubspec)
            code = parsed_code if code is None else code
            name = parsed_name if not name else name
        payload = publish_apk(
            apk,
            version_code=code,
            version_name=name,
            notes=args.notes,
        )
        json.dump(payload, sys.stdout, indent=2)
        sys.stdout.write("\n")
        return 0
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
