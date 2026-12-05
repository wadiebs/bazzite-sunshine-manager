"""Build Sunshine session lifecycle commands for imported applications."""

from __future__ import annotations

import re
from typing import Any, Dict


CLEANUP_SOURCE_FIELD = "_cleanup-source"
VALID_CLEANUP_SOURCES = {"steam", "heroic", "all"}


def normalize_timeout(value: object) -> str:
    """Return a shell-safe, non-negative timeout value."""
    timeout = str(value).strip()
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+)?", timeout):
        raise ValueError("SUNSHINE_CLEANUP_TIMEOUT must be a non-negative number.")
    return timeout


def configure_session_cleanup(
    app: Dict[str, Any],
    *,
    enabled: bool = True,
    force: bool = True,
    timeout: object = "3",
) -> None:
    """Replace an importer's private cleanup marker with a Sunshine prep command."""
    source = app.pop(CLEANUP_SOURCE_FIELD, None)
    if source is None or not enabled:
        return
    if source not in VALID_CLEANUP_SOURCES:
        raise ValueError(f"Unsupported session cleanup source: {source!r}")

    timeout_value = normalize_timeout(timeout)
    selector = f"--{source}"
    undo_args = [selector]
    if source in ("steam", "all"):
        undo_args.append("--keep-steam-client")
    if source in ("heroic", "all"):
        undo_args.append("--include-heroic-runners")
    if force:
        undo_args.append("--force")
    undo_args.extend(("--timeout", timeout_value))

    app["prep-cmd"] = [{
        "do": f"sunshine-session-do {selector}",
        "undo": "sunshine-session-undo " + " ".join(undo_args),
    }]


def configure_flatpak_commands(app: Dict[str, Any]) -> None:
    """Run application and lifecycle commands on the host from Flatpak Sunshine."""
    has_commands = bool(app.get("cmd") or app.get("detached") or app.get("prep-cmd"))
    if not has_commands:
        return

    prefix = "flatpak-spawn --host"
    if app.get("working-dir"):
        app["working-dir"] = "/"

    if app.get("cmd"):
        app["cmd"] = f"{prefix} {app['cmd']}"
    if app.get("detached"):
        app["detached"] = [f"{prefix} {command}" for command in app["detached"]]
    for prep_command in app.get("prep-cmd") or []:
        if prep_command.get("do"):
            prep_command["do"] = f"{prefix} {prep_command['do']}"
        if prep_command.get("undo"):
            prep_command["undo"] = f"{prefix} {prep_command['undo']}"
