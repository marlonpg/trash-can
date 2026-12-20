// Tower map editor: edits the floors the game server runs (stored in the database, table game_data).
// Generated floors ("maze", "wilds") are edited through their settings; hand-made floors ("painted")
// are painted pixel by pixel (2 pixels a metre) and things are placed on them.
"use strict";

const $ = (id) => document.getElementById(id);
const CODES = "FGWT";                       // Terrain.java: FOREST 0, GROUND 1, WATER 2, TRAIL 3
const COLORS = ["#1d3319", "#6b5a3f", "#2c5a6e", "#a08452"];
const OBJECT_TYPES = {
  start:  {label: "Start (stairs down)", color: "#7fd0ff", unique: true, fields: {}},
  stairs: {label: "Stairs up (the door)", color: "#ffd35a", unique: true, fields: {}},
  boss:   {label: "Boss spot (guardian)", color: "#ff5a3c", unique: true, fields: {}},
  pack:   {label: "Monster pack", color: "#e0703a", fields: {mob: "mob", n: [1, 30, 1], lvl: [0, 100, 1], r: [0.5, 10, 0.5], champ: [0, 1, 0.05], lead: "bool", ring: "bool"}},
  chest:  {label: "Chest", color: "#d8a03a", fields: {}},
  altar:  {label: "Altar", color: "#c080ff", unique: true, fields: {id: "altar"}},
  prop:   {label: "Prop (art)", color: "#8fbf6a", fields: {id: "prop", s: [0.3, 3, 0.05], rot: [0, 360, 5]}},
  light:  {label: "Light", color: "#fff1a0", fields: {color: "color", range: [1, 20, 0.5], energy: [0.1, 5, 0.1]}},
  text:   {label: "Story spot (message)", color: "#d0d0d0", fields: {text: "text", r: [1, 12, 0.5]}},
  totem:  {label: "Totem (blocks)", color: "#b05030", fields: {}},
};
const FIELD_HELP = {n: "how many", lvl: "level (0 = floor's level by depth)", r: "spread (m)", champ: "champion chance",
  lead: "a champion leads it", ring: "in a ring", s: "scale", rot: "turn (degrees)", range: "range (m)", energy: "brightness", text: "message"};

let meta = null;          // monsters, props, altars... from the server
let floorN = 1;
let def = null;           // the floor being edited (JSON)
let custom = false;
let seed = 1;
let preview = null;       // what the server built (grid, monsters, chests, problem)
let grid = null;          // painted maps: Uint8Array of codes, w x h pixels
let gw = 0, gh = 0, ppm = 2;
let tool = "select";
let selected = -1;        // index in H().objects
let cur = -1;             // which map: -1 the floor's own (a random roll), else def.variants[cur]
let dirty = false;
let view = {x: 0, z: 0, s: 8};   // metres at the canvas top-left, pixels per metre
const canvas = $("map");
const ctx = canvas.getContext("2d");
let ground = null;        // offscreen canvas with the ground pixels

// ------------------------------------------------------------------ server

async function api(path, opts = {}) {
  const r = await fetch("api/" + path, {headers: {"Content-Type": "application/json"}, ...opts});
  const body = await r.json().catch(() => ({error: "bad answer (" + r.status + ")"}));
  if (!r.ok) throw new Error(body.error || r.statusText);
  return body;
}

function status(msg, err = false) {
  $("status").textContent = msg;
  $("status").className = err ? "err" : "";
}

async function loadFloors(select) {
  const list = await api("floors");
  $("floor").innerHTML = "";
  for (const f of list) {
    const o = document.createElement("option");
    o.value = f.n;
    o.textContent = `Floor ${f.n} — ${f.name}${f.custom ? " (edited)" : ""}`;
    $("floor").appendChild(o);
  }
  $("floor").value = select;
}

async function openFloor(n) {
  if (dirty && !(await uiConfirm("You have changes on this floor that aren't saved. Drop them?", {title: "Unsaved changes", ok: "Drop them", danger: true}))) {
    $("floor").value = floorN;
    return;
  }
  const r = await api("floors/" + n);
  floorN = n;
  if (!$("tab-maps").hidden) history.replaceState(null, "", "#" + n);
  fitNext = true;
  setDef(r.def, r.custom);
  dirty = false;
}

function setDef(d, isCustom = custom, which = null) {
  def = d;
  custom = isCustom;
  def.objects = def.objects || [];
  buildSettings();
  showMap(which ?? (def.variants && def.variants.length ? 0 : -1));
}

// ------------------------------------------------------------------ the floor's maps

/** The map shown: a fixed map of the floor (a seed or hand-made), or the floor's own. */
function V() { return cur >= 0 && def.variants ? def.variants[cur] : null; }
/** What owns the map and objects being edited: a hand-made fixed map, else the floor. */
function H() { const v = V(); return v && v.map ? v : def; }
function storeGrid() { if (grid) H().map.grid = encodeGrid(); }

/** The floor as the server builds it with the shown map. */
function mergedDef() {
  storeGrid();
  const d = JSON.parse(JSON.stringify(def));
  delete d.variants;
  delete d.seed;
  const v = V();
  if (v && v.map) { d.map = v.map; d.objects = v.objects || []; d.landmarks = []; }
  else if (v) d.seed = v.seed;
  return d;
}

function showMap(i) {
  storeGrid();
  cur = i;
  selected = -1;
  const h = H();
  h.objects = h.objects || [];
  if (h.map.kind === "painted") decodeGrid();
  else grid = null;
  const v = V();
  $("badge").textContent = (v && !v.map ? "seed " + v.seed : h.map.kind === "painted" ? "hand-made" : "random " + h.map.kind) + (custom ? " · edited" : " · default");
  $("badge").className = "badge" + (custom ? " custom" : "");
  buildMaps();
  buildProps();
  syncRaw();
  updateTools();
  fitNext = true;
  refreshPreview();
}

function buildMaps() {
  const box = $("maps");
  box.innerHTML = "";
  const vs = def.variants || [];
  const generated = def.map.kind !== "painted";
  box.append(el("b", {}, "Maps: "));
  vs.forEach((v, i) => box.append(el("button", {class: "maptab" + (i === cur ? " on" : ""), title: v.map ? "hand-made map" : "seed " + v.seed,
    onclick: () => showMap(i)}, (i + 1) + (v.map ? " ✎" : ""))));
  if (generated)
    box.append(el("button", {class: "maptab" + (cur === -1 ? " on" : ""), title: "A new random map from the settings (what climbs get when the floor has no fixed maps)",
      onclick: () => showMap(-1)}, "Random"));
  box.append(el("span", {class: "sep"}));
  if (generated) {
    box.append(el("button", {title: "Replace the maps with 10 new seeds the server checked (boss and stairs reachable)", onclick: generateMaps}, "Generate 10"));
    box.append(el("button", {title: "Add one more checked seed", onclick: () => addSeeds(1)}, "+ Seed"));
  }
  if (cur >= 0 || !generated) box.append(el("button", {title: "Copy this map as a new one (to make a version of it)", onclick: duplicateMap}, "Duplicate"));
  if (cur >= 0) box.append(el("button", {title: "Take this map out of the floor", onclick: removeMap}, "Remove"));
  box.append(el("span", {class: "hint"}, vs.length
    ? ` Each climb picks one of these ${vs.length} maps.` + (generated ? " Seeds follow the settings on the left." : "")
    : " No fixed maps: every climb is a new random map."));
}

async function addSeeds(count, replace = false) {
  try {
    const seeds = await api("seeds", {method: "POST", body: JSON.stringify({n: floorN, def, count})});
    def.variants = replace ? [] : def.variants || [];
    for (const s of seeds) def.variants.push({seed: s});
    dirty = true;
    showMap(replace ? 0 : def.variants.length - 1);
    status(seeds.length + " checked map(s) added. Save to game to use them.");
  } catch (e) { status(e.message, true); }
}

async function generateMaps() {
  const hand = (def.variants || []).filter((v) => v.map).length;
  if (def.variants && def.variants.length && !(await uiConfirm("Replace the " + def.variants.length + " maps of this floor with 10 new seeds?" +
      (hand ? ` ${hand} hand-made map(s) will be lost.` : ""), {title: "New seeds", ok: "Replace them", danger: hand > 0}))) return;
  addSeeds(10, true);
}

function duplicateMap() {
  storeGrid();
  const v = V();
  const copy = v ? JSON.parse(JSON.stringify(v)) : {map: JSON.parse(JSON.stringify(def.map)), objects: JSON.parse(JSON.stringify(def.objects || []))};
  if (!def.variants || !def.variants.length) def.variants = v ? [] : [JSON.parse(JSON.stringify(copy))];
  def.variants.push(copy);
  if (def.variants.length > 20) { def.variants.pop(); return status("At most 20 maps per floor", true); }
  dirty = true;
  showMap(def.variants.length - 1);
}

async function removeMap() {
  if (cur < 0 || !(await uiConfirm("Remove map " + (cur + 1) + " from this floor?", {title: "Remove a map", ok: "Remove", danger: true}))) return;
  grid = null;
  def.variants.splice(cur, 1);
  if (!def.variants.length) delete def.variants;
  dirty = true;
  showMap(def.variants ? Math.min(cur, def.variants.length - 1) : -1);
}

let previewTimer = 0, previewRun = 0, fitNext = false;
function refreshPreview(delay = 0) {
  clearTimeout(previewTimer);
  previewTimer = setTimeout(async () => {
    const run = ++previewRun;
    try {
      const p = await api("preview", {method: "POST", body: JSON.stringify({n: floorN, def: mergedDef(), seed})});
      if (run !== previewRun) return;
      preview = p;
      if (!grid) rasterGround(p.grid, Math.round(p.w * p.ppm), Math.round(p.h * p.ppm), p.ppm);
      if (fitNext) { fitNext = false; fit(); }
      const box = $("problem");
      const mobs = p.mobs.length, chests = p.chests.length;
      if (p.problem) {
        box.className = "bad";
        box.textContent = "Problem: " + p.problem;
      } else {
        box.className = "ok";
        const v = V();
        box.textContent = `OK — ${mobs} monsters, ${chests} chests` + (v ? ` · map ${cur + 1} of ${def.variants.length}` + (v.map ? "" : ` (seed ${v.seed})`)
            : grid ? "" : ` · a random roll (seed ${seed})`) + " · monsters in random packs move around on every climb";
      }
    } catch (e) {
      if (run !== previewRun) return;
      preview = null;
      $("problem").className = "bad";
      $("problem").textContent = "Can't build it: " + e.message;
    }
    draw();
  }, delay);
}

// ------------------------------------------------------------------ the ground

function decodeGrid() {
  const map = H().map;
  ppm = map.ppm || 2;
  gw = Math.round(map.w * ppm);
  gh = Math.round(map.h * ppm);
  grid = new Uint8Array(gw * gh);
  const s = map.grid || "";
  let pos = 0;
  for (const m of s.matchAll(/([FGWT])(\d+)/g)) {
    const c = CODES.indexOf(m[1]), n = +m[2];
    grid.fill(c, pos, Math.min(pos + n, grid.length));
    pos += n;
  }
  makeGround();
}

function encodeGrid() {
  let out = "", run = 0, cur = grid[0];
  for (let i = 0; i <= grid.length; i++) {
    if (i < grid.length && grid[i] === cur) { run++; continue; }
    out += CODES[cur] + run;
    cur = grid[i];
    run = 1;
  }
  return out;
}

function rasterGround(rle, w, h, p) {
  ppm = p; gw = w; gh = h;
  const g = new Uint8Array(w * h);
  let pos = 0;
  for (const m of rle.matchAll(/([FGWT])(\d+)/g)) {
    g.fill(CODES.indexOf(m[1]), pos, Math.min(pos + +m[2], g.length));
    pos += +m[2];
  }
  makeGround(g);
}

function makeGround(g = grid) {
  ground = document.createElement("canvas");
  ground.width = gw;
  ground.height = gh;
  const gc = ground.getContext("2d");
  const img = gc.createImageData(gw, gh);
  const rgb = COLORS.map((c) => [1, 3, 5].map((i) => parseInt(c.substr(i, 2), 16)));
  for (let i = 0; i < g.length; i++) {
    const c = rgb[g[i]];
    img.data[i * 4] = c[0]; img.data[i * 4 + 1] = c[1]; img.data[i * 4 + 2] = c[2]; img.data[i * 4 + 3] = 255;
  }
  gc.putImageData(img, 0, 0);
}

function paint(mx, mz, code) {
  const r = +$("brush").value;
  const gc = ground.getContext("2d");
  gc.fillStyle = COLORS[code];
  const x0 = Math.max(2, Math.floor((mx - r) * ppm)), x1 = Math.min(gw - 3, Math.ceil((mx + r) * ppm));
  const y0 = Math.max(2, Math.floor((mz - r) * ppm)), y1 = Math.min(gh - 3, Math.ceil((mz + r) * ppm));
  for (let y = y0; y <= y1; y++)
    for (let x = x0; x <= x1; x++) {
      const dx = (x + 0.5) / ppm - mx, dz = (y + 0.5) / ppm - mz;
      if (dx * dx + dz * dz <= r * r) {
        grid[y * gw + x] = code;
        gc.fillRect(x, y, 1, 1);
      }
    }
  dirty = true;
}

// ------------------------------------------------------------------ drawing

function fit() {
  const w = grid ? H().map.w : preview ? preview.w : 60;
  const h = grid ? H().map.h : preview ? preview.h : 60;
  resize();
  view.s = Math.min(canvas.width / (w + 4), canvas.height / (h + 4));
  view.x = -(canvas.width / view.s - w) / 2;
  view.z = -(canvas.height / view.s - h) / 2;
  draw();
}

function resize() {
  const r = canvas.getBoundingClientRect();
  canvas.width = Math.max(100, r.width);
  canvas.height = Math.max(100, r.height);
}

const sx = (x) => (x - view.x) * view.s;
const sz = (z) => (z - view.z) * view.s;

function draw() {
  if (!def) return;
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.fillStyle = "#0b0a08";
  ctx.fillRect(0, 0, canvas.width, canvas.height);
  if (ground) {
    ctx.imageSmoothingEnabled = false;
    ctx.drawImage(ground, sx(0), sz(0), (gw / ppm) * view.s, (gh / ppm) * view.s);
  }
  // metre grid every 5 m
  ctx.strokeStyle = "rgba(255,255,255,0.05)";
  ctx.lineWidth = 1;
  const W = gw / ppm, H = gh / ppm;
  for (let x = 0; x <= W; x += 5) { ctx.beginPath(); ctx.moveTo(sx(x), sz(0)); ctx.lineTo(sx(x), sz(H)); ctx.stroke(); }
  for (let z = 0; z <= H; z += 5) { ctx.beginPath(); ctx.moveTo(sx(0), sz(z)); ctx.lineTo(sx(W), sz(z)); ctx.stroke(); }
  if (preview && $("showAreas").checked)
    for (const a of preview.areas) {
      ctx.strokeStyle = a[4] ? "rgba(120,200,255,0.5)" : "rgba(255,255,255,0.25)";
      ring(a[0], a[1], a[2]);
      label(String(a[3]), a[0], a[1], "rgba(255,255,255,0.5)");
    }
  if (preview && $("showMobs").checked) {
    for (const m of preview.mobs) {
      const big = m[4] === "boss" || m[4] === "elite";
      dot(m[1], m[2], big ? 0.9 : 0.4, mobColor(m[0]), big ? "#fff" : m[4] ? "#ffd35a" : null);
      if (big) label(m[0] + " " + m[3], m[1], m[2] - 1.4, "#fff");
    }
    for (const c of preview.chests) square(c[0], c[1], 0.5, "#d8a03a");
  }
  // generated floors: the objects the server placed (landmarks, the altar), not editable
  const objs = grid ? H().objects : preview ? preview.objects : [];
  objs.forEach((o, i) => drawObject(o, grid && i === selected));
  if (preview && !grid) {
    drawObject({t: "start", x: preview.arrival[0], z: preview.arrival[1]}, false);
    drawObject({t: "stairs", x: preview.stairs[0], z: preview.stairs[1]}, false);
  }
  if (cursor && grid && "FGWT".includes(tool)) {
    ctx.strokeStyle = "#fff";
    ring(cursor.x, cursor.z, +$("brush").value);
  }
}

function drawObject(o, sel) {
  const t = OBJECT_TYPES[o.t];
  if (!t) return;
  const x = o.x, z = o.z;
  if (o.t === "pack") {
    ctx.strokeStyle = t.color;
    ctx.setLineDash([4, 3]);
    ring(x, z, o.r || 2);
    ctx.setLineDash([]);
  }
  if (o.t === "text") {
    ctx.strokeStyle = "rgba(220,220,220,0.4)";
    ring(x, z, o.r || 4);
  }
  if (o.t === "light") {
    const g = ctx.createRadialGradient(sx(x), sz(z), 0, sx(x), sz(z), (o.range || 7) * view.s);
    const c = (o.color || [1, 0.7, 0.4]).map((v) => Math.round(v * 255));
    g.addColorStop(0, `rgba(${c[0]},${c[1]},${c[2]},0.35)`);
    g.addColorStop(1, `rgba(${c[0]},${c[1]},${c[2]},0)`);
    ctx.fillStyle = g;
    ctx.beginPath(); ctx.arc(sx(x), sz(z), (o.range || 7) * view.s, 0, 7); ctx.fill();
  }
  const r = o.t === "prop" ? 0.5 * (o.s || 1) + 0.3 : 0.6;
  if (o.t === "chest") square(x, z, 0.5, t.color, sel ? "#fff" : "#000");
  else dot(x, z, r, t.color, sel ? "#fff" : "#000");
  const name = o.t === "pack" ? `${o.n || 1}× ${o.mob}` : o.t === "prop" ? o.id : o.t === "altar" ? "altar " + (o.id || "?") :
      o.t === "text" ? "“" + (o.text || "").slice(0, 18) + "”" : o.t;
  label(name, x, z + r + 0.9, sel ? "#fff" : "rgba(255,255,255,0.75)");
}

function ring(x, z, r) { ctx.beginPath(); ctx.arc(sx(x), sz(z), r * view.s, 0, 7); ctx.stroke(); }
function dot(x, z, r, fill, stroke) {
  ctx.beginPath(); ctx.arc(sx(x), sz(z), Math.max(3, r * view.s), 0, 7);
  ctx.fillStyle = fill; ctx.fill();
  if (stroke) { ctx.strokeStyle = stroke; ctx.lineWidth = 1.5; ctx.stroke(); ctx.lineWidth = 1; }
}
function square(x, z, r, fill, stroke) {
  const s = Math.max(5, r * 2 * view.s);
  ctx.fillStyle = fill; ctx.fillRect(sx(x) - s / 2, sz(z) - s / 2, s, s);
  if (stroke) { ctx.strokeStyle = stroke; ctx.strokeRect(sx(x) - s / 2, sz(z) - s / 2, s, s); }
}
function label(text, x, z, color) {
  if (view.s < 4) return;
  ctx.font = "11px system-ui";
  ctx.textAlign = "center";
  ctx.fillStyle = "rgba(0,0,0,0.6)";
  ctx.fillText(text, sx(x) + 1, sz(z) + 1);
  ctx.fillStyle = color;
  ctx.fillText(text, sx(x), sz(z));
}

const MOB_COLORS = {};
function mobColor(id) {
  if (!MOB_COLORS[id]) {
    const i = meta.monsters.findIndex((m) => m.id === id);
    MOB_COLORS[id] = `hsl(${(i * 47) % 360} 75% 60%)`;
  }
  return MOB_COLORS[id];
}

// ------------------------------------------------------------------ mouse

let cursor = null, drag = null;

function toWorld(e) {
  const r = canvas.getBoundingClientRect();
  return {x: (e.clientX - r.left) / view.s + view.x, z: (e.clientY - r.top) / view.s + view.z};
}

function pick(p) {
  let best = -1, bestD = 1.2;
  H().objects.forEach((o, i) => {
    const d = Math.hypot(o.x - p.x, o.z - p.z);
    if (d < bestD) { bestD = d; best = i; }
  });
  return best;
}

canvas.addEventListener("contextmenu", (e) => e.preventDefault());
canvas.addEventListener("mousedown", (e) => {
  const p = toWorld(e);
  if (e.button === 2 || e.button === 1) { drag = {pan: true, cx: e.clientX, cy: e.clientY, vx: view.x, vz: view.z}; return; }
  if (!grid) return;
  if (tool === "select") {
    selected = pick(p);
    buildProps();
    if (selected >= 0) drag = {obj: selected, dx: H().objects[selected].x - p.x, dz: H().objects[selected].z - p.z};
    draw();
  } else if (tool === "place") {
    placeObject($("placeType").value, p);
  } else {
    drag = {paint: CODES.indexOf(tool)};
    paint(p.x, p.z, drag.paint);
    draw();
  }
});
window.addEventListener("mousemove", (e) => {
  if (!def) return;
  const p = toWorld(e);
  cursor = e.target === canvas ? p : null;
  if (drag && drag.pan) {
    view.x = drag.vx - (e.clientX - drag.cx) / view.s;
    view.z = drag.vz - (e.clientY - drag.cy) / view.s;
  } else if (drag && drag.obj !== undefined) {
    const o = H().objects[drag.obj];
    o.x = round2(clamp(p.x + drag.dx, 0, H().map.w));
    o.z = round2(clamp(p.z + drag.dz, 0, H().map.h));
    drag.moved = true;
    dirty = true;
  } else if (drag && drag.paint !== undefined) {
    paint(p.x, p.z, drag.paint);
  }
  draw();
});
window.addEventListener("mouseup", () => {
  if (drag && (drag.paint !== undefined || drag.moved)) {
    buildProps();
    syncRaw();
    refreshPreview(300);
  }
  drag = null;
});
canvas.addEventListener("wheel", (e) => {
  e.preventDefault();
  const p = toWorld(e);
  view.s = clamp(view.s * (e.deltaY < 0 ? 1.15 : 1 / 1.15), 1, 80);
  const r = canvas.getBoundingClientRect();
  view.x = p.x - (e.clientX - r.left) / view.s;
  view.z = p.z - (e.clientY - r.top) / view.s;
  draw();
}, {passive: false});
window.addEventListener("keydown", (e) => {
  if ($("tab-maps").hidden) return;  // (another studio tab is open)
  if ((e.key === "Delete" || e.key === "Backspace") && selected >= 0 && document.activeElement === document.body) deleteSelected();
});
window.addEventListener("resize", () => { resize(); draw(); });
window.addEventListener("beforeunload", (e) => { if (dirty) e.preventDefault(); });

function placeObject(type, p) {
  const t = OBJECT_TYPES[type];
  const o = {t: type, x: round2(p.x), z: round2(p.z)};
  if (type === "pack") Object.assign(o, {mob: firstPoolMob(), n: 3, r: 2});
  if (type === "prop") Object.assign(o, {id: "kapok", s: 1});
  if (type === "light") Object.assign(o, {color: [1, 0.7, 0.4], range: 7, energy: 1.3});
  if (type === "text") Object.assign(o, {text: "Something happened here...", r: 4});
  if (type === "altar") o.id = "";
  const h = H();
  if (t.unique) h.objects = h.objects.filter((x) => x.t !== type);
  h.objects.push(o);
  selected = h.objects.length - 1;
  dirty = true;
  setTool("select");
  buildProps();
  syncRaw();
  refreshPreview();
}

function firstPoolMob() {
  const pool = Object.keys((def.spawns && def.spawns.pool) || {});
  return pool[0] || "ant";
}

function deleteSelected() {
  if (selected < 0) return;
  H().objects.splice(selected, 1);
  selected = -1;
  dirty = true;
  buildProps();
  syncRaw();
  refreshPreview();
}

// ------------------------------------------------------------------ panels

function el(tag, attrs = {}, ...kids) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) {
    if (k.startsWith("on")) e.addEventListener(k.slice(2), v);
    else if (k === "checked" || k === "value") e[k] = v;
    else e.setAttribute(k, v);
  }
  for (const k of kids) e.append(k);
  return e;
}

function row(label, input, help) {
  const r = el("div", {class: "row"}, el("label", {title: help || ""}, label), input);
  return r;
}

function changed(rebuild = false) {
  dirty = true;
  syncRaw();
  if (rebuild) buildSettings();
  refreshPreview(400);
}

function numInput(get, set, min, max, step) {
  return el("input", {type: "number", min, max, step, value: get(), onchange: (e) => { set(+e.target.value); changed(); }});
}

function textInput(get, set, area = false) {
  return el(area ? "textarea" : "input", {type: "text", rows: 3, value: get() || "", onchange: (e) => { set(e.target.value); changed(); }});
}

function mobSelect(get, set, allowNone) {
  const s = el("select", {onchange: (e) => { set(e.target.value); changed(); }});
  if (allowNone) s.append(el("option", {value: ""}, "— none —"));
  for (const m of meta.monsters) s.append(el("option", {value: m.id}, `${m.name} (${m.id})`));
  s.value = get() || "";
  return s;
}

function toHex(c) { return "#" + c.slice(0, 3).map((v) => Math.round(clamp(v, 0, 1) * 255).toString(16).padStart(2, "0")).join(""); }
function fromHex(h) { return [1, 3, 5].map((i) => round2(parseInt(h.substr(i, 2), 16) / 255)); }

function buildSettings() {
  const box = $("settings");
  box.innerHTML = "";
  box.append(row("Name", textInput(() => def.name, (v) => def.name = v)));
  box.append(row("Intro text", textInput(() => def.intro, (v) => def.intro = v, true), "Shown when you arrive"));
  def.levels = def.levels || [1, 1];
  box.append(row("Levels", el("span", {}, numInput(() => def.levels[0], (v) => def.levels[0] = v, 1, 100, 1), " to ",
      numInput(() => def.levels[1], (v) => def.levels[1] = v, 1, 100, 1)), "Monster levels, from the start to the far end; loot level = the max"));

  const map = el("fieldset", {}, el("legend", {}, (def.map.kind === "painted" ? "Map: " : "Map generator: ") + def.map.kind));
  if (def.map.kind === "painted") {
    map.append(row("Size", el("span", {}, `${def.map.w} × ${def.map.h} m`)));
    map.append(el("p", {class: "hint"}, "Paint the ground with the brushes; place the start, stairs and boss."));
  } else {
    for (const [k, v] of Object.entries(def.map)) {
      if (k === "kind") continue;
      if (Array.isArray(v)) map.append(row(k, el("span", {}, numInput(() => def.map[k][0], (x) => def.map[k][0] = x, 0, 400, 0.1), " – ",
          numInput(() => def.map[k][1], (x) => def.map[k][1] = x, 0, 400, 0.1))));
      else if (typeof v === "number") map.append(row(k, numInput(() => def.map[k], (x) => def.map[k] = x, 0, 400, 0.01)));
    }
  }
  box.append(map);

  def.boss = def.boss || {type: "ant", level: 1};
  const b = el("fieldset", {}, el("legend", {}, "Guardian & elite"));
  b.append(row("Boss", mobSelect(() => def.boss.type, (v) => def.boss.type = v)));
  b.append(row("Boss level", numInput(() => def.boss.level, (v) => def.boss.level = v, 1, 100, 1)));
  b.append(row("Elite", mobSelect(() => def.elite && def.elite.type, (v) => { def.elite = v ? {type: v, level: (def.elite && def.elite.level) || def.levels[1] + 1} : undefined; }, true), "A second big monster in the middle of the floor"));
  if (def.elite) b.append(row("Elite level", numInput(() => def.elite.level, (v) => def.elite.level = v, 1, 100, 1)));
  b.append(row("Last floor", el("input", {type: "checkbox", checked: !!def.last, onchange: (e) => { def.last = e.target.checked; changed(true); }}),
      "Its boss wins the tower (no key; the stairs appear when he falls)"));
  if (def.last) {
    const s = el("div", {});
    for (const m of meta.monsters) {
      const on = (def.summons || []).includes(m.id);
      s.append(el("label", {style: "display:inline-block;margin-right:8px"}, el("input", {type: "checkbox", checked: on, onchange: (e) => {
        def.summons = (def.summons || []).filter((x) => x !== m.id);
        if (e.target.checked) def.summons.push(m.id);
        changed();
      }}), m.id));
    }
    b.append(row("He calls", s, "Animals the boss summons at 70% and 35% life"));
  }
  b.append(row("Altar", el("input", {type: "checkbox", checked: !!def.altar, onchange: (e) => { def.altar = e.target.checked; changed(); }}),
      "A random altar somewhere (or place one yourself)"));
  box.append(b);

  def.spawns = def.spawns || {count: 0, groups: [1, 1], pool: {}};
  const sp = el("fieldset", {}, el("legend", {}, "Random monsters"));
  sp.append(row("How many", numInput(() => def.spawns.count, (v) => def.spawns.count = v, 0, 400, 1), "In total, in packs all over the floor"));
  sp.append(row("Pack size", el("span", {}, numInput(() => def.spawns.groups[0], (v) => def.spawns.groups[0] = v, 1, 30, 1), " – ",
      numInput(() => def.spawns.groups[1], (v) => def.spawns.groups[1] = v, 1, 30, 1))));
  sp.append(el("div", {class: "hint"}, "Which (weight: higher = more often; 0 = never), and optionally its own levels (empty = the floor's):"));
  const ownLv = (id, i) => {
    const inp = el("input", {type: "number", min: 1, max: 100, step: 1, style: "width:54px", placeholder: "lv",
      value: def.spawns.levels && def.spawns.levels[id] ? def.spawns.levels[id][i] : ""});
    inp.oninput = () => {
      const lv = def.spawns.levels = def.spawns.levels || {};
      const v = inp.value === "" ? null : clamp(Math.round(+inp.value), 1, 100);
      if (v === null) { delete lv[id]; if (!Object.keys(lv).length) delete def.spawns.levels; changed(); return; }
      const cur = lv[id] || [...def.levels];
      cur[i] = v;
      if (i === 0 && cur[1] < v) cur[1] = v;
      lv[id] = cur;
      changed();
    };
    return inp;
  };
  for (const m of meta.monsters) {
    if (m.rank === "boss") continue;
    sp.append(row(m.id, el("span", {}, numInput(() => def.spawns.pool[m.id] || 0, (v) => { if (v > 0) def.spawns.pool[m.id] = v; else delete def.spawns.pool[m.id]; }, 0, 20, 1),
        " lv ", ownLv(m.id, 0), " – ", ownLv(m.id, 1)),
        m.name + (m.water ? " — lives in water" : "") + (m.flying ? " — flies" : "")));
  }
  box.append(sp);

  def.theme = def.theme || {};
  const th = el("fieldset", {}, el("legend", {}, "Look (theme)"));
  for (const [k, v] of Object.entries(def.theme)) {
    if (Array.isArray(v) && v.length >= 3) {
      const inputs = el("span", {}, el("input", {type: "color", value: toHex(v), onchange: (e) => { def.theme[k] = fromHex(e.target.value).concat(v.slice(3)); changed(); }}));
      if (v.length > 3) inputs.append(" ", numInput(() => def.theme[k][3], (x) => def.theme[k][3] = x, 0, 1, 0.05));
      th.append(row(k, inputs, v.length > 3 ? "colour and strength" : "colour"));
    } else if (typeof v === "number") {
      th.append(row(k, numInput(() => def.theme[k], (x) => def.theme[k] = x, 0, 2, 0.01)));
    } else if (typeof v === "boolean") {
      th.append(row(k, el("input", {type: "checkbox", checked: v, onchange: (e) => { def.theme[k] = e.target.checked; changed(); }})));
    } else if (k === "motes") {
      const s = el("select", {onchange: (e) => { def.theme[k] = e.target.value; changed(); }});
      for (const m of meta.motes) s.append(el("option", {value: m}, m));
      s.value = v;
      th.append(row(k, s, "Floating particles"));
    }
  }
  box.append(th);
}

function buildProps() {
  const box = $("props");
  box.innerHTML = "";
  if (!grid) {
    box.append(el("p", {class: "hint"}, "Seed maps are drawn by the generator. Use “Make hand-made” on this map to place things by hand."));
    return;
  }
  if (selected < 0 || !H().objects[selected]) {
    box.append(el("p", {class: "hint"}, "Click something on the map (Select tool)."));
    return;
  }
  const o = H().objects[selected];
  const t = OBJECT_TYPES[o.t];
  box.append(el("div", {style: "color:#e8b86a;margin-bottom:4px"}, t ? t.label : o.t));
  const upd = () => { dirty = true; syncRaw(); refreshPreview(400); draw(); };
  box.append(row("x, z (m)", el("span", {}, el("input", {type: "number", step: 0.1, value: o.x, onchange: (e) => { o.x = +e.target.value; upd(); }}),
      el("input", {type: "number", step: 0.1, value: o.z, onchange: (e) => { o.z = +e.target.value; upd(); }}))));
  for (const [k, kind] of Object.entries(t ? t.fields : {})) {
    let input;
    if (kind === "mob") {
      input = el("select", {onchange: (e) => { o[k] = e.target.value; upd(); }});
      for (const m of meta.monsters) if (m.rank !== "boss") input.append(el("option", {value: m.id}, m.name));
      input.value = o[k] || "";
    } else if (kind === "prop" || kind === "altar") {
      input = el("select", {onchange: (e) => { o[k] = e.target.value; upd(); }});
      if (kind === "altar") input.append(el("option", {value: ""}, "— random —"));
      for (const p of kind === "prop" ? meta.props : meta.altars) input.append(el("option", {value: p}, p));
      input.value = o[k] || "";
    } else if (kind === "bool") {
      input = el("input", {type: "checkbox", checked: !!o[k], onchange: (e) => { if (e.target.checked) o[k] = true; else delete o[k]; upd(); }});
    } else if (kind === "text") {
      input = el("textarea", {rows: 3, value: o[k] || "", onchange: (e) => { o[k] = e.target.value; upd(); }});
    } else if (kind === "color") {
      input = el("input", {type: "color", value: toHex(o[k] || [1, 0.7, 0.4]), onchange: (e) => { o[k] = fromHex(e.target.value); upd(); }});
    } else {
      input = el("input", {type: "number", min: kind[0], max: kind[1], step: kind[2], value: o[k] ?? "",
        placeholder: k === "lvl" ? "auto" : "", onchange: (e) => {
          if (e.target.value === "" || (k === "lvl" && +e.target.value === 0)) delete o[k]; else o[k] = +e.target.value;
          upd();
        }});
    }
    box.append(row(k, input, FIELD_HELP[k]));
  }
  box.append(el("button", {onclick: deleteSelected, style: "margin-top:8px"}, "Delete (Del)"));
}

function buildLegend() {
  const box = $("legend");
  box.innerHTML = "";
  for (const [k, t] of Object.entries(OBJECT_TYPES)) box.append(el("div", {}, el("i", {style: "background:" + t.color}), t.label));
  box.append(el("div", {class: "hint", style: "margin-top:6px"}, "Small dots = the monsters of this seed; white ring = boss / elite; gold ring = champion."));
}

function updateTools() {
  const painted = !!grid;
  $("paintTools").style.display = painted ? "" : "none";
  $("procNote").style.display = painted ? "none" : "";
  $("procNote").innerHTML = V()
    ? "Seed map: the same layout on every climb (it follows the settings on the left). <b>Make hand-made</b> to paint it or place things."
    : "Random roll: a new layout on every climb. <b>Make hand-made</b> to keep this one and paint it.";
  $("btnBake").disabled = painted;
  $("btnPreview").textContent = painted ? "Re-roll packs" : "New seed";
}

function setTool(t) {
  tool = t;
  document.querySelectorAll("button.tool").forEach((b) => b.classList.toggle("on", b.dataset.tool === t));
}

function syncRaw() {
  storeGrid();
  $("raw").value = JSON.stringify(def, null, 1);
}

// ------------------------------------------------------------------ buttons

$("floor").addEventListener("change", (e) => openFloor(+e.target.value).catch((err) => status(err.message, true)));
$("btnPreview").onclick = async () => {
  const v = V();
  if (v && !v.map) {   // a fixed seed: swap it for another checked one
    try {
      const s = await api("seeds", {method: "POST", body: JSON.stringify({n: floorN, def, count: 1})});
      v.seed = s[0];
      dirty = true;
      showMap(cur);
    } catch (e) { status(e.message, true); }
    return;
  }
  seed = 1 + Math.floor(Math.random() * 1e9);
  refreshPreview();
};
$("btnBake").onclick = async () => {
  const v = V();
  if (!(await uiConfirm((v ? "Turn map " + (cur + 1) : "Turn this random roll") + " into a hand-made map you can paint? Monsters in the random packs still vary.", {title: "Make it hand-made", ok: "Make hand-made"}))) return;
  try {
    const d = await api("bake", {method: "POST", body: JSON.stringify({n: floorN, def: mergedDef(), seed})});
    if (v) {
      def.variants[cur] = {map: d.map, objects: d.objects};
    } else {
      def.variants = def.variants || [];
      def.variants.push({map: d.map, objects: d.objects});
      cur = def.variants.length - 1;
    }
    dirty = true;
    showMap(cur);
    status("Hand-made now: paint it, then Save to game.");
  } catch (e) { status(e.message, true); }
};
$("btnNew").onclick = async () => {
  const size = await uiDialog({title: "New blank map", text: "An empty hand-made map: forest around an open clearing, with the start and the stairs placed. Size in metres.",
    ok: "Create", fields: [
      {id: "w", label: "Width (m)", type: "number", value: 48, min: 16, max: 200, required: true, check: (v) => v < 16 || v > 200 ? "16 to 200" : ""},
      {id: "h", label: "Height (m)", type: "number", value: 48, min: 16, max: 200, required: true, check: (v) => v < 16 || v > 200 ? "16 to 200" : ""}]});
  if (!size) return;
  const w = clamp(size.w, 16, 200), h = clamp(size.h, 16, 200);
  const p = 2, cols = w * p, rows = h * p;
  const g = new Uint8Array(cols * rows);           // forest, with an open clearing in the middle
  for (let y = 0; y < rows; y++) for (let x = 0; x < cols; x++)
    if (x > 8 && y > 8 && x < cols - 9 && y < rows - 9) g[y * cols + x] = 1;
  const blank = {map: {kind: "painted", w, h, ppm: p, grid: ""}, objects: [{t: "start", x: w / 2, z: h - 6}, {t: "stairs", x: w / 2, z: 6}]};
  if (!def.last) blank.objects.push({t: "boss", x: w / 2, z: 10});
  grid = g; gw = cols; gh = rows; ppm = p;
  blank.map.grid = encodeGrid();
  grid = null;
  def.variants = def.variants || [];
  if (V()) def.variants[cur] = blank;
  else { def.variants.push(blank); cur = def.variants.length - 1; }
  dirty = true;
  showMap(cur);
  status("New map: paint the forest and ground, place things, then Save to game.");
};
$("btnSave").onclick = async () => {
  try {
    storeGrid();
    const r = await api("floors/" + floorN, {method: "PUT", body: JSON.stringify(def)});
    dirty = false;
    custom = true;
    status(r.msg);
    await loadFloors(floorN);
    $("badge").textContent = $("badge").textContent.replace("default", "edited");
    $("badge").className = "badge custom";
  } catch (e) { status("Not saved: " + e.message, true); }
};
$("btnReset").onclick = async () => {
  if (!(await uiConfirm("Forget every edit of floor " + floorN + " and go back to the floor that ships with the game?", {title: "Reset floor " + floorN, ok: "Reset", danger: true}))) return;
  try {
    const r = await api("floors/" + floorN, {method: "DELETE"});
    fitNext = true;
    setDef(r.def, false);
    dirty = false;
    await loadFloors(floorN);
    status("Floor " + floorN + " is back to its default.");
  } catch (e) { status(e.message, true); }
};
$("btnExport").onclick = () => {
  syncRaw();
  const a = el("a", {href: URL.createObjectURL(new Blob([$("raw").value], {type: "application/json"})), download: `floor-${floorN}.json`});
  a.click();
};
$("fileImport").onchange = async (e) => {
  const f = e.target.files[0];
  if (!f) return;
  try { applyJson(await f.text()); status("Imported: check it, then Save to game."); } catch (err) { status(err.message, true); }
  e.target.value = "";
};
$("btnRaw").onclick = () => { try { applyJson($("raw").value); status("Applied."); } catch (e) { status(e.message, true); } };
function applyJson(text) {
  const d = JSON.parse(text);
  if (!d.map || !d.map.kind) throw new Error("no map in it");
  setDef(d);
  dirty = true;
  fit();
}
document.querySelectorAll("button.tool").forEach((b) => b.onclick = () => setTool(b.dataset.tool));
$("brush").oninput = (e) => { $("brushV").textContent = e.target.value + " m"; };
$("showMobs").onchange = draw;
$("showAreas").onchange = draw;

/** The Monsters tab may have added or renamed monsters: offer them here too (packs, pools, bosses). */
async function reloadMeta() {
  meta = await api("meta");
  if (def) { buildSettings(); buildProps(); }
  resize();
  draw();
}

function clamp(v, a, b) { return Math.max(a, Math.min(b, v)); }
function round2(v) { return Math.round(v * 100) / 100; }

(async () => {
  try {
    meta = await api("meta");
    for (const [k, t] of Object.entries(OBJECT_TYPES)) $("placeType").append(el("option", {value: k}, t.label));
    $("placeType").value = "pack";
    buildLegend();
    const first = clamp(parseInt(location.hash.slice(1)) || 1, 1, meta.floors);
    await loadFloors(first);
    await openFloor(first);
  } catch (e) { status(e.message, true); }
})();
