// Tower Studio, Items tab: the item workshop (data/items.json + the studio's edits in MySQL).
// An item starts as a DRAFT (only the studio sees it): write what it is, make its art with the local
// helper (AI concept, AI 3D model, previews on the hero), then PUT IT IN THE GAME: it drops, sells and can
// be a monster's named drop at once. A published item is never removed (players may hold one): RETIRE it.
// "Export for the build" writes data/items.json (and the catalog with the drafts) through the local helper.
"use strict";

const ITEM_STEPS = [["idea", "idea"], ["concept", "concept"], ["modeled", "3D model"], ["live", "in the game"]];
const SLOT_NAMES = {weapon: "Weapon", helmet: "Helmet", armor: "Armor", gloves: "Gloves", pants: "Pants", boots: "Boots", amulet: "Amulet", ring: "Ring"};
const SLOT_HIDES = {helmet: ["Hood"], armor: ["Sleeves"], gloves: ["Hands"], boots: ["Feet"]};  // game_data.gd SLOTS "hides"
const HIDE_HELP = {Hood: "the hood", Sleeves: "the shirt's sleeves", Hands: "the bare hands", Feet: "the bare feet"};

let iList = [];          // [{id, name, slot, model, min_level, builtIn, state, edited}]
let iId = null;          // the item shown
let iDef = null;         // its definition (being edited)
let iInfo = null;        // {builtIn, state, shipped, droppedBy, entry}
let iUnsaved = false;
let iDirty = false;
let iTimer = 0;
let iArt = null;         // {files, tools, jobs} from the local helper
let iJob = null;         // the job whose log is shown
let iPoll = 0;
let iFilter = {q: "", slot: ""};

studioTabs.items = {show: (sub) => openItems(sub)};

const im = () => meta.itemMeta;
const slotOf = (id) => im().slots.find((s) => s.id === id) || {};
const isArmorSlot = (s) => s !== "weapon" && !slotOf(s).jewelry;

async function openItems(sub) {
  try {
    if (!meta || !meta.itemMeta) meta = await api("meta");
    await loadItemList();
    const id = sub || iId || (iList[0] && iList[0].id);
    if (id && id !== iId) await selectItem(id, true);
    else { buildItemList(); location.hash = "items/" + encodeURIComponent(iId || ""); }
    await checkHelper();
    refreshArt();
  } catch (e) { status(e.message, true); }
}

async function loadItemList() {
  iList = await api("items");
  if (iUnsaved && iId && !iList.some((m) => m.id === iId))
    iList.push({id: iId, name: iDef.name, slot: iDef.slot, model: iDef.model, builtIn: false, state: "draft", unsaved: true});
  buildItemList();
}

function itemIcon(model, size = 28) {
  if (!helperUp || !model) return el("span", {class: "noicon", style: `width:${size}px;height:${size}px`});
  const img = el("img", {src: `${HELPER}/game/icons/items/${encodeURIComponent(model)}.png`, width: size, height: size, alt: ""});
  img.onerror = () => img.replaceWith(el("span", {class: "noicon", style: `width:${size}px;height:${size}px`}));
  return img;
}

function buildItemList() {
  const box = $("iList");
  box.innerHTML = "";
  const q = el("input", {type: "search", placeholder: "Search…", value: iFilter.q});
  q.oninput = () => { iFilter.q = q.value.toLowerCase(); fillItems(); };
  const s = el("select", {}, el("option", {value: ""}, "All slots"), ...im().slots.map((x) => el("option", {value: x.id}, SLOT_NAMES[x.id] || x.id)));
  s.value = iFilter.slot;
  s.onchange = () => { iFilter.slot = s.value; fillItems(); };
  box.append(el("h3", {}, `Items (${iList.length})`), el("div", {class: "filters"}, q, s), el("div", {id: "iRows"}));
  box.append(el("p", {class: "hint"}, "draft = only the studio sees it. new = made in the studio, in the game. edited = an item of the build changed here. retired = no longer drops (players keep theirs)."));
  fillItems();
}

function fillItems() {
  const box = $("iRows");
  box.innerHTML = "";
  for (const m of iList) {
    if (iFilter.slot && m.slot !== iFilter.slot) continue;
    if (iFilter.q && !(m.name.toLowerCase().includes(iFilter.q) || m.id.includes(iFilter.q))) continue;
    const tags = el("span", {});
    if (m.unsaved) tags.append(el("span", {class: "tag new"}, "unsaved"));
    else if (m.state === "draft") tags.append(el("span", {class: "tag draft"}, "draft"));
    else if (m.state === "retired") tags.append(el("span", {class: "tag"}, "retired"));
    else if (!m.builtIn) tags.append(el("span", {class: "tag new"}, "new"));
    if (m.edited) tags.append(el("span", {class: "tag edited"}, "edited"));
    box.append(el("div", {class: "mitem iitem" + (m.id === iId ? " on" : ""), onclick: () => selectItem(m.id)},
      itemIcon(m.model), el("span", {class: "grow"}, m.name, " ", el("small", {}, `${SLOT_NAMES[m.slot] || m.slot}${m.min_level > 1 ? " · lvl " + m.min_level : ""}`)), tags));
  }
}

async function selectItem(id, force = false) {
  if (!force && id === iId) return;
  if (iDirty && !confirm("Drop the changes you didn't save to " + iId + "?")) return;
  if (iUnsaved && id !== iId) { iUnsaved = false; iList = iList.filter((m) => !m.unsaved); }
  const r = await api("items/" + encodeURIComponent(id));
  iId = id;
  iDef = r.def;
  iInfo = r;
  iDirty = false;
  iJob = null;
  iArt = null;
  location.hash = "items/" + encodeURIComponent(id);
  buildItemList();
  buildItemForm();
  refreshArt();
}

// ------------------------------------------------------------------ the form

function iChanged(rebuild = false) {
  iDirty = true;
  $("iBadge").textContent = "not saved";
  $("iBadge").className = "badge custom";
  if (rebuild) buildItemForm(); else syncItemRaw();
  clearTimeout(iTimer);
  iTimer = setTimeout(refreshItemNumbers, 250);
}

function iSet(k, v) { if (v === undefined || v === "" || v === null) delete iDef[k]; else iDef[k] = v; }

function iNum(k, lo, hi, step, help, placeholder) {
  const i = el("input", {type: "number", min: lo, max: hi, step, title: help || "", placeholder: placeholder ?? ""});
  if (iDef[k] !== undefined) i.value = iDef[k];
  i.oninput = () => { iSet(k, i.value === "" ? undefined : clamp(+i.value, lo, hi)); iChanged(); };
  return i;
}

function iText(k, area = false, rows = 3, max = 0) {
  const i = el(area ? "textarea" : "input", {type: "text", rows, value: iDef[k] ?? ""});
  if (max) i.maxLength = max;
  i.oninput = () => { iSet(k, i.value); iChanged(); if (area && max) count.textContent = `${i.value.length}/${max}`; };
  const count = el("span", {class: "hint"}, max ? `${(iDef[k] || "").length}/${max}` : "");
  return max ? el("div", {class: "grow"}, i, count) : i;
}

function iState() { return iDef.draft ? "draft" : iDef.retired ? "retired" : "live"; }
function liveOnServer() { return !iUnsaved && iInfo.state !== "draft"; }

function buildItemForm() {
  const f = $("iForm");
  f.innerHTML = "";
  const state = iState();
  $("iBadge").textContent = iUnsaved ? "new, not saved" : {draft: "draft: only the studio sees it", live: iInfo.builtIn ? (sameItemAsShipped() ? "as in the build" : "edited (differs from the build)") : "made in the studio, in the game", retired: "retired"}[state];
  $("iBadge").className = "badge" + (iUnsaved || state !== "live" || !sameItemAsShipped() ? " custom" : "");

  // ---- the steps
  const steps = el("div", {class: "steps wide"});
  const at = itemStep();
  ITEM_STEPS.forEach(([k, label], i) => {
    if (i) steps.append(el("span", {class: "arrow"}, "→"));
    steps.append(el("span", {class: "pill" + (i < at ? " done" : i === at ? " now" : "")}, label));
  });
  if (state === "retired") steps.append(el("span", {class: "arrow"}, "→"), el("span", {class: "pill now"}, "retired"));
  const act = el("span", {class: "acts"});
  if (state === "draft") act.append(el("button", {class: "primary", title: "It drops, sells and can be a named drop at once", onclick: putInGame}, "Put in the game"));
  if (state === "live") act.append(el("button", {title: "It stops dropping and selling; the ones players hold stay", onclick: () => setRetired(true)}, "Retire"));
  if (state === "retired") act.append(el("button", {onclick: () => setRetired(false)}, "Bring back"));
  steps.append(act);
  f.append(steps);

  // ---- who it is
  const who = el("fieldset", {}, el("legend", {}, "What it is"));
  who.append(row("Id", el("span", {}, el("b", {}, iId), el("span", {class: "hint"}, iInfo.builtIn ? "  ships with the game" : "")), "Fixed: saves and drops refer to it by this"));
  who.append(row("Name", iText("name"), "Shown on the item and its card"));
  const slot = el("select", {}, ...im().slots.map((s) => el("option", {value: s.id}, SLOT_NAMES[s.id] || s.id)));
  slot.value = iDef.slot;
  slot.disabled = liveOnServer();
  slot.title = slot.disabled ? "It is in the game already: the slot is fixed (the ones players hold would break)" : "";
  slot.onchange = () => {
    iDef.slot = slot.value;
    if (slot.value === "weapon") { delete iDef.armor; iDef.damage = iDef.damage || 1; delete iDef.set; }
    else { delete iDef.damage; if (isArmorSlot(slot.value)) iDef.armor = iDef.armor ?? 3; else { delete iDef.armor; delete iDef.set; } }
    delete iDef.hides;
    iChanged(true);
  };
  who.append(row("Slot", slot, "Where it is worn"));
  const model = el("input", {type: "text", value: iDef.model || "", list: "iModels"});
  model.oninput = () => { iSet("model", model.value.trim()); iChanged(); showItemModel(); };
  const models = el("datalist", {id: "iModels"}, ...[...new Set(iList.map((m) => m.model))].map((m) => el("option", {value: m})));
  who.append(row("Model", el("div", {class: "grow"}, model, models), "Its 3D model: assets/models/items/<model>.glb (+ icon). The AI job below makes it; an existing one can be reused"));
  if (isArmorSlot(iDef.slot)) {
    const set = el("select", {}, el("option", {value: ""}, "— no set —"), ...im().sets.map((s) => el("option", {value: s}, s)));
    set.value = iDef.set || "";
    set.onchange = () => { iSet("set", set.value); iChanged(); };
    who.append(row("Set", set, "Five pieces of one set at +11 give an aura (a new set needs a build: game_data.gd SETS)"));
  }
  who.append(row("Min. level", iNum("min_level", 1, 100, 1, "Random drops only from monsters of this level up (named drops ignore it)", "1"), "Random drops only from monsters of this level up"));
  f.append(who);

  // ---- strength
  const st = el("fieldset", {}, el("legend", {}, "Strength"));
  if (iDef.slot === "weapon") {
    st.append(el("div", {class: "desc"}, "Damage = (5 + 1.6 × level + 0..2) × this × rarity. 1 = the machete (facão)."));
    st.append(row("Damage ×", iNum("damage", 0.1, 5, 0.05, "Damage multiplier"), "Damage multiplier"));
  } else if (isArmorSlot(iDef.slot)) {
    st.append(el("div", {class: "desc"}, `Armor = (this + 1.2 × level + 0..1.5 + rarity bonus) × ${slotOf(iDef.slot).armor} (the ${SLOT_NAMES[iDef.slot].toLowerCase()}'s share).`));
    st.append(row("Base armor", iNum("armor", 0, 500, 0.5, "Base armor"), "Base armor"));
  } else {
    st.append(el("div", {class: "desc"}, "Jewelry has no damage or armor: it is always magic or better, its power is in its affixes. It can't be upgraded."));
  }
  // hides
  const own = Array.isArray(iDef.hides);
  const slotDefault = SLOT_HIDES[iDef.slot] || [];
  const hides = el("div", {class: "checks"});
  const ownBox = el("input", {type: "checkbox", checked: own});
  ownBox.onchange = () => { if (ownBox.checked) iDef.hides = [...slotDefault]; else delete iDef.hides; iChanged(true); };
  hides.append(el("label", {title: "Unticked: the slot's default (" + (slotDefault.join(", ") || "nothing") + ")"}, ownBox, " its own list"));
  for (const h of im().hides) {
    const c = el("input", {type: "checkbox", checked: (own ? iDef.hides : slotDefault).includes(h), disabled: !own});
    c.onchange = () => { iDef.hides = im().hides.filter((x) => x === h ? c.checked : iDef.hides.includes(x)); iChanged(); };
    hides.append(el("label", {title: "Hides " + HIDE_HELP[h]}, c, " " + h));
  }
  st.append(row("Hides", hides, "Parts of the hero's body this item covers"));
  f.append(st);

  // ---- the card
  const card = el("fieldset", {class: "wide"}, el("legend", {}, "Item card"));
  card.append(el("div", {class: "desc"}, "Shown on the item card in the game. Needed before it goes into the game."));
  card.append(row("Description", iText("desc", true, 2, 400)));
  f.append(card);

  // ---- art
  f.append(artBox());
  fillJobs();
  showLog().catch(() => {});

  // ---- who drops it
  const dr = el("fieldset", {class: "wide"}, el("legend", {}, "Named drop of"));
  if (!iInfo.droppedBy || !iInfo.droppedBy.length) dr.append(el("div", {class: "desc"}, state === "draft" ? "Once it is in the game, monsters can drop it (Monsters tab → Named drops)." : "No monster names it; it drops as random loot. Add it to a monster in the Monsters tab → Named drops."));
  else for (const m of iInfo.droppedBy)
    dr.append(el("div", {}, el("a", {href: "#monsters/" + m.id, onclick: (e) => { e.preventDefault(); showTab("monsters", m.id); }}, m.name),
      ` — ${round2(m.chance * 100)}% per kill${m.rarity ? ", always " + m.rarity : ""}`));
  f.append(dr);

  const raw = el("details", {class: "wide"}, el("summary", {}, "Raw JSON (everything, for advanced edits)"),
    el("textarea", {id: "iRaw", spellcheck: "false", style: "width:100%;height:200px;font:11px/1.3 monospace"}),
    el("button", {onclick: () => {
      try { iDef = JSON.parse($("iRaw").value); iChanged(true); status("Applied."); } catch (e) { status(e.message, true); }
    }}, "Apply JSON"));
  f.append(raw);
  syncItemRaw();
  showItemModel();
  refreshItemNumbers();
}

function sameItemAsShipped() {
  if (!iInfo.shipped) return false;
  const strip = (d) => { const o = {...d}; delete o.art_brief; delete o.notes; return sortKeys(o); };
  return JSON.stringify(strip(iInfo.shipped)) === JSON.stringify(strip(iDef));
}

function syncItemRaw() { if ($("iRaw")) $("iRaw").value = JSON.stringify(iDef, null, 2); }

/** 0 idea, 1 concept, 2 modeled, 3 in the game. */
function itemStep() {
  if (iState() !== "draft") return 3;
  const f = iArt && iArt.files;
  if (f && f.glb && f.icon) return 2;
  if (f && f.concept) return 1;
  return 0;
}

// ------------------------------------------------------------------ art (through the local helper)

function artBox() {
  const box = el("fieldset", {class: "wide", id: "iArtBox"}, el("legend", {}, "Art (AI jobs on this PC)"));
  box.append(row("Art brief", iText("art_brief", true, 3), "What it looks like: shape, materials, colors, mood. The AI reads it with the name and description"));
  box.append(row("Notes", iText("notes", true, 2), "Your notes (only the studio sees them)"));
  if (!helperUp) {
    box.append(el("p", {class: "hint"}, "Start the local helper (", el("b", {}, "backoffice/start.cmd"), ") to make art: AI concept, AI 3D model, previews on the hero."));
    return box;
  }
  const tools = (iArt && iArt.tools) || {};
  const chips = el("span", {class: "chips"}, ...Object.entries(tools).map(([k, v]) => el("span", {class: "chip " + (v ? "on" : "off"), title: v ? "found" : "not found on this PC"}, k)));
  const fb = el("input", {type: "text", placeholder: "Feedback for the next job (e.g. blade longer, darker wood)"});
  const has = (iArt && iArt.files) || {};
  const job = (kind) => el("button", {onclick: () => startArtJob(kind, fb.value)}, {concept: "Generate concept (AI)", model: has.glb ? "Rebuild 3D model (AI)" : "Build 3D model (AI)", preview: "Re-render previews"}[kind]);
  const bConcept = job("concept"), bModel = job("model"), bPreview = job("preview");
  bConcept.disabled = !(tools.claude && tools.libresprite);
  bModel.disabled = !(tools.claude && tools.blender);
  bPreview.disabled = !(tools.blender && has.glb);
  bConcept.title = "Claude draws a 128 px pixel-art concept (LibreSprite) from the brief";
  bModel.title = "Claude builds the low-poly model in Blender (art/scripts), exports the .glb and the icon, then renders previews";
  bPreview.title = "The hero wearing it, from the game camera and the front (Blender, no AI)";
  const up = el("label", {class: "button", title: "Your own concept image (PNG)"}, "Upload concept", el("input", {type: "file", accept: "image/png", hidden: true, onchange: (e) => uploadConcept(e.target.files[0])}));
  box.append(el("div", {class: "list-row"}, fb));
  box.append(el("div", {class: "list-row"}, bConcept, up, bModel, bPreview, chips));
  box.append(el("div", {class: "hint"}, "The model job writes art/scripts and assets/models/items: review and commit them. Jobs run one at a time and show their cost."));
  const jobs = el("div", {id: "iJobs"});
  const log = el("pre", {id: "iLog", class: "log"});
  box.append(jobs, log);
  return box;
}

function itemForHelper() { return {...iDef}; }

async function helperCall(path, body, raw) {
  const opts = {method: body === undefined && raw === undefined ? "GET" : "POST"};
  if (raw !== undefined) opts.body = raw;                       // (no Content-Type: a simple CORS request)
  else if (body !== undefined) { opts.body = JSON.stringify(body); opts.headers = {"Content-Type": "text/plain"}; }
  const r = await fetch(HELPER + path, opts);
  const out = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(out.error || r.statusText);
  return out;
}

async function refreshArt() {
  clearTimeout(iPoll);
  if (!iId || !helperUp || !$("iArtBox")) { showItemModel(); return; }
  const id = iId;
  try {
    const a = await helperCall(`/api/art/${encodeURIComponent(id)}?model=${encodeURIComponent(iDef.model || id)}`);
    if (id !== iId) return;
    const before = JSON.stringify(iArt && iArt.files) + JSON.stringify(iArt && iArt.tools);
    const wasActive = iArt && iArt.jobs.some((j) => ["queued", "running"].includes(j.status));
    iArt = a;
    const active = a.jobs.some((j) => ["queued", "running"].includes(j.status));
    if (before !== JSON.stringify(a.files) + JSON.stringify(a.tools) || (wasActive && !active)) { buildItemForm(); fillItems(); }
    else fillJobs();
    await showLog();
    if (active) iPoll = setTimeout(refreshArt, 1500);
  } catch (e) {
    helperUp = false;
    buildItemForm();
  }
}

function fillJobs() {
  const box = $("iJobs");
  if (!box) return;
  box.innerHTML = "";
  const list = (iArt && iArt.jobs) || [];
  if (!list.length) { box.append(el("div", {class: "hint"}, "No jobs for this item yet.")); return; }
  if (iJob === null) iJob = list[0].id;
  for (const j of list) {
    const d = j.started ? Math.round(((j.ended || Date.now() / 1000) - j.started)) + " s" : "";
    const line = el("div", {class: "job" + (j.id === iJob ? " on" : ""), onclick: () => { iJob = j.id; fillJobs(); showLog(); }},
      el("span", {class: "st " + j.status}, j.status), el("b", {}, j.kind), el("span", {class: "grow sum"}, j.summary || j.notes || ""),
      el("small", {}, [d, j.cost ? "$" + j.cost.toFixed(2) : "", new Date(j.created * 1000).toLocaleString()].filter(Boolean).join(" · ")));
    if (["queued", "running"].includes(j.status))
      line.append(el("button", {onclick: async (e) => { e.stopPropagation(); await helperCall(`/api/jobs/${j.id}/cancel`, {}); refreshArt(); }}, "Cancel"));
    box.append(line);
  }
}

async function showLog() {
  const pre = $("iLog");
  if (!pre || iJob === null) return;
  const {log} = await helperCall(`/api/jobs/${iJob}/log`);
  const atEnd = pre.scrollTop + pre.clientHeight >= pre.scrollHeight - 20;
  pre.textContent = log || "(empty)";
  if (atEnd) pre.scrollTop = pre.scrollHeight;
}

async function startArtJob(kind, notes) {
  if (iUnsaved) { status("Save it first (as a draft).", true); return; }
  try {
    const r = await helperCall(`/api/items/${encodeURIComponent(iId)}/${kind}`, {item: itemForHelper(), notes});
    iJob = r.job;
    status(`${kind} job started: it runs on this PC (see its log below).`);
    refreshArt();
  } catch (e) { status(e.message, true); }
}

async function uploadConcept(file) {
  if (!file) return;
  if (iUnsaved) { status("Save it first (as a draft).", true); return; }
  try {
    await helperCall(`/api/items/${encodeURIComponent(iId)}/sync`, {item: itemForHelper()});
    await helperCall(`/api/items/${encodeURIComponent(iId)}/concept-upload`, undefined, await file.arrayBuffer());
    status("Concept saved.");
    refreshArt();
  } catch (e) { status(e.message, true); }
}

// ------------------------------------------------------------------ preview (right side)

function showItemModel() {
  const box = $("iModel");
  const shots = $("iShots");
  const model = iDef && iDef.model;
  shots.innerHTML = "";
  if (!helperUp) {
    box.innerHTML = '<p class="hint">Start the local helper (<b>backoffice/start.cmd</b>) to see its 3D model, icon and art here.</p>';
    box.dataset.model = "";
    return;
  }
  const f = (iArt && iArt.files) || {};
  const key = model + ":" + (f.glb || "");
  if (!f.glb) { box.innerHTML = `<p class="hint">No 3D model yet (assets/models/items/${model}.glb): build it with the AI job, or pick an existing model.</p>`; box.dataset.model = ""; }
  else if (box.dataset.model !== key || !box.querySelector("model-viewer")) {
    box.dataset.model = key;
    box.innerHTML = `<model-viewer src="${HELPER}/game/models/items/${encodeURIComponent(model)}.glb?v=${f.glb}" camera-controls auto-rotate
      camera-orbit="35deg 65deg auto" exposure="1.1" shadow-intensity="0.6" environment-image="neutral" alt="${model}"></model-viewer>`;
  }
  const shot = (url, label, cls = "") => shots.append(el("figure", {class: cls}, el("img", {src: url, alt: label}), el("figcaption", {}, label)));
  if (f.icon) shot(`${HELPER}/game/icons/items/${encodeURIComponent(model)}.png?v=${f.icon}`, "icon", "small");
  if (f.concept) shot(`${HELPER}/media/${encodeURIComponent(iId)}/concept.png?v=${f.concept}`, "concept");
  if (f.preview_game) shot(`${HELPER}/media/${encodeURIComponent(iId)}/preview_game.png?v=${f.preview_game}`, "on the hero (game camera)");
  if (f.preview_front) shot(`${HELPER}/media/${encodeURIComponent(iId)}/preview_front.png?v=${f.preview_front}`, "on the hero (front)");
}

async function refreshItemNumbers() {
  const box = $("iNumbers");
  const level = clamp(+$("iLevel").value || 10, 1, 100);
  try {
    const p = await api("items/preview", {method: "POST", body: JSON.stringify({def: {...iDef, id: iId}, level})});
    box.innerHTML = "";
    const t = el("table", {});
    const stat = p.stat;
    t.append(el("tr", {}, el("th", {}, "rarity"), el("th", {}, stat || "—"), el("th", {}, "dur."), el("th", {title: "What the trader pays / asks for it"}, "sell / buy")));
    for (const r of p.rarities) {
      if (!stat && r.rarity === "common") continue;   // jewelry is at least magic
      t.append(el("tr", {class: "rar-" + r.rarity}, el("td", {}, r.rarity), el("td", {}, stat ? `${r.min}–${r.max}` : ""),
        el("td", {}, String(r.durability)), el("td", {}, `${r.sell} / ${r.buy}`)));
    }
    box.append(t);
    const pct = (v) => (v * 100 < 1 ? round2(v * 100) : Math.round(v * 1000) / 10) + "%";
    const lines = [];
    if (iState() === "draft") lines.push("A draft: it doesn't drop yet.");
    else if (iState() === "retired") lines.push("Retired: it doesn't drop or sell.");
    else if (!p.canDrop) lines.push(`Too low a level: random drops from level ${iDef.min_level || 1}.`);
    else lines.push(`Of the random items at this level, ${pct(p.randomShare)} are this one.`);
    const fl = p.floors.filter((x) => x.drops).map((x) => `${x.n}`);
    if (iState() !== "draft") lines.push(fl.length ? `Floors where it can drop: ${fl.join(", ")}.` : "No floor's monsters reach its level yet.");
    for (const l of lines) box.append(el("div", {class: "hint"}, l));
    // compare with the others of its slot
    if (p.others.length && stat) {
      const cmp = el("div", {class: "compare"}, el("div", {class: "hint"}, `Other ${SLOT_NAMES[iDef.slot].toLowerCase()}s (${stat === "damage" ? "damage ×" : "base armor"}):`));
      const mine = stat === "damage" ? iDef.damage : iDef.armor;
      const all = [...p.others.map((o) => ({...o, me: false})), {name: iDef.name || iId, value: mine, min_level: iDef.min_level || 1, me: true}].sort((a, b) => a.value - b.value);
      const top = Math.max(...all.map((o) => o.value), 0.01);
      for (const o of all)
        cmp.append(el("div", {class: "bar-row" + (o.me ? " me" : "") + (o.retired ? " off" : "")}, el("span", {class: "bn"}, o.name),
          el("span", {class: "bb"}, el("i", {style: `width:${Math.round(100 * o.value / top)}%`})), el("span", {class: "bv"}, `${o.value}${o.min_level > 1 ? " ·" + o.min_level : ""}`)));
      box.append(cmp);
    }
    const s = p.rarities[p.rarities.length - 1].sample;
    if (s.affixes && s.affixes.length) box.append(el("div", {class: "hint", style: "margin-top:6px"}, "A unique one could roll: " + s.affixes.map((a) => `${a.id} ${a.value}`).join(", ")));
  } catch (e) {
    box.innerHTML = "";
    box.append(el("div", {style: "color:#ff8a70"}, "Can't be saved like this: " + e.message));
  }
}

$("iLevel").oninput = () => { clearTimeout(iTimer); iTimer = setTimeout(refreshItemNumbers, 200); };

// ------------------------------------------------------------------ actions

async function saveItem(msg) {
  const r = await api("items/" + encodeURIComponent(iId), {method: "PUT", body: JSON.stringify(iDef)});
  iDef = r.def;
  iInfo = r;
  iDirty = false;
  iUnsaved = false;
  meta = await api("meta");          // the Monsters tab's named drops offer the items in the game
  await loadItemList();
  buildItemForm();
  status(msg || r.msg);
  if (helperUp) helperCall(`/api/items/${encodeURIComponent(iId)}/sync`, {item: itemForHelper()}).catch(() => {});
}

function askItemId(base) {
  const id = prompt("Id of the new item (lowercase letters, digits, _), e.g. arco_curto:", base ? base + "_2" : "");
  if (!id) return null;
  if (!/^[a-z][a-z0-9_]{1,40}$/.test(id)) { status("The id must be 2-41 lowercase letters, digits or _, starting with a letter.", true); return null; }
  if (iList.some((m) => m.id === id)) { status("There is already an item " + id + ".", true); return null; }
  return id;
}

function startNewItem(copy) {
  if (iDirty && !confirm("Drop the changes you didn't save to " + iId + "?")) return;
  const id = askItemId(copy ? iId : "");
  if (!id) return;
  let d;
  if (copy) {
    d = JSON.parse(JSON.stringify(iDef));
    d.name = d.name + " (copy)";
    delete d.retired;
  } else {
    const slot = (prompt("Slot: " + im().slots.map((s) => s.id).join(", "), "weapon") || "").trim();
    if (!slotOf(slot).id) { status("Unknown slot.", true); return; }
    d = {slot, name: prompt("Its name (shown in the game):", "") || id, model: id};
    if (slot === "weapon") d.damage = 1;
    else if (isArmorSlot(slot)) d.armor = 3;
  }
  d.draft = true;
  iList = iList.filter((m) => !m.unsaved);
  iId = id;
  iDef = d;
  iInfo = {builtIn: false, state: "draft", droppedBy: []};
  iUnsaved = true;
  iArt = null;
  iJob = null;
  iList.push({id, name: d.name, slot: d.slot, model: d.model, builtIn: false, state: "draft", unsaved: true});
  location.hash = "items/" + id;
  buildItemList();
  buildItemForm();
  iChanged();
  status(copy ? "A copy, as a draft (it reuses the model: give it its own and build it, or keep it). Save to game to keep it."
    : "A new draft: write its art brief and description, Save, then make its art.");
}

async function putInGame() {
  if (iDirty || iUnsaved) { status("Save it first.", true); return; }
  if (!(iDef.desc || "").trim()) { status("Write its description (the item card) first.", true); return; }
  const f = iArt && iArt.files;
  const known = iList.some((m) => m.builtIn && m.model === iDef.model);
  let warn = "";
  if (!helperUp) warn = "The local helper is off: its 3D model and icon can't be checked.";
  else if (!(f && f.glb && f.icon)) warn = `It has no ${f && f.glb ? "icon" : "3D model"} yet: players would see it without one.`;
  const later = known ? "" : "\n\nIts model is new: players get it with the next build (Export for the build, commit, build). Until then their game shows the item without a model.";
  if (!confirm(`Put ${iDef.name} in the game? It drops and sells at once, and monsters can name it as a drop. It can't be removed afterwards (only retired).${warn ? "\n\n" + warn : ""}${later}`)) return;
  const was = {...iDef};
  delete iDef.draft;
  try { await saveItem(`${iDef.name} is in the game: it drops and sells from now on.`); }
  catch (e) { iDef = was; status(e.message, true); }
}

async function setRetired(on) {
  if (iDirty) { status("Save it first.", true); return; }
  if (on && !confirm(`Retire ${iDef.name}? It stops dropping and selling. The ones players hold stay (and keep working).`)) return;
  const was = {...iDef};
  if (on) iDef.retired = true; else delete iDef.retired;
  try { await saveItem(); } catch (e) { iDef = was; status(e.message, true); }
}

$("iNew").onclick = () => startNewItem(false);
$("iDup").onclick = () => startNewItem(true);
$("iSave").onclick = async () => { try { await saveItem(); } catch (e) { status(e.message, true); } };

$("iReset").onclick = async () => {
  if (iUnsaved) {
    iUnsaved = false; iDirty = false;
    iList = iList.filter((m) => !m.unsaved);
    iId = null;
    return openItems();
  }
  if (!iInfo.builtIn && iInfo.state !== "draft") { status("It has been in the game (players may hold one): it can't be removed. Retire it instead.", true); return; }
  const builtIn = iInfo.builtIn;
  if (!confirm(builtIn ? `Put ${iDef.name} back as it is in the build (forget the studio's edits)?` : `Delete the draft ${iDef.name}? Its art files stay on disk.`)) return;
  try {
    await api("items/" + encodeURIComponent(iId), {method: "DELETE"});
    iDirty = false;
    if (!builtIn) iId = null;
    meta = await api("meta");
    await loadItemList();
    await selectItem(iId || iList[0].id, true);
    status(builtIn ? "Back to the build's version." : "Draft deleted.");
  } catch (e) { status(e.message, true); }
};

$("iDownload").onclick = async () => {
  try {
    const all = await api("items/export");
    const a = el("a", {href: URL.createObjectURL(new Blob([JSON.stringify({version: 1, items: all.items}, null, 1) + "\n"], {type: "application/json"})), download: "items.json"});
    a.click();
  } catch (e) { status(e.message, true); }
};

$("iExport").onclick = async () => {
  if (iDirty) { status("Save to game first: Export writes what the server has.", true); return; }
  try {
    const all = await api("items/export");
    const r = await helperCall("/api/game-data/items", all);
    helperUp = true;
    status(`Written: ${r.written.join(", ")} (${r.count} items in the game). Run the smoke test, commit, and make the build.`);
  } catch (e) {
    status("The local helper isn't running (backoffice/start.cmd): start it, or use Download JSON and put it in data/items.json and server/src/main/resources/items.json. (" + e.message + ")", true);
  }
};

/** Drafts made in the old workshop (backoffice/data/catalog.json) that this database doesn't have yet. */
$("iImport").onclick = async () => {
  try {
    const old = await helperCall("/api/items");
    const missing = old.filter((o) => !iList.some((m) => m.id === o.id));
    if (!missing.length) { status("Nothing to import: the studio has every item of the workshop."); return; }
    if (!confirm(`Import ${missing.length} item(s) from the workshop as drafts: ${missing.map((o) => o.name).join(", ")}?`)) return;
    const bad = [];
    for (const o of missing) {
      const d = {slot: o.slot, name: o.name, model: o.model, draft: true};
      for (const k of ["damage", "armor", "min_level", "hides", "desc", "art_brief", "notes"]) if (o[k] !== null && o[k] !== undefined && o[k] !== "") d[k] = o[k];
      if (o.set_id) d.set = o.set_id;
      if (d.min_level !== undefined && d.min_level <= 1) delete d.min_level;
      try { await api("items/" + encodeURIComponent(o.id), {method: "PUT", body: JSON.stringify(d)}); }
      catch (e) { bad.push(`${o.id}: ${e.message}`); }
    }
    await loadItemList();
    status(bad.length ? "Some failed: " + bad.join("; ") : `Imported ${missing.length} draft(s).`, bad.length > 0);
  } catch (e) { status("Needs the local helper (backoffice/start.cmd): " + e.message, true); }
};

$("iSmoke").onclick = async () => {
  try {
    const {job} = await helperCall("/api/jobs/smoke", {});
    const dlg = el("dialog", {class: "smoke"}, el("h3", {}, "Smoke test (the game's headless checks)"), el("pre", {class: "log"}),
      el("div", {}, el("button", {onclick: () => { dlg.close(); dlg.remove(); }}, "Close")));
    document.body.append(dlg);
    dlg.showModal();
    const tick = async () => {
      if (!dlg.open) return;
      const {job: j, log} = await helperCall(`/api/jobs/${job}/log`);
      const pre = dlg.querySelector("pre");
      pre.textContent = `[${j.status}] ${j.summary || ""}\n\n` + log;
      pre.scrollTop = pre.scrollHeight;
      if (["queued", "running"].includes(j.status)) setTimeout(tick, 1500);
    };
    tick();
  } catch (e) { status("Needs the local helper (backoffice/start.cmd): " + e.message, true); }
};

window.addEventListener("beforeunload", (e) => { if (iDirty) { e.preventDefault(); e.returnValue = ""; } });

routeFromHash();
