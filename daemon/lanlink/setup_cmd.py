"""Install config, TLS cert, systemd user unit, and firewall allowlist."""

from __future__ import annotations

import os
import shutil
import subprocess
from pathlib import Path

from .netinfo import DEFAULT_PORT
from .tls import config_dir, ensure_cert, fingerprint_sha256

def install_root() -> Path:
    override = os.environ.get("LANLINK_ROOT", "").strip()
    if override:
        return Path(override).expanduser().resolve()
    here = Path(__file__).resolve().parents[2]
    if (here / "lan-link").exists():
        return here
    packaged = Path("/opt/lan-link")
    if (packaged / "lan-link").exists():
        return packaged
    return here


ROOT = install_root()
CLI = ROOT / "lan-link"
UNIT_TEMPLATE = ROOT / "systemd" / "lan-link.service"


def _run(cmd: list[str], dry_run: bool) -> subprocess.CompletedProcess | None:
    print("+", " ".join(cmd))
    if dry_run:
        return None
    return subprocess.run(cmd, check=False, capture_output=True, text=True)


def _ufw_active() -> bool:
    conf = Path("/etc/ufw/ufw.conf")
    if conf.exists():
        try:
            text = conf.read_text(encoding="utf-8")
        except OSError:
            text = ""
        if "ENABLED=yes" in text.replace(" ", ""):
            return True
        if "ENABLED=no" in text.replace(" ", ""):
            return False
    ufw = shutil.which("ufw")
    if not ufw:
        return False
    proc = subprocess.run(
        [ufw, "status"], capture_output=True, text=True, check=False
    )
    text = (proc.stdout or "") + (proc.stderr or "")
    if proc.returncode != 0 and "need to be root" in text.lower():
        proc = subprocess.run(
            ["sudo", "-n", ufw, "status"],
            capture_output=True,
            text=True,
            check=False,
        )
        text = (proc.stdout or "") + (proc.stderr or "")
    return "Status: active" in text


def _firewalld_active() -> bool:
    cmd = shutil.which("firewall-cmd")
    if not cmd:
        return False
    proc = subprocess.run(
        [cmd, "--state"], capture_output=True, text=True, check=False
    )
    return proc.returncode == 0 and "running" in (proc.stdout or "")


def _admin_prefix() -> list[str]:
    if os.geteuid() == 0:
        return []
    if shutil.which("pkexec") and os.environ.get("DISPLAY"):
        return ["pkexec"]
    return ["sudo"]


def plan_setup(port: int = DEFAULT_PORT) -> list[str]:
    actions = [
        f"Create config dir {config_dir()}",
        "Generate TLS certificate if missing",
        f"Write systemd --user unit for {CLI} serve",
        "Enable and start lan-link.service for this user",
    ]
    if _ufw_active():
        actions.append(f"UFW is active: allow {port}/tcp (admin)")
    elif _firewalld_active():
        actions.append(f"firewalld is active: allow {port}/tcp (admin)")
    else:
        actions.append("No active host firewall detected; skip allowlist")
    return actions


def write_user_unit(dry_run: bool) -> Path:
    unit_dir = Path.home() / ".config" / "systemd" / "user"
    unit_path = unit_dir / "lan-link.service"
    template = UNIT_TEMPLATE.read_text(encoding="utf-8")
    body = (
        template.replace("__LANLINK_CLI__", str(CLI)).replace(
            "__LANLINK_ROOT__", str(ROOT)
        )
    )
    print(f"+ write {unit_path}")
    if not dry_run:
        unit_dir.mkdir(parents=True, exist_ok=True)
        unit_path.write_text(body, encoding="utf-8")
    return unit_path


def allow_firewall(port: int, dry_run: bool) -> None:
    prefix = _admin_prefix()
    if _ufw_active():
        _run(prefix + ["ufw", "allow", f"{port}/tcp"], dry_run)
        return
    if _firewalld_active():
        _run(
            prefix
            + ["firewall-cmd", "--add-port", f"{port}/tcp", "--permanent"],
            dry_run,
        )
        _run(prefix + ["firewall-cmd", "--reload"], dry_run)
        return
    print("No active host firewall detected; skip allowlist")


def run_setup(*, dry_run: bool = False, port: int = DEFAULT_PORT) -> int:
    print("LanLink setup" + (" (dry-run)" if dry_run else ""))
    for action in plan_setup(port):
        print("-", action)

    cfg = config_dir()
    print(f"+ mkdir {cfg}")
    if not dry_run:
        cfg.mkdir(parents=True, exist_ok=True)

    print("+ ensure TLS certificate")
    if not dry_run:
        ensure_cert()
        print("fingerprint", fingerprint_sha256())
    elif (cfg / "cert.pem").exists():
        print("fingerprint", fingerprint_sha256())

    write_user_unit(dry_run)
    _run(["systemctl", "--user", "daemon-reload"], dry_run)
    _run(["systemctl", "--user", "enable", "--now", "lan-link.service"], dry_run)
    allow_firewall(port, dry_run)

    from .discovery import lan_addresses

    addresses = lan_addresses() or ["127.0.0.1"]
    print("LAN URLs:")
    for ip in addresses:
        print(f"  https://{ip}:{port}")
    return 0
