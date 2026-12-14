"""MCP server that lets Claude Code build 3D models in Blender for the tower game.

It talks to bridge.py running inside Blender (127.0.0.1:9877). If no Blender window with the
add-on is listening, it starts Blender headless by itself. Local only, no telemetry.
"""

import json
import os
import socket
import subprocess
import tempfile
import time
from pathlib import Path

from mcp.server.mcpserver import Image, MCPServer

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent.parent  # tower-game-project/
BRIDGE = HERE / "bridge.py"
PORT = int(os.environ.get("TOWER_BLENDER_PORT", "9877"))
BLENDER = os.environ.get(
    "BLENDER_EXE", r"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe")
PREVIEW_DIR = Path(tempfile.gettempdir()) / "tower_blender_previews"

_headless: subprocess.Popen | None = None

mcp = MCPServer(
    "blender",
    instructions=(
        "Build low-poly 3D models for the tower game (Godot 4, dark Amazon jungle, Diablo-1 mood) "
        "in Blender. Write bpy code with execute_blender_code, look at the result with "
        "render_preview, then export_glb into tower-game-project/assets/models/. Relative paths "
        "are relative to tower-game-project/. Blender units = Godot meters, +Z up in Blender "
        "becomes +Y up in Godot; the hero is about 1.8 m tall."
    ),
)


def _call(cmd: str, timeout: float = 900, **args) -> dict:
    _ensure_blender()
    with socket.create_connection(("127.0.0.1", PORT), timeout=timeout) as s:
        s.sendall((json.dumps({"cmd": cmd, "args": args}) + "\n").encode("utf-8"))
        data = b""
        while not data.endswith(b"\n"):
            chunk = s.recv(65536)
            if not chunk:
                break
            data += chunk
    return json.loads(data.decode("utf-8"))


def _listening() -> bool:
    try:
        with socket.create_connection(("127.0.0.1", PORT), timeout=0.5):
            return True
    except OSError:
        return False


def _ensure_blender() -> None:
    global _headless
    if _listening():
        return
    if not Path(BLENDER).exists():
        raise RuntimeError(f"Blender not found at {BLENDER}; set BLENDER_EXE.")
    log = open(HERE / "headless.log", "w", encoding="utf-8")
    _headless = subprocess.Popen(
        [BLENDER, "-b", "--factory-startup", "--python", str(BRIDGE)],
        stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT,
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
    )
    for _ in range(240):
        if _listening():
            return
        if _headless.poll() is not None:
            raise RuntimeError(f"Headless Blender exited; see {HERE / 'headless.log'}")
        time.sleep(0.25)
    raise RuntimeError("Headless Blender did not start in 60 s")


def _resolve(path: str) -> str:
    p = Path(path)
    if not p.is_absolute():
        p = PROJECT / p
    return str(p.resolve())


def _text(reply: dict) -> str:
    if not reply.get("ok", False):
        return "ERROR\n" + (reply.get("stdout") or "") + reply.get("error", "")
    parts = []
    if reply.get("stdout"):
        parts.append(reply["stdout"].rstrip())
    rest = {k: v for k, v in reply.items() if k not in ("ok", "stdout")}
    if rest:
        parts.append(json.dumps(rest, indent=1))
    return "\n".join(parts) or "ok"


@mcp.tool()
def blender_status() -> str:
    """Which Blender is connected (window or headless), its version and open file."""
    return _text(_call("ping", timeout=30))


@mcp.tool()
def execute_blender_code(code: str) -> str:
    """Run Python (bpy, bmesh, mathutils, math are imported) inside Blender. Variables persist
    between calls. print() output is returned; assign `result = ...` to return a value."""
    return _text(_call("exec", code=code))


@mcp.tool()
def get_scene_info() -> str:
    """List the objects in the scene (type, location, dimensions, vertex counts, materials)."""
    return _text(_call("scene_info", timeout=60))


@mcp.tool()
def render_preview(view: str = "iso", size: int = 768, engine: str = "workbench") -> Image | str:
    """Render the visible objects from a framed camera and return the picture.
    view: iso | game (the in-game camera angle) | front | back | left | right | top.
    engine: workbench (fast, clay look with material colors) or eevee (real materials/lights)."""
    PREVIEW_DIR.mkdir(exist_ok=True)
    path = PREVIEW_DIR / f"preview_{view}_{int(time.time() * 1000)}.png"
    reply = _call("render", view=view, size=max(128, min(size, 2048)), engine=engine, path=str(path))
    if not reply.get("ok"):
        return _text(reply)
    return Image(path=path)


@mcp.tool()
def export_glb(path: str, selected_only: bool = False) -> str:
    """Export the scene (or the selection) as .glb for Godot, applying modifiers and including
    animations. Relative paths are relative to tower-game-project/, e.g. assets/models/jaguar.glb."""
    return _text(_call("export_glb", path=_resolve(path), selected_only=selected_only))


@mcp.tool()
def save_blend(path: str) -> str:
    """Save the current scene as a .blend source file (relative to tower-game-project/),
    e.g. art/jaguar.blend."""
    return _text(_call("save", path=_resolve(path)))


@mcp.tool()
def open_blend(path: str) -> str:
    """Open a .blend file (relative to tower-game-project/)."""
    return _text(_call("open", path=_resolve(path)))


@mcp.tool()
def reset_scene() -> str:
    """Start from an EMPTY scene. In the Blender window this discards unsaved work."""
    return _text(_call("reset", timeout=60))


def _stop_headless() -> None:
    """Close the headless Blender we started (never a Blender window you opened)."""
    if _headless is not None and _headless.poll() is None:
        try:
            _call("quit", timeout=5)
            _headless.wait(timeout=10)
        except Exception:
            _headless.kill()


if __name__ == "__main__":
    try:
        mcp.run()
    finally:
        _stop_headless()
