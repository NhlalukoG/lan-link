"""Home-directory jail and secret-path deny list."""

from __future__ import annotations

import os
from pathlib import Path

MAX_TEXT_BYTES = 1024 * 1024
MAX_TRANSFER_BYTES = 512 * 1024 * 1024
TRASH_REL = ".local/share/Trash/lan-link"

DENIED_DIR_NAMES = {
    ".ssh",
    ".aws",
    ".gnupg",
    "node_modules",
    ".next",
    "venv",
    ".venv",
    "cdk.out",
    "__pycache__",
    ".cache",
    ".npm",
    ".cargo",
    ".rustup",
}

DENIED_FILE_NAMES = {
    ".npmrc",
    ".netrc",
    ".pgpass",
    "id_rsa",
    "id_ed25519",
    "id_ecdsa",
    "home-auth.db",
    "workspace-journal.db",
    "credentials",
    "credentials.json",
}

DENIED_EXTENSIONS = {
    ".pem",
    ".key",
    ".p12",
    ".pfx",
    ".crt",
    ".cer",
    ".der",
    ".jks",
}


class FileBrowserError(Exception):
    def __init__(self, message: str, status: int = 400) -> None:
        super().__init__(message)
        self.status = status
        self.message = message


def home_root() -> Path:
    configured = os.environ.get("LANLINK_HOME", "").strip()
    if configured:
        return Path(configured).expanduser().resolve()
    return Path.home().resolve()


def normalize_relative_path(raw: str | None) -> str:
    text = (raw or "").replace("\0", "").strip()
    if not text or text in {".", "/"}:
        return ""
    posix = text.replace("\\", "/")
    if posix.startswith("/") or (len(posix) >= 2 and posix[1] == ":"):
        raise FileBrowserError("Absolute paths are not allowed", 400)
    parts = [p for p in posix.split("/") if p and p != "."]
    if any(p == ".." for p in parts):
        raise FileBrowserError("Path traversal is not allowed", 400)
    return "/".join(parts)


def is_denied_relative_path(rel: str) -> bool:
    if not rel:
        return False
    parts = rel.split("/")
    base = parts[-1]
    lower_base = base.lower()
    if any(segment in DENIED_DIR_NAMES for segment in parts):
        return True
    if rel == ".config/gcloud" or rel.startswith(".config/gcloud/"):
        return True
    if base in DENIED_FILE_NAMES or lower_base in DENIED_FILE_NAMES:
        return True
    if base.startswith(".env"):
        return True
    ext = Path(base).suffix.lower()
    if ext in DENIED_EXTENSIONS:
        return True
    if ".db" in lower_base and any(
        token in lower_base for token in ("auth", "journal", "credential")
    ):
        return True
    if rel == TRASH_REL or rel.startswith(f"{TRASH_REL}/"):
        return True
    return False


def is_inside_root(abs_path: Path, root: Path) -> bool:
    try:
        abs_path.resolve().relative_to(root.resolve())
        return True
    except ValueError:
        return False


def resolve_safe_path(rel_input: str | None) -> tuple[str, Path, Path]:
    rel = normalize_relative_path(rel_input)
    root = home_root()
    abs_path = root if not rel else root.joinpath(*rel.split("/"))
    if not is_inside_root(abs_path, root) and abs_path.exists():
        raise FileBrowserError("Path escapes browser root", 403)

    cursor = root
    for part in rel.split("/") if rel else []:
        cursor = cursor / part
        try:
            real = cursor.resolve()
            if not is_inside_root(real, root):
                raise FileBrowserError("Symlink escapes browser root", 403)
        except FileNotFoundError:
            parent = cursor.parent
            try:
                real_parent = parent.resolve()
                if not is_inside_root(real_parent, root):
                    raise FileBrowserError("Symlink escapes browser root", 403)
            except FileNotFoundError:
                pass
            break
    return rel, abs_path, root


def is_text_buffer(buf: bytes) -> bool:
    if b"\0" in buf:
        return False
    sample = buf[:8192]
    if not sample:
        return True
    bad = 0
    for byte in sample:
        if byte in (9, 10, 13):
            continue
        if byte < 32 or byte == 127:
            bad += 1
    return bad / max(len(sample), 1) < 0.05
