"""Background jobs, run one at a time (Blender is shared):

* concept  Claude Code + the LibreSprite MCP draws a pixel-art concept -> media/<id>/concept.png
* model    Claude Code + the Blender MCP writes the item's builder in art/scripts/, exports
           assets/models/items/<model>.glb and its icon, then a preview runs
* refine   the AI FORGE: the designer's next prompt ("blade longer") continues the same Claude Code session
           (--resume), so Claude remembers what it built; then exports and previews like a model job
* preview  Blender directly (no AI): the hero wearing the item -> media/<id>/preview_*.png

Every finished model/refine job is kept as a VERSION (data/versions/<id>/<n>/: the .glb, icon, previews
and the builder scripts), so the designer can compare and go back.
* smoke    the game's headless smoke test (Godot)

Every job writes a readable log to backoffice/data/logs/<job>.log.
"""

import hashlib
import json
import os
import re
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
VERSIONS = store.DATA / "versions"
SCRIPTS = [PROJECT / "art" / "scripts" / "build_items.py", PROJECT / "art" / "scripts" / "body_gear.py"]
FORGE_TOOLS = ["mcp__blender", "Read", "Edit", "Write", "Glob", "Grep"]
CARD_RE = re.compile(r"^\s*\**CARD\**:\s*(.+?)\s*$", re.M)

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
        elif job["kind"] in ("model", "refine"):
            ok, summary, cost = _forge(job, item, say)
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


# ------------------------------------------------------------------ the AI forge (model + refine, versions)

def _forge(job: dict, item: dict, say) -> tuple:
    """Builds or changes the item's model. A refine continues the Claude session that built it."""
    session = store.last_session(item["id"]) if job["kind"] == "refine" else None
    state = _state(item["id"])
    ok, summary, cost, sid, used = False, "", 0.0, None, 0
    if session:
        note = ""
        if state.get("restored"):
            note = (f"Note: since your last change the designer went back to version {state['restored']}: the builder script "
                    "and the exported files were restored to it. Continue from that version.\n")
        say(f"(continuing Claude session {session[:8]}…)")
        ok, summary, cost, sid, used = _claude_full(_prompt("refine", item, job["notes"]).replace("{restored}", note),
                                               FORGE_TOOLS, say, resume=session)
        if not ok and not used:
            say("\nCould not continue that session: starting a fresh one.\n")
            session = None
    if not session:
        notes = job["notes"]
        if job["kind"] == "refine":
            notes = "The model exists already: CHANGE it as the designer asks: " + notes
        ok, summary, cost2, sid, used = _claude_full(_prompt("model", item, notes), FORGE_TOOLS, say)
        cost += cost2
    files = store.files_of(item)
    if ok and not (files["glb"] and files["icon"]):
        ok, summary = False, "Claude finished but the .glb or icon is missing. " + summary
    card = None
    m = CARD_RE.findall(summary or "")
    if m:
        card = m[-1].strip().strip('"')[:300]
        summary = CARD_RE.sub("", summary).strip()
    fields = {"session": sid, "suggest": card}
    if ok:
        if item["status"] in ("idea", "concept"):
            store.update(item["id"], {"status": "modeled"})
        say("\n== preview ==")
        _preview(store.get(item["id"]), say)
        fields["version"] = _snapshot(store.get(item["id"]), job, summary, cost)
        say(f"saved as version {fields['version']}")
    store.job_set(job["id"], **fields)
    return ok, summary, cost


def _sha(p: Path):
    return hashlib.sha1(p.read_bytes()).hexdigest() if p.exists() else None


def _state(item_id: str) -> dict:
    p = VERSIONS / item_id / "state.json"
    return json.loads(p.read_text(encoding="utf-8")) if p.exists() else {}


def _set_state(item_id: str, state: dict) -> None:
    (VERSIONS / item_id).mkdir(parents=True, exist_ok=True)
    (VERSIONS / item_id / "state.json").write_text(json.dumps(state), encoding="utf-8")


def _files(item: dict) -> dict:
    """Where an item's art lives now -> its name inside a version folder."""
    media = store.MEDIA / item["id"]
    return {store.MODELS / f"{item['model']}.glb": "model.glb", store.ICONS / f"{item['model']}.png": "icon.png",
            media / "preview_game.png": "preview_game.png", media / "preview_front.png": "preview_front.png"}


def _snapshot(item: dict, job: dict, summary: str, cost: float) -> int:
    base = VERSIONS / item["id"]
    n = max([int(p.name) for p in base.glob("*") if p.name.isdigit()] or [0]) + 1
    out = base / str(n)
    (out / "scripts").mkdir(parents=True, exist_ok=True)
    for src, name in _files(item).items():
        if src.exists():
            shutil.copy2(src, out / name)
    for s in SCRIPTS:
        if s.exists():
            shutil.copy2(s, out / "scripts" / s.name)
    meta = {"n": n, "job": job["id"], "kind": job["kind"], "prompt": job["notes"], "summary": summary, "cost": cost,
            "at": time.time(), "model": item["model"], "scripts": {s.name: _sha(s) for s in SCRIPTS}}
    (out / "meta.json").write_text(json.dumps(meta, ensure_ascii=False, indent=1), encoding="utf-8")
    _set_state(item["id"], {"current": n})
    return n


def versions_of(item_id: str) -> dict:
    base = VERSIONS / item_id
    out = []
    for p in sorted((p for p in base.glob("*") if p.name.isdigit()), key=lambda p: int(p.name)):
        try:
            meta = json.loads((p / "meta.json").read_text(encoding="utf-8"))
        except (OSError, ValueError):
            continue
        meta["files"] = sorted(f.name for f in p.iterdir() if f.is_file() and f.name != "meta.json")
        meta.pop("scripts", None)
        out.append(meta)
    return {"versions": out, "current": _state(item_id).get("current")}


def restore(item_id: str, n: int) -> dict:
    """Back to version n: its model, icon, previews and builder scripts. Refused if art/scripts changed since the
    current version (another item's job or a hand edit): restoring the whole files would undo that work."""
    item = store.get(item_id)
    if not item:
        raise ValueError("no such item")
    if any(j["status"] in ("queued", "running") for j in store.jobs(item_id)):
        raise ValueError("wait for the job of this item to finish")
    base = VERSIONS / item_id
    state = _state(item_id)
    src = base / str(n)
    if not (src / "meta.json").exists():
        raise ValueError(f"no version {n}")
    cur = state.get("current")
    if cur == n:
        return versions_of(item_id)
    if cur:
        cur_meta = json.loads((base / str(cur) / "meta.json").read_text(encoding="utf-8"))
        changed = [s.name for s in SCRIPTS if cur_meta["scripts"].get(s.name) != _sha(s)]
        if changed:
            raise ValueError(f"art/scripts ({', '.join(changed)}) changed since version {cur} (another item's AI job or a "
                             "hand edit): going back would undo that. Ask the AI to change it back instead.")
    meta = json.loads((src / "meta.json").read_text(encoding="utf-8"))
    for dst, name in _files({**item, "model": meta.get("model", item["model"])}).items():
        if (src / name).exists():
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src / name, dst)   # (a new mtime: Godot reimports it, browsers fetch it again)
    for s in SCRIPTS:
        if (src / "scripts" / s.name).exists():
            shutil.copyfile(src / "scripts" / s.name, s)
    _set_state(item_id, {"current": n, "restored": n})
    return versions_of(item_id)


STEPS = {"mcp__blender__execute_blender_code": "Working in Blender", "mcp__blender__render_preview": "Looking at a render",
         "mcp__blender__export_glb": "Exporting the model", "mcp__blender__save_blend": "Saving the .blend",
         "mcp__blender__reset_scene": "Clearing the scene", "mcp__blender__get_scene_info": "Checking the scene",
         "mcp__blender__blender_status": "Connecting to Blender", "Read": "Reading", "Edit": "Writing the builder",
         "Write": "Writing the builder", "Glob": "Studying other items", "Grep": "Studying other items"}


def step_of(job_id: int) -> dict:
    """What a running job is doing now (for the forge's live line): the last tool, the last thing Claude said."""
    p = log_path(job_id)
    if not p.exists():
        return {"step": "Starting", "said": "", "tools": 0}
    text = p.read_text(encoding="utf-8", errors="replace")
    lines = [ln for ln in text.splitlines() if ln.strip()]
    step, said = "Thinking", ""
    tools = sum(1 for ln in lines if ln.startswith("» "))
    for ln in reversed(lines):
        if ln.startswith("== preview"):
            step = "Rendering the previews"
            break
        if ln.startswith("» "):
            name = ln[2:].split(" ", 1)[0]
            step = STEPS.get(name, name.replace("mcp__blender__", "Blender: "))
            if name == "Read":
                m = re.search(r'"file_path": "([^"]+)"', ln)
                if m:
                    step += " " + m.group(1).replace("\\\\", "/").split("/")[-1]
            break
    for ln in reversed(lines):
        if not ln.startswith(("» ", "  ! ", "$ ", "(", "==", "saved", "blender:")):
            said = ln.strip()[:240]
            break
    return {"step": step, "said": said, "tools": tools}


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


def _claude(prompt: str, allowed: list, say, resume: str | None = None) -> tuple:
    """Runs Claude Code headless: (ok, result, cost). The forge uses _claude_full (+ session id, tools used)."""
    return _claude_full(prompt, allowed, say, resume)[:3]


def _claude_full(prompt: str, allowed: list, say, resume: str | None = None) -> tuple:
    if not tools()["claude"]:
        raise RuntimeError("Claude Code CLI not found (install it or set CLAUDE_EXE)")
    cmd = [CLAUDE, "-p", "--output-format", "stream-json", "--verbose",
           "--mcp-config", str(REPO / ".mcp.json"), "--strict-mcp-config",
           "--permission-mode", "acceptEdits"]
    if resume:
        cmd += ["--resume", resume]
    cmd += ["--allowedTools", *allowed]
    say("$ claude -p (allowed: %s)\n" % ", ".join(allowed))
    proc = subprocess.Popen(cmd, cwd=REPO, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace",
                            creationflags=NO_WINDOW)
    _current["proc"] = proc
    proc.stdin.write(prompt)
    proc.stdin.close()
    result, ok, cost, session, used = "", False, 0.0, None, 0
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
        session = msg.get("session_id") or session
        if t == "assistant":
            for part in msg.get("message", {}).get("content", []):
                if part.get("type") == "text" and part["text"].strip():
                    say(part["text"])
                elif part.get("type") == "tool_use":
                    used += 1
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
    return ok and proc.returncode == 0, result, cost, session, used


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
