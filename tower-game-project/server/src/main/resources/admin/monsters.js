// Tower Studio, Monsters tab: create and tune monsters (data/monsters.json + the studio's edits in MySQL).
// Saving applies at once on the server (new spawns, the floors that use it). "Export for the build"
// writes data/monsters.json through the local helper (backoffice/start.cmd) for the next game build.
"use strict";

const HELPER = "http://127.0.0.1:8765";   // the local helper (Python backoffice): 3D models, writing data files

const BEHAVIOR_HELP = {
  melee: "Walks up and bites: a cone in front, after its melee wind-up.",
  pouncer: "Leaps at you from between the pounce distances, otherwise bites (armadeira, piranha).",
  scorpion: "Pinches up close and stings in a long line (sting effects); with Counter it stings back when hit (Tityus).",
  ambusher: "Lies hidden and strikes when you come near, then backs off (jararaca). Use with Camouflage.",
  eel: "Stays in the water and sends an electric shock around itself (poraquê). Use with Water.",
  constrictor: "Lunges up to 7 m in a line and grabs; squeezes in a wide cone up close (sucuri).",
  croc: "Turns slowly, lunges from the pounce distances (jacaré). Use a low Turn.",
  stalker: "Circles you and attacks from behind, enraged under half life (onça).",
  boss: "The Curupira's fight: fire, vines, summons. Only for the last floor's boss.",
};
const DEFAULTS = {name: "", rank: "normal", loot: "normal", behavior: "melee", hp_mult: 1, dmg_mult: 1, xp_mult: 1, speed: 3,
  attack_range: 1.2, attack_cooldown: 1.2, aggro_range: 9, size: 1, height: 2.1, "windup.melee": 0.5, "windup.pounce": 0.6,
  reveal: 4, leash: 0, turn: 0.25};
// which behaviours use a field (others show it dimmed)
const USES = {"windup.pounce": ["pouncer", "stalker", "croc"], pounce_range: ["pouncer", "croc"], sting_effects: ["scorpion"]};
const EFFECT_PARAMS = {
  poison: [["dps", "dmg/s", 0.01, 5, 0.01, "Damage per second, x the monster's hit damage"], ["time", "s", 0.1, 20, 0.1], ["stack", "stacks", "bool", "Each hit adds more (a swarm is deadly)"]],
  bleed: [["dps", "dmg/s", 0.01, 5, 0.01, "Damage per second, x the monster's hit damage"], ["time", "s", 0.1, 20, 0.1]],
  slow: [["mult", "speed x", 0.05, 0.95, 0.05, "The hero's speed is multiplied by this"], ["time", "s", 0.1, 20, 0.1]],
  stun: [["time", "s", 0.1, 5, 0.1]],
};

let mList = [];          // [{id, name, rank, behavior, builtIn, edited, usedBy}]
let mId = null;          // the monster shown
let mDef = null;         // its definition (being edited)
let mInfo = null;        // {builtIn, shipped, usedBy}
let mUnsaved = false;    // a new monster not in the database yet
let mDirty = false;
let mTimer = 0;
let helperUp = null;     // is the local helper running?

studioTabs.monsters = {show: (sub) => openMonsters(sub)};

async function openMonsters(sub) {
  try {
    meta = await api("meta");   // (the Items tab may have put new items in the game: named drops offer them)
    await loadMonsterList();
    const id = sub || mId || (mList[0] && mList[0].id);
    if (id && id !== mId) await selectMonster(id, true);
    else { buildMonsterList(); if (mDef) buildMonsterForm(); location.hash = "monsters/" + encodeURIComponent(mId || ""); }
    checkHelper();
  } catch (e) { status(e.message, true); }
}

async function loadMonsterList() {
  mList = await api("monsters");
  if (mUnsaved && mId && !mList.some((m) => m.id === mId))
    mList.push({id: mId, name: mDef.name, rank: mDef.rank || "normal", behavior: mDef.behavior, builtIn: false, edited: true, usedBy: [], unsaved: true});
  buildMonsterList();
}

function buildMonsterList() {
  const box = $("mList");
  box.innerHTML = "";
  box.append(el("h3", {}, `Monsters (${mList.length})`));
  for (const m of mList) {
    const tags = el("span", {});
    if (m.rank !== "normal") tags.append(el("span", {class: "tag"}, m.rank));
    if (m.unsaved) tags.append(el("span", {class: "tag new"}, "unsaved"));
    else if (!m.builtIn) tags.append(el("span", {class: "tag new"}, "new"));
    else if (m.edited) tags.append(el("span", {class: "tag edited"}, "edited"));
    const item = el("div", {class: "mitem" + (m.id === mId ? " on" : ""), title: m.usedBy && m.usedBy.length ? "On floor(s) " + m.usedBy.join(", ") : "On no floor yet",
      onclick: () => selectMonster(m.id)}, el("span", {}, m.name, " ", el("small", {}, m.id)), tags);
    box.append(item);
  }
  box.append(el("p", {class: "hint"}, "new = made in the studio (the game shows it at once on its model; Export bakes it into the next build). edited = a built-in monster changed here."));
}

async function selectMonster(id, force = false) {
  if (!force && id === mId) return;
  if (mDirty && !(await uiConfirm("You have changes to " + mId + " that aren't saved. Drop them?", {title: "Unsaved changes", ok: "Drop them", danger: true}))) return;
  if (mUnsaved && id !== mId) { mUnsaved = false; mList = mList.filter((m) => !m.unsaved); }
  const r = await api("monsters/" + encodeURIComponent(id));
  mId = id;
  mDef = r.def;
  mInfo = r;
  mDirty = false;
  location.hash = "monsters/" + encodeURIComponent(id);
  buildMonsterList();
  buildMonsterForm();
}

// ------------------------------------------------------------------ the form

function getPath(path) {
  const [a, b] = path.split(".");
  if (!b) return mDef[a];
  return mDef[a] ? mDef[a][b] : undefined;
}

function setPath(path, v) {
  const [a, b] = path.split(".");
  if (!b) { if (v === undefined) delete mDef[a]; else mDef[a] = v; return; }
  if (v === undefined) {
    if (mDef[a]) { delete mDef[a][b]; if (!Object.keys(mDef[a]).length) delete mDef[a]; }
  } else { mDef[a] = mDef[a] || {}; mDef[a][b] = v; }
}

function mChanged(rebuild = false) {
  mDirty = true;
  $("mBadge").textContent = "not saved";
  $("mBadge").className = "badge custom";
  if (rebuild) buildMonsterForm(); else { syncMonsterRaw(); updateDims(); }
  drawRange();
  clearTimeout(mTimer);
  mTimer = setTimeout(refreshNumbers, 250);
}

/** A number field; empty = the default (shown greyed). */
function mNum(path, lo, hi, step, help) {
  const i = el("input", {type: "number", min: lo, max: hi, step: step, placeholder: DEFAULTS[path] ?? "", title: help || ""});
  const v = getPath(path);
  if (v !== undefined) i.value = v;
  i.oninput = () => {
    if (i.value === "") setPath(path, undefined);
    else setPath(path, clamp(+i.value, lo, hi));
    mChanged();
  };
  return i;
}

function mSelect(path, options, labels) {
  const s = el("select", {});
  for (const o of options) s.append(el("option", {value: o}, labels ? labels(o) : (o === "" ? "— rolled —" : o)));
  s.value = getPath(path) ?? DEFAULTS[path] ?? options[0];
  s.onchange = () => { setPath(path, s.value); mChanged(path === "behavior"); };
  return s;
}

function mBool(path, label, help) {
  const c = el("input", {type: "checkbox", checked: !!getPath(path)});
  c.onchange = () => { setPath(path, c.checked ? true : undefined); mChanged(true); };
  return el("label", {title: help || ""}, c, " " + label);
}

function mText(path) {
  const i = el("input", {type: "text", value: getPath(path) ?? ""});
  i.oninput = () => { setPath(path, i.value); mChanged(); };
  return i;
}

function mColor(path) {
  const i = el("input", {type: "color", value: getPath(path) || "#808080"});
  i.oninput = () => { setPath(path, i.value); mChanged(); };
  const off = el("button", {title: "Use the default", onclick: () => { setPath(path, undefined); mChanged(true); }}, "×");
  return el("span", {}, i, getPath(path) ? off : el("span", {class: "hint"}, "default"));
}

function mRow(label, input, help, path) {
  const r = row(label, input, help);
  if (path) r.dataset.path = path;
  return r;
}

function buildMonsterForm() {
  const f = $("mForm");
  f.innerHTML = "";
  const st = meta.studio;
  $("mBadge").textContent = mUnsaved ? "new, not saved" : mInfo.builtIn ? (sameAsShipped() ? "as in the build" : "edited (differs from the build)") : "made in the studio";
  $("mBadge").className = "badge" + (mUnsaved || !sameAsShipped() ? " custom" : "");

  const id = el("fieldset", {}, el("legend", {}, "Who it is"));
  id.append(mRow("Id", el("span", {}, el("b", {}, mId), el("span", {class: "hint"}, mInfo.usedBy.length ? "  on floor(s) " + mInfo.usedBy.join(", ") : "  on no floor yet: place it in Maps")), "Fixed: floors refer to it by this"));
  id.append(mRow("Name", mText("name"), "Shown over its head"));
  id.append(mRow("Rank", mSelect("rank", st.ranks), "elite: a floor's guardian (6x XP); boss: 12x XP and a boss bar"));
  id.append(mRow("Loot table", mSelect("loot", st.loot), "swarm: comes in big groups, drops less; elite / boss: sure items and jewels"));
  id.append(mRow("Model", mSelect("model", st.models), "Its 3D model. A brand new model needs a new build (Blender, art/scripts/creatures.py)"));
  id.append(mRow("Size", mNum("size", 0.2, 5, 0.05, "Scale of the model and its body (1 = as modeled)"), "Scale of the model and its body"));
  id.append(mRow("Life bar at", mNum("height", 0.1, 5, 0.05), "Height of the life bar, x size"));
  id.append(mRow("Blood", mColor("blood"), "Color of the blood or hemolymph on hits (default dark red)"));
  id.append(mRow("Color", mColor("color"), "Placeholder shapes and some effects"));
  id.append(mRow("", mBool("insect", "insect (crunchy hits)")));
  f.append(id);

  const sts = el("fieldset", {}, el("legend", {}, "Strength"));
  sts.append(el("div", {class: "desc"}, "Multipliers of the level's numbers (BALANCE.md): a floor's level sets the base, these make it tougher or weaker."));
  sts.append(mRow("HP ×", mNum("hp_mult", 0.05, 50, 0.05), "x the level's HP"));
  sts.append(mRow("Damage ×", mNum("dmg_mult", 0, 20, 0.05), "x the level's hit damage"));
  sts.append(mRow("XP ×", mNum("xp_mult", 0, 20, 0.05), "x the level's XP (then x the rank)"));
  sts.append(mRow("Speed", mNum("speed", 0, 15, 0.1), "m/s (the hero runs about 5)"));
  sts.append(mRow("Notices you at", mNum("aggro_range", 1, 60, 0.5), "metres"));
  f.append(sts);

  const beh = getPath("behavior") || "melee";
  const at = el("fieldset", {}, el("legend", {}, "Attack"));
  at.append(mRow("Behaviour", mSelect("behavior", st.behaviors), "How it fights (an AI preset of the server)"));
  at.append(el("div", {class: "desc"}, BEHAVIOR_HELP[beh] || ""));
  at.append(mRow("Reach", mNum("attack_range", 0.3, 10, 0.1), "metres from its body"));
  at.append(mRow("Cooldown", mNum("attack_cooldown", 0.2, 10, 0.05), "seconds between attacks"));
  at.append(mRow("Wind-up (bite)", mNum("windup.melee", 0.1, 3, 0.05), "seconds of warning before a bite (the red telegraph): longer = easier to dodge"));
  at.append(mRow("Wind-up (pounce)", mNum("windup.pounce", 0.1, 3, 0.05), "seconds of warning before a leap", "windup.pounce"));
  const pr = mDef.pounce_range || [3, 7.5];
  const prIn = (k) => {
    const i = el("input", {type: "number", min: 0.5, max: 20, step: 0.1, value: mDef.pounce_range ? pr[k] : "", placeholder: [3, 7.5][k]});
    i.oninput = () => {
      const cur = mDef.pounce_range ? [...mDef.pounce_range] : [3, 7.5];
      if (i.value === "") { delete mDef.pounce_range; } else { cur[k] = +i.value; mDef.pounce_range = cur; }
      mChanged();
    };
    return i;
  };
  at.append(mRow("Pounces from", el("span", {}, prIn(0), " to ", prIn(1), " m"), "It leaps when you are between these distances", "pounce_range"));
  at.append(mRow("Turn", mNum("turn", 0.01, 1, 0.01), "How fast it turns (0.06 = a slow crocodile, 0.25 = normal)"));
  f.append(at);

  const tr = el("fieldset", {}, el("legend", {}, "Traits"));
  tr.append(mRow("", mBool("camouflage", "camouflage: hidden until you come close", "Hidden, shown when the hero is within Reveal")));
  if (mDef.camouflage) tr.append(mRow("Reveal at", mNum("reveal", 0, 20, 0.5), "metres"));
  tr.append(mRow("", mBool("counter", "counter: strikes back when hit", "A defensive bite or sting when the hero hits it")));
  tr.append(mRow("", mBool("alarm", "alarm: calls its group", "When it sees the hero, the ones around it come too (ants, bees)")));
  tr.append(mRow("", mBool("water", "water: lives in the water", "Spawns only on water and stays near it")));
  if (mDef.water) tr.append(mRow("Leash", mNum("leash", 0, 30, 0.1), "How far from the water it may go (m)"));
  tr.append(mRow("", mBool("flying", "flying", "Flies over low obstacles")));
  f.append(tr);

  f.append(effectsBox("on_hit", "Venom & effects of its hits", "What a hit leaves on the hero. Venom only where the real animal has it."));
  f.append(effectsBox("sting_effects", "Sting effects (scorpion)", "What the long sting leaves (scorpion behaviour)."));
  f.append(dropsBox());

  const raw = el("details", {class: "wide"}, el("summary", {}, "Raw JSON (everything, for advanced edits)"),
    el("textarea", {id: "mRaw", spellcheck: "false", style: "width:100%;height:220px;font:11px/1.3 monospace"}),
    el("button", {onclick: () => {
      try { mDef = JSON.parse($("mRaw").value); mChanged(true); status("Applied."); } catch (e) { status(e.message, true); }
    }}, "Apply JSON"));
  f.append(raw);
  syncMonsterRaw();
  updateDims();
  showModel();
  drawRange();
  refreshNumbers();
}

function sameAsShipped() {
  return mInfo.shipped && JSON.stringify(sortKeys(mInfo.shipped)) === JSON.stringify(sortKeys(mDef));
}

function sortKeys(o) {
  if (Array.isArray(o)) return o.map(sortKeys);
  if (o && typeof o === "object") return Object.fromEntries(Object.keys(o).sort().map((k) => [k, sortKeys(o[k])]));
  return o;
}

function syncMonsterRaw() {
  if ($("mRaw")) $("mRaw").value = JSON.stringify(mDef, null, 2);
}

/** Fields the chosen behaviour doesn't use are dimmed. */
function updateDims() {
  const beh = getPath("behavior") || "melee";
  document.querySelectorAll("#mForm [data-path]").forEach((r) => {
    const uses = USES[r.dataset.path];
    const off = uses && !uses.includes(beh);
    r.style.opacity = off ? 0.45 : 1;
    r.title = off ? "Not used by the " + beh + " behaviour" : "";
  });
}

function effectsBox(key, title, help) {
  const box = el("fieldset", {}, el("legend", {}, title));
  if (key === "sting_effects") box.dataset.path = "sting_effects";
  box.append(el("div", {class: "desc"}, help));
  const effs = mDef[key] || {};
  for (const [name, p] of Object.entries(effs)) {
    const line = el("div", {class: "list-row"}, el("b", {style: "width:52px"}, name));
    for (const [k, unit, lo, hi, step, tip] of EFFECT_PARAMS[name] || []) {
      if (lo === "bool") {
        const c = el("input", {type: "checkbox", checked: !!p[k]});
        c.onchange = () => { if (c.checked) p[k] = true; else delete p[k]; mChanged(); };
        line.append(el("label", {title: hi || ""}, c, " " + unit));
        continue;
      }
      const i = el("input", {type: "number", min: lo, max: hi, step: step, value: p[k] ?? "", title: tip || ""});
      i.oninput = () => { p[k] = clamp(+i.value, lo, hi); mChanged(); };
      line.append(i, el("span", {class: "hint"}, unit));
    }
    line.append(el("button", {title: "Remove", onclick: () => { delete effs[name]; if (!Object.keys(effs).length) delete mDef[key]; mChanged(true); }}, "×"));
    box.append(line);
  }
  const free = meta.studio.effects.filter((e) => !(e in effs));
  if (free.length) {
    const s = el("select", {}, ...free.map((e) => el("option", {value: e}, e)));
    box.append(el("div", {class: "list-row"}, s, el("button", {onclick: () => {
      const base = {poison: {dps: 0.25, time: 3}, bleed: {dps: 0.3, time: 4}, slow: {mult: 0.6, time: 2}, stun: {time: 0.6}}[s.value];
      mDef[key] = mDef[key] || {};
      mDef[key][s.value] = base;
      mChanged(true);
    }}, "+ Add effect")));
  }
  return box;
}

function dropsBox() {
  const box = el("fieldset", {class: "wide"}, el("legend", {}, "Named drops"));
  box.append(el("div", {class: "desc"}, "On top of its loot table: an item of this kind, with this chance per kill. "
    + "Rarity: rolled as usual (magic find counts), or always that rarity. The items in the game (Items tab: drafts can't drop)."));
  const drops = mDef.drops || [];
  const items = meta.studio.items;
  drops.forEach((d, idx) => {
    const s = el("select", {});
    for (const it of items) s.append(el("option", {value: it.id}, `${it.name} — ${it.slot}${it.min_level > 1 ? ", lvl " + it.min_level + "+" : ""}`));
    s.value = d.item;
    s.onchange = () => { d.item = s.value; mChanged(); };
    const c = el("input", {type: "number", min: 0.01, max: 100, step: 0.01, value: round2((d.chance || 0) * 100), title: "Chance per kill, in %"});
    c.oninput = () => { d.chance = clamp(+c.value, 0.01, 100) / 100; mChanged(); };
    const r = el("select", {});
    for (const o of meta.studio.rarities) r.append(el("option", {value: o}, o === "" ? "rarity rolled" : o));
    r.value = d.rarity || "";
    r.onchange = () => { if (r.value) d.rarity = r.value; else delete d.rarity; mChanged(); };
    box.append(el("div", {class: "list-row"}, s, c, el("span", {class: "hint"}, "%"), r,
      el("button", {title: "Remove", onclick: () => { drops.splice(idx, 1); if (!drops.length) delete mDef.drops; mChanged(true); }}, "×")));
  });
  box.append(el("button", {onclick: () => {
    mDef.drops = drops;
    drops.push({item: items[0].id, chance: 0.05});
    mChanged(true);
  }}, "+ Add a drop"));
  return box;
}

// ------------------------------------------------------------------ preview

async function checkHelper() {
  if (helperUp !== null) return helperUp;
  try {
    const r = await fetch(HELPER + "/api/meta", {mode: "cors"});
    helperUp = r.ok;
  } catch (e) { helperUp = false; }
  showModel();
  return helperUp;
}

function showModel() {
  const box = $("mModel");
  if (!mDef) return;   // (the Monsters tab wasn't opened yet)
  const model = getPath("model");
  if (!model) { box.innerHTML = '<p class="hint">No model: the game draws placeholder shapes.</p>'; return; }
  if (helperUp === false) {
    box.innerHTML = '<p class="hint">Start the local helper (<b>backoffice/start.cmd</b>) to see the 3D model here.</p>';
    return;
  }
  if (box.dataset.model === model && box.querySelector("model-viewer")) return;
  box.dataset.model = model;
  box.innerHTML = `<model-viewer src="${HELPER}/game/models/monsters/${encodeURIComponent(model)}.glb" camera-controls auto-rotate
    camera-orbit="35deg 60deg auto" exposure="1.1" shadow-intensity="0.7" environment-image="neutral" alt="${model}"></model-viewer>`;
}

/** Top view: its body, bite reach, pounce band, reveal and aggro rings, and a hero for scale. */
function drawRange() {
  const c = $("mRange");
  const g = c.getContext("2d");
  const W = c.width, H = c.height;
  g.clearRect(0, 0, W, H);
  const v = (p) => getPath(p) ?? DEFAULTS[p];
  const beh = v("behavior");
  const body = 0.5 * v("size");
  const reach = v("attack_range");
  const pr = mDef.pounce_range || [3, 7.5];
  const pounces = (USES.pounce_range || []).includes(beh);
  const aggro = v("aggro_range");
  const fit = Math.min(Math.max(aggro, pounces ? pr[1] : 0, reach + body + 1, 4), 16);
  const s = (W / 2 - 10) / fit;               // pixels per metre
  const cx = W / 2, cy = H / 2;
  // grid: 1 m (5 m stronger)
  for (let m = -Math.ceil(fit); m <= Math.ceil(fit); m++) {
    g.strokeStyle = m % 5 === 0 ? "#2a241c" : "#1a1612";
    g.beginPath(); g.moveTo(cx + m * s, 0); g.lineTo(cx + m * s, H); g.stroke();
    g.beginPath(); g.moveTo(0, cy + m * s); g.lineTo(W, cy + m * s); g.stroke();
  }
  const ring = (r, color, dash = []) => { g.setLineDash(dash); g.strokeStyle = color; g.beginPath(); g.arc(cx, cy, r * s, 0, Math.PI * 2); g.stroke(); g.setLineDash([]); };
  if (aggro <= fit) ring(aggro, "#8a6a3a", [6, 5]);
  if (mDef.camouflage) ring(v("reveal"), "#5fae5f", [2, 4]);
  if (pounces) {
    g.fillStyle = "rgba(255,170,60,0.13)";
    g.beginPath(); g.arc(cx, cy, pr[1] * s, 0, Math.PI * 2); g.arc(cx, cy, pr[0] * s, 0, Math.PI * 2, true); g.fill();
    ring(pr[0], "#c98a3a", [4, 3]); ring(pr[1], "#c98a3a", [4, 3]);
  }
  // the bite: a cone in front (it faces right)
  g.fillStyle = "rgba(230,60,40,0.35)";
  g.beginPath(); g.moveTo(cx, cy); g.arc(cx, cy, (body + reach) * s, -Math.PI / 3, Math.PI / 3); g.closePath(); g.fill();
  // its body
  g.fillStyle = getPath("color") || "#8a5a3a";
  g.strokeStyle = "#000";
  g.beginPath(); g.arc(cx, cy, Math.max(2, body * s), 0, Math.PI * 2); g.fill(); g.stroke();
  // a hero just out of reach
  const hx = cx + (body + reach + 0.45 + 0.3) * s;
  g.fillStyle = "#7fd0ff";
  g.beginPath(); g.arc(hx, cy, Math.max(2, 0.45 * s), 0, Math.PI * 2); g.fill();
  g.fillStyle = "#cfe8ff"; g.font = "11px system-ui"; g.fillText("hero", hx - 11, cy - 0.45 * s - 4);
  g.fillStyle = "#7b6d5c"; g.fillText(`1 square = 1 m`, 6, H - 6);
  const parts = [`<span style="color:#e6503c">■</span> bite ${reach} m`];
  if (pounces) parts.push(`<span style="color:#c98a3a">■</span> pounces ${pr[0]}–${pr[1]} m`);
  if (mDef.camouflage) parts.push(`<span style="color:#5fae5f">○</span> shows at ${v("reveal")} m`);
  parts.push(`<span style="color:#8a6a3a">○</span> notices you at ${aggro} m${aggro > fit ? " (off the picture)" : ""}`);
  $("mRangeLegend").innerHTML = parts.join(" · ");
}

async function refreshNumbers() {
  const box = $("mNumbers");
  const level = clamp(+$("mLevel").value || 10, 1, 100);
  try {
    const p = await api("monsters/preview", {method: "POST", body: JSON.stringify({def: mDef, level})});
    const rows = [
      ["Life", p.hp], ["Hit damage", p.damage], ["Damage / second", p.dps],
      ...(p.dotPerHit ? [["Venom per hit (over time)", p.dotPerHit]] : []),
      ["XP", p.xp],
      [`A level ${p.level} hero (${p.heroHp} life, ${p.heroSwing} per swing) kills it in`, p.swingsToKill + " swings"],
      ["It kills that hero (no armor) in", p.hitsToKillHero + " hits"],
    ];
    box.innerHTML = "";
    const t = el("table", {});
    for (const [k, v] of rows) t.append(el("tr", {}, el("td", {}, k), el("td", {}, String(v))));
    box.append(t);
    if (p.dropSample.length) {
      box.append(el("div", {class: "hint", style: "margin-top:6px"}, "Its named drops at this level look like:"));
      for (const it of p.dropSample) {
        const stat = it.damage ? `damage ${Math.round(it.damage)}` : it.armor ? `armor ${Math.round(it.armor)}` : "";
        box.append(el("div", {class: "rar-" + it.rarity}, `${it.name} (${it.rarity}) ${stat}`));
      }
    }
  } catch (e) {
    box.innerHTML = "";
    box.append(el("div", {style: "color:#ff8a70"}, "Can't be saved like this: " + e.message));
  }
}

$("mLevel").oninput = () => { clearTimeout(mTimer); mTimer = setTimeout(refreshNumbers, 200); };

// ------------------------------------------------------------------ actions

async function startNew(copyName) {
  if (!mDef) return;
  if (mDirty && !(await uiConfirm("You have changes to " + mId + " that aren't saved. Drop them?", {title: "Unsaved changes", ok: "Drop them", danger: true}))) return;
  const r = await uiDialog({title: copyName ? `Duplicate ${mDef.name}` : "New monster",
    text: copyName ? "A copy with its own id: tune it, then Save to game." : `It starts as a copy of ${mDef.name} (its model, attacks and stats): tune it, then Save to game.`,
    ok: copyName ? "Duplicate" : "Create", fields: [
      {id: "id", label: "Id", value: mId + "_2", required: true, hint: "Lowercase letters, digits, _ (maps and saves refer to it by this). E.g. ant_queen",
        pattern: /^[a-z][a-z0-9_]{1,31}$/, patternMsg: "2-32 lowercase letters, digits or _, starting with a letter.",
        check: (v) => mList.some((m) => m.id === v) ? "There is already a monster " + v + "." : ""},
      {id: "name", label: "Name", value: copyName ? mDef.name + " (copy)" : "", placeholder: "Shown over its head", required: true}]});
  if (!r) return;
  const id = r.id;
  const d = JSON.parse(JSON.stringify(mDef));
  d.name = r.name || id;
  mList = mList.filter((m) => !m.unsaved);
  mId = id;
  mDef = d;
  mInfo = {builtIn: false, usedBy: []};
  mUnsaved = true;
  mList.push({id, name: d.name, rank: d.rank || "normal", behavior: d.behavior, builtIn: false, edited: true, usedBy: [], unsaved: true});
  location.hash = "monsters/" + id;
  buildMonsterList();
  buildMonsterForm();
  mChanged();
  status("A new monster from a copy of the last one: pick its model and tune it, then Save to game.");
}

$("mNew").onclick = () => startNew(false);
$("mDup").onclick = () => startNew(true);

$("mSave").onclick = async () => {
  try {
    const r = await api("monsters/" + encodeURIComponent(mId), {method: "PUT", body: JSON.stringify(mDef)});
    mDef = r.def;
    mInfo = r;
    mDirty = false;
    mUnsaved = false;
    await loadMonsterList();
    buildMonsterForm();
    status(r.msg);
  } catch (e) { status(e.message, true); }
};

$("mReset").onclick = async () => {
  if (mUnsaved) {
    mUnsaved = false; mDirty = false;
    mList = mList.filter((m) => !m.unsaved);
    mId = null;
    return openMonsters();
  }
  const builtIn = mInfo.builtIn;
  if (!(await uiConfirm(builtIn ? `Put ${mDef.name} back as it is in the build (forget the studio's edits)?` : `Remove ${mDef.name} from the game?`,
    {title: builtIn ? "Reset " + mDef.name : "Remove " + mDef.name, ok: builtIn ? "Reset" : "Remove", danger: true}))) return;
  try {
    await api("monsters/" + encodeURIComponent(mId), {method: "DELETE"});
    mDirty = false;
    if (!builtIn) mId = null;
    await loadMonsterList();
    await selectMonster(mId || mList[0].id, true);
    status(builtIn ? "Back to the build's version." : "Removed.");
  } catch (e) { status(e.message, true); }
};

$("mDownload").onclick = async () => {
  try {
    const all = await api("monsters/export");
    const a = el("a", {href: URL.createObjectURL(new Blob([JSON.stringify(all, null, "\t") + "\n"], {type: "application/json"})), download: "monsters.json"});
    a.click();
  } catch (e) { status(e.message, true); }
};

$("mExport").onclick = async () => {
  if (mDirty) { status("Save to game first: Export writes what the server has.", true); return; }
  try {
    const all = await api("monsters/export");
    if (!(await checkHelper())) helperUp = null;
    const r = await fetch(HELPER + "/api/game-data/monsters", {method: "POST", body: JSON.stringify(all), headers: {"Content-Type": "text/plain"}});
    const body = await r.json();
    if (!r.ok) throw new Error(body.error || r.statusText);
    helperUp = true;
    status(`Written: ${body.written.join(", ")} (${body.count} monsters). Run the smoke test, commit, and make the build.`);
  } catch (e) {
    status("The local helper isn't running (backoffice/start.cmd): start it, or use Download JSON and put it in data/monsters.json. (" + e.message + ")", true);
  }
};

window.addEventListener("beforeunload", (e) => { if (mDirty) { e.preventDefault(); e.returnValue = ""; } });
