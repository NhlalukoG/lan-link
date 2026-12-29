"""File browser, editor, trash, upload, and download under ~."""

from __future__ import annotations

import os
import secrets
import shutil
import time
from pathlib import Path

from .paths import (
    MAX_TEXT_BYTES,
    MAX_TRANSFER_BYTES,
    TRASH_REL,
    FileBrowserError,
    home_root,
    is_denied_relative_path,
    is_inside_root,
    is_text_buffer,
    resolve_safe_path,
)


def _mtime_ms(stat: os.stat_result) -> int:
    return int(stat.st_mtime * 1000)


def _kind(path: Path, stat: os.stat_result) -> str:
    if path.is_symlink() and not path.exists():
        return "symlink"
    if stat.st_mode and Path(path).is_dir() or os.path.isdir(path):
        if os.path.isdir(path):
            return "directory"
    if os.path.isfile(path):
        return "file"
    if os.path.islink(path):
        return "symlink"
    return "other"


def is_editable_text_file(abs_path: Path, size: int) -> bool:
    if size > MAX_TEXT_BYTES:
        return False
    if size == 0:
        return True
    try:
        with abs_path.open("rb") as handle:
            buf = handle.read(min(size, 8192))
        return is_text_buffer(buf)
    except OSError:
        return False


def list_directory(rel_input: str | None) -> dict:
    rel, abs_path, root = resolve_safe_path(rel_input)
    if is_denied_relative_path(rel):
        raise FileBrowserError("Path is denied", 403)
    if not abs_path.exists():
        raise FileBrowserError("Directory not found", 404)
    if not abs_path.is_dir():
        raise FileBrowserError("Not a directory", 400)

    entries = []
    try:
        names = sorted(os.listdir(abs_path), key=lambda n: n.lower())
    except OSError as exc:
        raise FileBrowserError(str(exc), 403) from exc

    for name in names:
        child_rel = f"{rel}/{name}" if rel else name
        child_abs = abs_path / name
        denied = is_denied_relative_path(child_rel)
        try:
            lstat = child_abs.lstat()
        except OSError:
            continue
        kind = "other"
        size = 0
        mtime_ms = _mtime_ms(lstat)
        if child_abs.is_symlink():
            kind = "symlink"
            try:
                real = child_abs.resolve()
                if not is_inside_root(real, root):
                    denied = True
                else:
                    stat = child_abs.stat()
                    kind = "directory" if child_abs.is_dir() else "file"
                    size = stat.st_size if kind == "file" else 0
                    mtime_ms = _mtime_ms(stat)
            except OSError:
                denied = True
        elif child_abs.is_dir():
            kind = "directory"
        elif child_abs.is_file():
            kind = "file"
            size = lstat.st_size
        entries.append(
            {
                "name": name,
                "path": child_rel,
                "kind": kind,
                "size": size,
                "mtimeMs": mtime_ms,
                "editable": (
                    kind == "file"
                    and not denied
                    and is_editable_text_file(child_abs, size)
                ),
                "denied": denied,
                "hidden": name.startswith("."),
            }
        )

    entries.sort(
        key=lambda e: (
            0 if e["kind"] == "directory" else 1,
            e["name"].lower(),
        )
    )
    return {"path": rel, "root": str(root), "entries": entries}


def read_text_file(rel_input: str) -> dict:
    rel, abs_path, _root = resolve_safe_path(rel_input)
    if not rel:
        raise FileBrowserError("File path required", 400)
    if is_denied_relative_path(rel):
        raise FileBrowserError("Path is denied", 403)
    if not abs_path.exists():
        raise FileBrowserError("File not found", 404)
    if not abs_path.is_file():
        raise FileBrowserError("Not a file", 400)
    stat = abs_path.stat()
    if stat.st_size > MAX_TEXT_BYTES:
        raise FileBrowserError("File exceeds 1 MiB text limit", 413)
    if not is_editable_text_file(abs_path, stat.st_size):
        raise FileBrowserError("Binary or non-text file", 415)
    data = abs_path.read_bytes()
    if not is_text_buffer(data):
        raise FileBrowserError("Binary or non-text file", 415)
    try:
        content = data.decode("utf-8")
    except UnicodeDecodeError as exc:
        raise FileBrowserError("File is not valid UTF-8", 415) from exc
    return {
        "path": rel,
        "name": abs_path.name,
        "content": content,
        "size": stat.st_size,
        "mtimeMs": _mtime_ms(stat),
        "encoding": "utf-8",
    }


def write_text_file(rel_input: str, content: str, expected_mtime_ms: int) -> dict:
    rel, abs_path, _root = resolve_safe_path(rel_input)
    if not rel:
        raise FileBrowserError("File path required", 400)
    if is_denied_relative_path(rel):
        raise FileBrowserError("Path is denied", 403)
    if not isinstance(content, str):
        raise FileBrowserError("Content must be a string", 400)
    data = content.encode("utf-8")
    if len(data) > MAX_TEXT_BYTES:
        raise FileBrowserError("Content exceeds 1 MiB text limit", 413)
    if b"\0" in data:
        raise FileBrowserError("NUL bytes not allowed", 400)
    if not abs_path.exists():
        raise FileBrowserError("File not found", 404)
    if not abs_path.is_file():
        raise FileBrowserError("Not a file", 400)
    stat = abs_path.stat()
    if abs(_mtime_ms(stat) - int(expected_mtime_ms)) > 1:
        raise FileBrowserError("File changed on disk — reload before saving", 409)
    tmp = abs_path.with_name(f".lanlink-tmp-{secrets.token_hex(8)}")
    try:
        tmp.write_bytes(data)
        os.chmod(tmp, 0o600)
        tmp.replace(abs_path)
    finally:
        if tmp.exists():
            tmp.unlink(missing_ok=True)
    return read_text_file(rel)


def create_entry(parent: str, name: str, kind: str) -> dict:
    if not name or "/" in name or name in {".", ".."} or "\0" in name:
        raise FileBrowserError("Invalid name", 400)
    parent_rel, parent_abs, _root = resolve_safe_path(parent)
    if is_denied_relative_path(parent_rel):
        raise FileBrowserError("Path is denied", 403)
    if not parent_abs.is_dir():
        raise FileBrowserError("Parent is not a directory", 400)
    child_rel = f"{parent_rel}/{name}" if parent_rel else name
    if is_denied_relative_path(child_rel):
        raise FileBrowserError("Path is denied", 403)
    child_abs = parent_abs / name
    if child_abs.exists():
        raise FileBrowserError("Already exists", 409)
    if kind == "directory":
        child_abs.mkdir()
    else:
        child_abs.touch()
    stat = child_abs.stat()
    return {
        "name": name,
        "path": child_rel,
        "kind": "directory" if kind == "directory" else "file",
        "size": 0 if kind == "directory" else stat.st_size,
        "mtimeMs": _mtime_ms(stat),
        "editable": kind != "directory",
        "denied": False,
        "hidden": name.startswith("."),
    }


def move_entry(src: str, dest: str) -> dict:
    src_rel, src_abs, _root = resolve_safe_path(src)
    dest_rel, dest_abs, _root = resolve_safe_path(dest)
    if not src_rel or not dest_rel:
        raise FileBrowserError("Source and destination required", 400)
    if is_denied_relative_path(src_rel) or is_denied_relative_path(dest_rel):
        raise FileBrowserError("Path is denied", 403)
    if not src_abs.exists():
        raise FileBrowserError("Source not found", 404)
    if dest_abs.exists():
        raise FileBrowserError("Destination already exists", 409)
    dest_abs.parent.mkdir(parents=True, exist_ok=True)
    src_abs.rename(dest_abs)
    return {"from": src_rel, "to": dest_rel}


def _trash_root() -> Path:
    root = home_root() / TRASH_REL
    (root / "files").mkdir(parents=True, exist_ok=True)
    (root / "info").mkdir(parents=True, exist_ok=True)
    return root


def trash_entry(rel_input: str) -> dict:
    rel, abs_path, _root = resolve_safe_path(rel_input)
    if not rel:
        raise FileBrowserError("Cannot trash home root", 400)
    if is_denied_relative_path(rel):
        raise FileBrowserError("Path is denied", 403)
    if not abs_path.exists():
        raise FileBrowserError("Path not found", 404)
    trash = _trash_root()
    item_id = f"{int(time.time() * 1000)}-{secrets.token_hex(4)}"
    dest = trash / "files" / item_id
    shutil.move(str(abs_path), str(dest))
    info = trash / "info" / f"{item_id}.json"
    info.write_text(
        '{"id":"%s","name":"%s","originalPath":"%s","trashedAt":%d}\n'
        % (item_id, abs_path.name.replace('"', ""), rel, int(time.time() * 1000)),
        encoding="utf-8",
    )
    return {"id": item_id, "path": rel}


def list_trash() -> dict:
    trash = _trash_root()
    entries = []
    for info in sorted((trash / "info").glob("*.json")):
        try:
            import json

            data = json.loads(info.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            continue
        item_id = data.get("id")
        files = trash / "files" / str(item_id)
        size = files.stat().st_size if files.is_file() else 0
        kind = "directory" if files.is_dir() else "file"
        entries.append(
            {
                "id": item_id,
                "name": data.get("name"),
                "originalPath": data.get("originalPath"),
                "trashedAt": data.get("trashedAt"),
                "kind": kind,
                "size": size,
            }
        )
    return {"entries": entries}


def restore_trash(item_id: str) -> dict:
    if not item_id or "/" in item_id or ".." in item_id:
        raise FileBrowserError("Invalid trash id", 400)
    trash = _trash_root()
    info = trash / "info" / f"{item_id}.json"
    src = trash / "files" / item_id
    if not info.exists() or not src.exists():
        raise FileBrowserError("Trash item not found", 404)
    import json

    data = json.loads(info.read_text(encoding="utf-8"))
    original = data.get("originalPath") or ""
    rel, dest, _root = resolve_safe_path(original)
    if dest.exists():
        raise FileBrowserError("Original path already exists", 409)
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.move(str(src), str(dest))
    info.unlink(missing_ok=True)
    return {"id": item_id, "path": rel}


def download_file(rel_input: str) -> tuple[Path, os.stat_result]:
    rel, abs_path, _root = resolve_safe_path(rel_input)
    if not rel:
        raise FileBrowserError("File path required", 400)
    if is_denied_relative_path(rel):
        raise FileBrowserError("Path is denied", 403)
    if not abs_path.exists() or not abs_path.is_file():
        raise FileBrowserError("File not found", 404)
    stat = abs_path.stat()
    if stat.st_size > MAX_TRANSFER_BYTES:
        raise FileBrowserError("File exceeds transfer limit", 413)
    return abs_path, stat


def upload_file(parent: str, name: str, data: bytes) -> dict:
    if len(data) > MAX_TRANSFER_BYTES:
        raise FileBrowserError("Upload exceeds transfer limit", 413)
    if not name or "/" in name or name in {".", ".."}:
        raise FileBrowserError("Invalid name", 400)
    parent_rel, parent_abs, _root = resolve_safe_path(parent)
    if is_denied_relative_path(parent_rel):
        raise FileBrowserError("Path is denied", 403)
    if not parent_abs.is_dir():
        raise FileBrowserError("Parent is not a directory", 400)
    child_rel = f"{parent_rel}/{name}" if parent_rel else name
    if is_denied_relative_path(child_rel):
        raise FileBrowserError("Path is denied", 403)
    dest = parent_abs / name
    dest.write_bytes(data)
    stat = dest.stat()
    return {
        "name": name,
        "path": child_rel,
        "kind": "file",
        "size": stat.st_size,
        "mtimeMs": _mtime_ms(stat),
    }
