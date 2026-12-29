#!/usr/bin/env python3
"""MCP server for the Omarchy Notch (+ Draw companion).

Exposes the omarchy-shell IPC as tools so an agent can pop answer bubbles,
summon/dismiss the prompt pill, and toggle draw mode.

Run:  .venv/bin/python notch_mcp.py   (stdio transport)
"""
import os
import shutil
import subprocess

from mcp.server.fastmcp import FastMCP

# The gateway may spawn us without the desktop env; omarchy-shell needs both.
os.environ.setdefault("OMARCHY_PATH", "/usr/share/omarchy")
if not os.environ.get("WAYLAND_DISPLAY"):
    # omarchy-shell recovers the display from the wayland socket itself,
    # but give it the runtime dir hint anyway.
    os.environ.setdefault("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")

OMARCHY_SHELL = shutil.which("omarchy-shell") or "/usr/sbin/omarchy-shell"

mcp = FastMCP("notch")


def _ipc(target: str, method: str, *args: str) -> str:
    cmd = [OMARCHY_SHELL, target, method, *args]
    try:
        proc = subprocess.run(
            cmd, capture_output=True, text=True, timeout=10, check=False
        )
    except FileNotFoundError:
        return "error: omarchy-shell not found"
    except subprocess.TimeoutExpired:
        return "error: IPC call timed out (shell not running?)"
    out = (proc.stdout or "").strip()
    err = (proc.stderr or "").strip()
    if proc.returncode != 0:
        return f"error (rc={proc.returncode}): {err or out or 'unknown'}"
    return out or err or "ok"


@mcp.tool()
def notch_show(text: str) -> str:
    """Pop a rich answer bubble at the top-center of the screen (Omarchy notch).

    Use this to show the user a finished answer, status, or any long text
    without stealing focus. Short one-liners auto-hide after a few seconds.
    """
    return _ipc("notch", "show", text)


@mcp.tool()
def notch_hide() -> str:
    """Hide the current notch bubble early."""
    return _ipc("notch", "hide")


@mcp.tool()
def notch_progress(text: str) -> str:
    """Show a LIVE progress bubble that stays on screen while a long job runs.

    Call again with updated text to refresh it in place (same card, ⏳ header).
    Finish with notch_done() — it replaces the card with the final result.
    """
    return _ipc("notch", "progress", text)


@mcp.tool()
def notch_done(text: str) -> str:
    """Replace the live progress bubble with the final result and auto-hide.

    Call this when a long job finishes; text = the result summary.
    """
    return _ipc("notch", "done", text)


@mcp.tool()
def notch_ask(question: str, options: str) -> str:
    """Pop a question card with clickable action buttons on the user's screen.

    options = JSON array of up to 3 objects: {"label": "...", "cmd": "shell command"}.
    Clicking a button runs its shell command and closes the card. Use for
    approvals (e.g. ARTEX gate: approve/deny), yes/no decisions, or anything
    where a click beats typing.
    """
    return _ipc("notch", "ask", question, options)


@mcp.tool()
def notch_history() -> str:
    """Open the bubble history view (last 30 bubbles the notch has shown)."""
    return _ipc("notch", "history")


@mcp.tool()
def notch_toggle() -> str:
    """Summon or dismiss the notch prompt pill (the input overlay)."""
    return _ipc("notch", "toggle")


@mcp.tool()
def draw_toggle() -> str:
    """Toggle fullscreen draw/annotation mode (pens, arrows, boxes)."""
    return _ipc("draw", "toggle")


@mcp.tool()
def draw_clear() -> str:
    """Wipe all annotation strokes from the draw layer."""
    return _ipc("draw", "clear")


if __name__ == "__main__":
    mcp.run(transport="stdio")