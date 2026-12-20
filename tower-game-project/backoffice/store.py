"""The local helper's item records (SQLite) and the game's item files.

Items are made in the Tower Studio (the game server's admin page, Items tab): it owns them (MySQL).
This helper keeps a copy of each item it makes art for, so its jobs know what to draw, and writes
the files of the next build when the studio exports:

* backoffice/data/backoffice.db  the working database (not in git)
* backoffice/data/catalog.json   every item, drafts and art briefs included (in git): the studio's
                                 "Import drafts" reads it into a fresh database
* data/items.json                what the GAME loads (+ the server's copy): written by the studio's Export
"""

import json
import re
import sqlite3
import threading
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent                      # tower-game-project/
DATA = HERE / "data"
DB_PATH = DATA / "backoffice.db"
CATALOG = DATA / "catalog.json"
GAME_ITEMS = PROJECT / "data" / "items.json"
# the online server rolls loot too: it keeps the same file (server/src/main/resources)
SERVER_ITEMS = PROJECT / "server" / "src" / "main" / "resources" / "items.json"
GAME_DATA_GD = PROJECT / "scripts" / "game_data.gd"
MODELS = PROJECT / "assets" / "models" / "items"
ICONS = PROJECT / "assets" / "icons" / "items"
MEDIA = HERE / "media"

FIELDS = ["id", "name", "slot", "model", "damage", "armor", "set_id", "min_level", "hides", "desc",
          "art_brief", "notes", "status", "sort", "created", "updated"]
STATUSES = ["idea", "concept", "modeled", "published"]
ID_RE = re.compile(r"^[a-z][a-z0-9_]{1,40}$")

_lock = threading.RLock()


def _conn() -> sqlite3.Connection:
    DATA.mkdir(exist_ok=True)
    c = sqlite3.connect(DB_PATH, check_same_thread=False)
    c.row_factory = sqlite3.Row
    return c


def game_meta() -> dict:
    """Slots and sets as the game defines them (read from scripts/game_data.gd)."""
    src = GAME_DATA_GD.read_text(encoding="utf-8")
    slots = {}
    block = src[src.index("const SLOTS := {"):]
    block = block[:block.index("\n}\n")]
    for m in re.finditer(r'^\t"(\w+)": \{"name": "([^"]+)"(.*)\},?$', block, re.M):
        slots[m.group(1)] = {"name": m.group(2), "jewelry": '"jewelry": true' in m.group(3),
                             "body_gear": '"socket": ""' in m.group(3)}
    sets = {}
    block = src[src.index("const SETS := {"):]
    block = block[:block.index("\n}\n")]
    for m in re.finditer(r'^\t"(\w+)": \{"name": "([^"]+)", "color": Color\(([^)]*)\)', block, re.M):
        rgb = [float(x) for x in m.group(3).split(",")[:3]]
        sets[m.group(1)] = {"name": m.group(2), "color": "#%02x%02x%02x" % tuple(round(v * 255) for v in rgb)}
    return {"slots": slots, "sets": sets, "statuses": STATUSES}


def init() -> None:
    with _lock, _conn() as c:
        c.execute("""CREATE TABLE IF NOT EXISTS items (
            id TEXT PRIMARY KEY, name TEXT NOT NULL, slot TEXT NOT NULL, model TEXT NOT NULL,
            damage REAL, armor REAL, set_id TEXT, min_level INTEGER, hides TEXT, desc TEXT DEFAULT '',
            art_brief TEXT DEFAULT '', notes TEXT DEFAULT '', status TEXT NOT NULL DEFAULT 'idea',
            sort INTEGER NOT NULL DEFAULT 0, created REAL, updated REAL)""")
        c.execute("""CREATE TABLE IF NOT EXISTS jobs (
            id INTEGER PRIMARY KEY AUTOINCREMENT, item_id TEXT, kind TEXT NOT NULL, notes TEXT DEFAULT '',
            status TEXT NOT NULL, summary TEXT DEFAULT '', cost REAL DEFAULT 0,
            created REAL, started REAL, ended REAL)""")
        for col in ("session TEXT", "version INTEGER", "suggest TEXT"):  # the AI forge (added later)
            try:
                c.execute(f"ALTER TABLE jobs ADD COLUMN {col}")
            except sqlite3.OperationalError:
                pass
        # jobs still "running" when the server stopped never finished
        c.execute("UPDATE jobs SET status='failed', summary='server stopped' WHERE status IN ('queued','running')")
        if c.execute("SELECT COUNT(*) FROM items").fetchone()[0] == 0:
            _seed(c)


def _seed(c: sqlite3.Connection) -> None:
    """Empty database: take the catalog mirror, else the game's published items."""
    now = time.time()
    if CATALOG.exists():
        rows = json.loads(CATALOG.read_text(encoding="utf-8"))["items"]
    else:
        rows = []
        for i, it in enumerate(json.loads(GAME_ITEMS.read_text(encoding="utf-8"))["items"]):
            rows.append({**it, "set_id": it.get("set"), "status": "published", "sort": i * 10})
    for r in rows:
        r.setdefault("created", now)
        r.setdefault("updated", now)
        _write(c, r, insert=True)


def _write(c, item: dict, insert: bool) -> None:
    row = {k: item.get(k) for k in FIELDS}
    row["hides"] = json.dumps(row["hides"]) if row["hides"] is not None else None
    for k in ("desc", "art_brief", "notes"):
        row[k] = row[k] or ""
    if insert:
        c.execute(f"INSERT INTO items ({','.join(FIELDS)}) VALUES ({','.join('?' * len(FIELDS))})",
                  [row[k] for k in FIELDS])
    else:
        sets = ",".join(f"{k}=?" for k in FIELDS if k != "id")
        c.execute(f"UPDATE items SET {sets} WHERE id=?", [row[k] for k in FIELDS if k != "id"] + [row["id"]])


def _row(r: sqlite3.Row) -> dict:
    d = dict(r)
    d["hides"] = json.loads(d["hides"]) if d["hides"] else None
    return d


def _mirror(c) -> None:
    items = [_row(r) for r in c.execute("SELECT * FROM items ORDER BY sort, id")]
    for it in items:
        it.pop("created", None)
        it.pop("updated", None)
    CATALOG.write_text(json.dumps({"items": items}, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


def files_of(item: dict) -> dict:
    m = item["model"]
    media = MEDIA / item["id"]

    def stamp(p: Path):
        return int(p.stat().st_mtime) if p.exists() else None
    return {
        "glb": stamp(MODELS / f"{m}.glb"), "icon": stamp(ICONS / f"{m}.png"),
        "concept": stamp(media / "concept.png"), "preview_game": stamp(media / "preview_game.png"),
        "preview_front": stamp(media / "preview_front.png"),
    }


def list_items() -> list:
    with _lock, _conn() as c:
        items = [_row(r) for r in c.execute("SELECT * FROM items ORDER BY sort, id")]
    for it in items:
        it["files"] = files_of(it)
    return items


def get(item_id: str) -> dict | None:
    for it in list_items():
        if it["id"] == item_id:
            return it
    return None


def _clean(data: dict, meta: dict) -> dict:
    out = {}
    if "name" in data:
        out["name"] = str(data["name"]).strip()
        if not out["name"]:
            raise ValueError("name is required")
    if "slot" in data:
        if data["slot"] not in meta["slots"]:
            raise ValueError(f"unknown slot {data['slot']}")
        out["slot"] = data["slot"]
    if "model" in data:
        if not ID_RE.match(str(data["model"])):
            raise ValueError("model id: lowercase letters, digits and _")
        out["model"] = data["model"]
    for k in ("damage", "armor"):
        if k in data:
            out[k] = None if data[k] in (None, "") else float(data[k])
    if "min_level" in data:
        out["min_level"] = None if data["min_level"] in (None, "") else int(data["min_level"])
    if "set_id" in data:
        if data["set_id"] and data["set_id"] not in meta["sets"]:
            raise ValueError(f"unknown set {data['set_id']} (sets live in game_data.gd SETS)")
        out["set_id"] = data["set_id"] or None
    if "hides" in data:
        h = data["hides"]
        out["hides"] = None if h is None else [str(x) for x in h]
    for k in ("desc", "art_brief", "notes"):
        if k in data:
            out[k] = str(data[k])
    if "status" in data:
        if data["status"] not in STATUSES:
            raise ValueError("bad status")
        out["status"] = data["status"]
    if "sort" in data:
        out["sort"] = int(data["sort"])
    return out


def update(item_id: str, data: dict) -> dict:
    meta = game_meta()
    fields = _clean(data, meta)
    with _lock, _conn() as c:
        r = c.execute("SELECT * FROM items WHERE id=?", (item_id,)).fetchone()
        if not r:
            raise KeyError(item_id)
        item = {**_row(r), **fields, "updated": time.time()}
        _write(c, item, insert=False)
        _mirror(c)
    return get(item_id)


def _status(item: dict, draft: bool) -> str:
    if not draft:
        return "published"
    f = files_of(item)
    return "modeled" if f["glb"] and f["icon"] else "concept" if f["concept"] else "idea"


def _from_studio(item_id: str, d: dict) -> dict:
    """A studio definition (game fields + art_brief, notes, draft) as a row of this database."""
    if not ID_RE.match(item_id):
        raise ValueError("bad item id")
    row = {"id": item_id, "name": d.get("name") or item_id, "slot": d.get("slot", "weapon"), "model": d.get("model") or item_id,
           "damage": d.get("damage"), "armor": d.get("armor"), "set_id": d.get("set") or None,
           "min_level": d.get("min_level"), "hides": d.get("hides"), "desc": d.get("desc", ""),
           "art_brief": d.get("art_brief", ""), "notes": d.get("notes", "")}
    if not ID_RE.match(str(row["model"])):
        raise ValueError("bad model id")
    row["status"] = _status(row, bool(d.get("draft")))
    return row


def upsert(item_id: str, d: dict) -> dict:
    """The studio sends the item with every art job: keep this copy up to date."""
    row = _from_studio(item_id, d)
    with _lock, _conn() as c:
        old = c.execute("SELECT * FROM items WHERE id=?", (item_id,)).fetchone()
        now = time.time()
        if old:
            _write(c, {**_row(old), **row, "updated": now}, insert=False)
        else:
            top = c.execute("SELECT COALESCE(MAX(sort), 0) FROM items").fetchone()[0]
            _write(c, {**row, "sort": top + 10, "created": now, "updated": now}, insert=True)
        _mirror(c)
    return get(item_id)


def write_export(data: dict) -> dict:
    """The studio's "Export for the build": data/items.json (+ the server's copy) and the catalog."""
    items = data.get("items")
    catalog = data.get("catalog")
    if not isinstance(items, list) or not items or not isinstance(catalog, list):
        raise ValueError("no items in it")
    ids = set()
    for it in items:
        if not isinstance(it, dict) or not ID_RE.match(str(it.get("id", ""))) or not it.get("name") or not it.get("slot"):
            raise ValueError("every item needs an id, a name and a slot")
        if it["id"] in ids:
            raise ValueError("twice the same id: " + it["id"])
        ids.add(it["id"])
        if "damage" in it:  # JSON from the browser turns 1.0 into 1: keep the file's look
            it["damage"] = float(it["damage"])
        if "armor" in it:
            it["armor"] = int(it["armor"]) if float(it["armor"]).is_integer() else float(it["armor"])
    text = json.dumps({"version": 1, "items": items}, ensure_ascii=False, indent=1) + "\n"
    GAME_ITEMS.write_text(text, encoding="utf-8", newline="\n")
    written = [str(GAME_ITEMS.relative_to(PROJECT)).replace("\\", "/")]
    if SERVER_ITEMS.parent.exists():
        SERVER_ITEMS.write_text(text, encoding="utf-8", newline="\n")
        written.append(str(SERVER_ITEMS.relative_to(PROJECT)).replace("\\", "/"))
    with _lock, _conn() as c:
        known = {r["id"]: _row(r) for r in c.execute("SELECT * FROM items")}
        now = time.time()
        c.execute("DELETE FROM items")
        for i, d in enumerate(catalog):
            row = _from_studio(d["id"], d)
            old = known.get(d["id"], {})
            _write(c, {**row, "sort": int(d.get("sort", (i + 1) * 10)), "created": old.get("created", now), "updated": now}, insert=True)
        _mirror(c)
    written.append(str(CATALOG.relative_to(PROJECT)).replace("\\", "/"))
    return {"ok": True, "count": len(items), "written": written}


# ------------------------------------------------------------------ jobs

def job_add(item_id, kind: str, notes: str = "") -> int:
    with _lock, _conn() as c:
        cur = c.execute("INSERT INTO jobs (item_id, kind, notes, status, created) VALUES (?,?,?,?,?)",
                        (item_id, kind, notes, "queued", time.time()))
        return cur.lastrowid


def job_set(job_id: int, **fields) -> None:
    with _lock, _conn() as c:
        sets = ",".join(f"{k}=?" for k in fields)
        c.execute(f"UPDATE jobs SET {sets} WHERE id=?", list(fields.values()) + [job_id])


def job_get(job_id: int) -> dict | None:
    with _lock, _conn() as c:
        r = c.execute("SELECT * FROM jobs WHERE id=?", (job_id,)).fetchone()
    return dict(r) if r else None


def jobs(item_id=None, limit: int = 30) -> list:
    with _lock, _conn() as c:
        if item_id:
            rows = c.execute("SELECT * FROM jobs WHERE item_id=? ORDER BY id DESC LIMIT ?", (item_id, limit))
        else:
            rows = c.execute("SELECT * FROM jobs ORDER BY id DESC LIMIT ?", (limit,))
        return [dict(r) for r in rows]


def last_session(item_id: str) -> str | None:
    """The Claude Code session that last built this item (the forge continues it)."""
    with _lock, _conn() as c:
        r = c.execute("SELECT session FROM jobs WHERE item_id=? AND kind IN ('model','refine') AND status='done' "
                      "AND session IS NOT NULL ORDER BY id DESC LIMIT 1", (item_id,)).fetchone()
    return r[0] if r else None


def next_queued() -> dict | None:
    with _lock, _conn() as c:
        r = c.execute("SELECT * FROM jobs WHERE status='queued' ORDER BY id LIMIT 1").fetchone()
    return dict(r) if r else None
