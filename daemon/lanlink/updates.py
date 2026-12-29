"""LAN APK update manifest and staged package."""

from __future__ import annotations

import json
import re
import shutil
from pathlib import Path

from .paths import FileBrowserError
from .tls import config_dir

_APK_NAME_RE = re.compile(r"^lan-link(?:-\d+)?\.apk$")


def updates_dir() -> Path:
    path = config_dir() / "updates"
    path.mkdir(parents=True, exist_ok=True)
    return path


def manifest_path() -> Path:
    return updates_dir() / "latest.json"


def safe_apk_path(apk_name: str) -> Path:
    if not _APK_NAME_RE.match(apk_name):
        raise FileBrowserError("Invalid APK name", 400)
    base = updates_dir().resolve()
    path = (base / apk_name).resolve()
    if path.parent != base or not path.is_file():
        raise FileBrowserError("APK not found", 404)
    return path


def load_manifest() -> dict:
    path = manifest_path()
    if not path.is_file():
        raise FileBrowserError("No update published", 404)
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise FileBrowserError("Invalid update manifest", 500) from exc
    if not isinstance(data, dict):
        raise FileBrowserError("Invalid update manifest", 500)
    apk_name = str(data.get("apkFile") or "lan-link.apk")
    safe_apk_path(apk_name)
    return {
        "versionCode": int(data["versionCode"]),
        "versionName": str(data["versionName"]),
        "apkFile": apk_name,
        "apkUrl": f"/api/updates/{apk_name}",
        "releaseNotes": str(data.get("releaseNotes") or ""),
        "size": safe_apk_path(apk_name).stat().st_size,
    }


def publish_apk(
    apk_path: Path,
    *,
    version_code: int,
    version_name: str,
    notes: str = "",
) -> dict:
    src = apk_path.expanduser().resolve()
    if not src.is_file():
        raise FileBrowserError(f"APK not found: {src}", 404)
    dest = updates_dir() / "lan-link.apk"
    shutil.copy2(src, dest)
    named = updates_dir() / f"lan-link-{version_code}.apk"
    shutil.copy2(src, named)
    payload = {
        "versionCode": int(version_code),
        "versionName": str(version_name),
        "apkFile": "lan-link.apk",
        "releaseNotes": notes,
    }
    manifest_path().write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    return load_manifest()


def parse_pubspec_version(pubspec: Path) -> tuple[int, str]:
    text = pubspec.read_text(encoding="utf-8")
    for line in text.splitlines():
        if line.startswith("version:"):
            raw = line.split(":", 1)[1].strip()
            if "+" in raw:
                name, code = raw.split("+", 1)
                return int(code), name
            return 1, raw
    raise FileBrowserError("pubspec version missing", 400)
