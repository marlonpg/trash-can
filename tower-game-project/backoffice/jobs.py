"""Background jobs, run one at a time (Blender is shared):

* concept  Claude Code + the LibreSprite MCP draws a pixel-art concept -> media/<id>/concept.png
* model    Claude Code + the Blender MCP writes the item's builder in art/scripts/, exports
           assets/models/items/<model>.glb and its icon, then a preview runs
* preview  Blender directly (no AI): the hero wearing the item -> media/<id>/preview_*.png
* smoke    the game's headless smoke test (Godot)

Every job writes a readable log to backoffice/data/logs/<job>.log.
"""

import json
import os
import shutil
import socket
import subprocess
import threading
import time
import traceback
from pathlib import Path

import store

HERE = store.HERE
PROJECT = store.PROJECT
REPO = PROJECT.parent                     # trash-can/ (has .mcp.json and CLAUDE.md)
LOGS = store.DATA / "logs"
PROMPTS = HERE / "prompts"
BRIDGE = PROJECT / "tools" / "blender_mcp" / "bridge.py"
PORT = int(os.environ.get("TOWER_BLENDER_PORT", "9877"))
BLENDER = os.environ.get("BLENDER_EXE", r"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe")
LIBRESPRITE = os.environ.get("LIBRESPRITE_EXE", r"C:\Program Files\LibreSprite\libresprite.exe")
GODOT = os.environ.get("GODOT_EXE", os.path.expandvars(
    r"%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe"
    r"\Godot_v4.8-stable_win64_console.exe"))
CLAUDE = os.environ.get("CLAUDE_EXE") or shutil.which("claude") or ""
NO_WINDOW = getattr(subprocess, "CREATE_NO_WINDOW", 0)

_wake = threading.Event()
_current = {"id": None, "proc": None}
_headless = None


def tools() -> dict:
    """Which outside programs were found (the UI greys out what can't run)."""
    return {"claude": bool(CLAUDE) and Path(CLAUDE).exists(), "blender": Path(BLENDER).exists(),
            "libresprite": Path(LIBRESPRITE).exists(), "godot": Path(GODOT).exists()}


def log_path(job_id: int) -> Path:
    return LOGS / f"{job_id}.log"


def submit(item_id, kind: str, notes: str = "") -> int:
    job_id = store.job_add(item_id, kind, notes)
    _wake.set()
    return job_id


def cancel(job_id: int) -> bool:
    job = store.job_get(job_id)
    if not job:
        return False
    if job["status"] == "queued":
        store.job_set(job_id, status="cancelled", ended=time.time())
        return True
    if _current["id"] == job_id and _current["proc"] is not None:
        _current["killed"] = True
        _kill_tree(_current["proc"])
        return True
    return False


def _kill_tree(proc) -> None:
    if os.name == "nt":
        subprocess.run(["taskkill", "/F", "/T", "/PID", str(proc.pid)], capture_output=True,
                       creationflags=NO_WINDOW)
    else:
        proc.kill()


def start_worker() -> None:
    LOGS.mkdir(parents=True, exist_ok=True)
    threading.Thread(target=_worker, daemon=True).start()


def _worker() -> None:
    while True:
        job = store.next_queued()
        if job is None:
            _wake.wait(2.0)
            _wake.clear()
            continue
        _run(job)


def _run(job: dict) -> None:
    job_id = job["id"]
    store.job_set(job_id, status="running", started=time.time())
    _current["id"] = job_id
    log = open(log_path(job_id), "w", encoding="utf-8")

    def say(text: str) -> None:
        log.write(text.rstrip() + "\n")
        log.flush()
    status, summary, cost = "failed", "", 0.0
    try:
        item = store.get(job["item_id"]) if job["item_id"] else None
        if job["item_id"] and item is None:
            raise RuntimeError(f"item {job['item_id']} no longer exists")
        if job["kind"] == "concept":
            ok, summary, cost = _claude(_prompt("concept", item, job["notes"]),
                                        ["mcp__libresprite", "Read", "Glob", "Grep"], say)
            if ok and not (store.MEDIA / item["id"] / "concept.png").exists():
                ok, summary = False, "Claude finished but no concept.png was saved. " + summary
            if ok and item["status"] == "idea":
                store.update(item["id"], {"status": "concept"})
        elif job["kind"] == "model":
            ok, summary, cost = _claude(_prompt("model", item, job["notes"]),
                                        ["mcp__blender", "Read", "Edit", "Write", "Glob", "Grep"], say)
            files = store.files_of(item)
            if ok and not (files["glb"] and files["icon"]):
                ok, summary = False, "Claude finished but the .glb or icon is missing. " + summary
            if ok:
                if item["status"] in ("idea", "concept"):
                    store.update(item["id"], {"status": "modeled"})
                say("\n== preview ==")
                _preview(store.get(item["id"]), say)
        elif job["kind"] == "preview":
            _preview(item, say)
            ok, summary = True, "previews rendered"
        elif job["kind"] == "smoke":
            ok, summary = _smoke(say)
        else:
            raise RuntimeError(f"unknown job kind {job['kind']}")
        status = "done" if ok else "failed"
    except Exception as e:  # noqa: BLE001 - every failure ends up in the job log
        say(traceback.format_exc())
        summary = str(e)
    if _current.get("killed"):
        status, summary = "cancelled", "cancelled"
    _current.update(id=None, proc=None, killed=False)
    log.close()
    store.job_set(job_id, status=status, summary=summary[:2000], cost=cost, ended=time.time())


# ------------------------------------------------------------------ Claude Code

def _prompt(kind: str, item: dict, notes: str) -> str:
    meta = store.game_meta()
    slot = meta["slots"][item["slot"]]
    stat = (f"damage multiplier {item['damage']}" if item["slot"] == "weapon"
            else "jewelry (no armor)" if slot["jewelry"] else f"base armor {item['armor']}")
    concept = store.MEDIA / item["id"] / "concept.png"
    where = ("art/scripts/body_gear.py (GEAR: pieces built around the hero's rest pose and tagged with bones)"
             if slot["body_gear"] else "art/scripts/build_items.py (ITEMS: one object, origin at the attachment point)")
    if item["slot"] == "weapon":
        preview_call = f'mm["preview"](weapon="{item["model"]}")'
    elif item["slot"] == "helmet":
        preview_call = f'mm["preview"](helmet="{item["model"]}")'
    else:
        preview_call = f'mm["preview"](gear=("{item["model"]}",))'
    values = {
        "id": item["id"], "model": item["model"], "name": item["name"], "slot": item["slot"],
        "slot_name": slot["name"], "stat": stat, "set": item.get("set_id") or "none",
        "desc": item.get("desc") or "(none yet)", "art_brief": item.get("art_brief") or "(none: use the name and description)",
        "notes": notes.strip() or "(none)", "concept": str(concept.relative_to(REPO)).replace("\\", "/"),
        "has_concept": "yes" if concept.exists() else "no", "where": where, "preview_call": preview_call,
        "exists": "yes" if store.files_of(item)["glb"] else "no",
    }
    text = (PROMPTS / f"{kind}.md").read_text(encoding="utf-8")
    for k, v in values.items():
        text = text.replace("{" + k + "}", str(v))
    return text


def _claude(prompt: str, allowed: list, say) -> tuple:
    if not tools()["claude"]:
        raise RuntimeError("Claude Code CLI not found (install it or set CLAUDE_EXE)")
    cmd = [CLAUDE, "-p", "--output-format", "stream-json", "--verbose",
           "--mcp-config", str(REPO / ".mcp.json"), "--strict-mcp-config",
           "--permission-mode", "acceptEdits", "--allowedTools", *allowed]
    say("$ claude -p (allowed: %s)\n" % ", ".join(allowed))
    proc = subprocess.Popen(cmd, cwd=REPO, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace",
                            creationflags=NO_WINDOW)
    _current["proc"] = proc
    proc.stdin.write(prompt)
    proc.stdin.close()
    result, ok, cost = "", False, 0.0
    for line in proc.stdout:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except json.JSONDecodeError:
            say(line)
            continue
        t = msg.get("type")
        if t == "assistant":
            for part in msg.get("message", {}).get("content", []):
                if part.get("type") == "text" and part["text"].strip():
                    say(part["text"])
                elif part.get("type") == "tool_use":
                    say("» %s %s" % (part["name"], _short(part.get("input"))))
        elif t == "user":
            for part in msg.get("message", {}).get("content", []):
                if isinstance(part, dict) and part.get("type") == "tool_result" and part.get("is_error"):
                    say("  ! " + _short(part.get("content"), 400))
        elif t == "result":
            result = msg.get("result", "") or ""
            ok = not msg.get("is_error", False) and msg.get("subtype") == "success"
            cost = float(msg.get("total_cost_usd") or 0.0)
            say("\n== result (%s, $%.2f) ==\n%s" % ("ok" if ok else msg.get("subtype"), cost, result))
    proc.wait()
    return ok and proc.returncode == 0, result, cost


def _short(value, limit: int = 160) -> str:
    if isinstance(value, dict):
        value = {k: v for k, v in value.items()}
        for k in ("code", "content", "new_string", "old_string"):
            if k in value and isinstance(value[k], str) and len(value[k]) > 60:
                value[k] = value[k][:60] + "…"
    text = value if isinstance(value, str) else json.dumps(value, ensure_ascii=False)
    return text if len(text) <= limit else text[:limit] + "…"


# ------------------------------------------------------------------ Blender (direct, no AI)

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
    if not tools()["blender"]:
        raise RuntimeError(f"Blender not found at {BLENDER}; set BLENDER_EXE")
    out = open(LOGS / "blender_headless.log", "w", encoding="utf-8")
    _headless = subprocess.Popen([BLENDER, "-b", "--factory-startup", "--python", str(BRIDGE)],
                                 stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT,
                                 creationflags=NO_WINDOW)
    for _ in range(240):
        if _listening():
            return
        if _headless.poll() is not None:
            raise RuntimeError("headless Blender exited; see data/logs/blender_headless.log")
        time.sleep(0.25)
    raise RuntimeError("headless Blender did not start in 60 s")


def blender(cmd: str, timeout: float = 600, **args) -> dict:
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


def stop_blender() -> None:
    """Close the headless Blender this server started (never a Blender window you opened)."""
    if _headless is not None and _headless.poll() is None:
        try:
            blender("quit", timeout=5)
            _headless.wait(timeout=10)
        except Exception:  # noqa: BLE001
            _headless.kill()


def _preview(item: dict, say) -> None:
    """The hero wearing the item, from the game camera and from the front."""
    slot = store.game_meta()["slots"][item["slot"]]
    if item["slot"] == "weapon":
        call = f'preview(weapon="{item["model"]}")'
    elif item["slot"] == "helmet":
        call = f'preview(helmet="{item["model"]}")'
    else:
        call = f'preview(gear=("{item["model"]}",))'
    mm = str(PROJECT / "art" / "scripts" / "make_models.py")
    code = (f"mm = {{'__file__': {mm!r}}}\n"
            f"exec(compile(open({mm!r}, encoding='utf-8').read(), {mm!r}, 'exec'), mm)\n"
            f"mm[{call.split('(')[0]!r}]{call[call.index('('):]}\n")
    say(f"blender: {call}")
    reply = blender("exec", code=code)
    if not reply.get("ok"):
        raise RuntimeError("Blender: " + (reply.get("stdout") or "") + reply.get("error", ""))
    out = store.MEDIA / item["id"]
    out.mkdir(parents=True, exist_ok=True)
    for view in ("game", "front"):
        path = out / f"preview_{view}.png"
        reply = blender("render", view=view, size=640, engine="eevee", path=str(path))
        if not reply.get("ok"):
            say("eevee failed, using workbench: " + str(reply.get("error", ""))[:200])
            reply = blender("render", view=view, size=640, engine="workbench", path=str(path))
        if not reply.get("ok"):
            raise RuntimeError("render failed: " + str(reply.get("error")))
        say(f"saved {path.name}")
    if slot["jewelry"]:
        say("(jewelry is small on the hero: the icon and the 3D viewer show it better)")


# ------------------------------------------------------------------ Godot

def _smoke(say) -> tuple:
    if not tools()["godot"]:
        raise RuntimeError(f"Godot not found at {GODOT}; set GODOT_EXE")
    say("$ godot --headless -s res://tests/smoke_test.gd")
    proc = subprocess.Popen([GODOT, "--headless", "--path", str(PROJECT), "-s", "res://tests/smoke_test.gd"],
                            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            text=True, encoding="utf-8", errors="replace", creationflags=NO_WINDOW)
    _current["proc"] = proc
    fails, passed = [], False
    for line in proc.stdout:
        say(line.rstrip())
        if "FAIL" in line or "SCRIPT ERROR" in line:
            fails.append(line.strip())
        if "ALL CHECKS PASSED" in line:
            passed = True
    proc.wait()
    return passed and not fails, "all checks passed" if passed and not fails else "; ".join(fails[:8]) or "did not finish"
