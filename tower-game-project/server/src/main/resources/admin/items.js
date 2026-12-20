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
let iJob = null;         // the job whose log is open in the forge
let iStage = null;       // the version shown on the stage (null = the model in use)
let iPrompt = "";        // what is being typed in the forge (kept across redraws)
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
  if (iDirty && !(await uiConfirm("You have changes to " + iId + " that aren't saved. Drop them?", {title: "Unsaved changes", ok: "Drop them", danger: true}))) return;
  if (iUnsaved && id !== iId) { iUnsaved = false; iList = iList.filter((m) => !m.unsaved); }
  const r = await api("items/" + encodeURIComponent(id));
  iId = id;
  iDef = r.def;
  iInfo = r;
  iDirty = false;
  iJob = null;
  iArt = null;
  iStage = null;
  iPrompt = "";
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
  f.append(el("div", {id: "iForgeSlot", class: "wide"}));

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

  // ---- how it looks + the AI forge
  f.append(lookBox());
  $("iForgeSlot").replaceWith(forgeBox());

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

// ------------------------------------------------------------------ the AI forge (through the local helper)
// Talk to Claude Code (with the Blender MCP, on this PC): the first message builds the model from the brief,
// every next one changes it in the same Claude session ("blade longer, darker wood"). Each result is a
// version with its renders: look at it in 3D, go back to an older one, and put the item in the game.

const FORGE_KINDS = ["model", "refine"];
const QUICK = ["Make it bigger", "Make it smaller", "More worn and battered", "More detail, same style", "Darker colors",
  "Fix clipping through the body", "More Amazonian: bone, feathers, fiber"];

function lookBox() {
  const box = el("fieldset", {class: "wide"}, el("legend", {}, "How it looks"));
  box.append(row("Art brief", iText("art_brief", true, 3), "What it looks like: shape, materials, colors, mood. The AI reads it with the name and description"));
  box.append(row("Notes", iText("notes", true, 2), "Your notes (only the studio sees them)"));
  return box;
}

function forgeJobs() { return ((iArt && iArt.jobs) || []).filter((j) => FORGE_KINDS.includes(j.kind)).slice().reverse(); }
function forgeBusy() { return ((iArt && iArt.jobs) || []).some((j) => ["queued", "running"].includes(j.status) && FORGE_KINDS.includes(j.kind)); }
function verUrl(n, file) { return `${HELPER}/versions/${encodeURIComponent(iId)}/${n}/${file}`; }

function forgeBox() {
  const box = el("section", {class: "forge wide", id: "iForge"});
  const tools = (iArt && iArt.tools) || {};
  box.append(el("div", {class: "forge-head"},
    el("div", {}, el("h2", {}, "✦ AI Forge"), el("div", {class: "hint"}, "Claude Code builds it in Blender on this PC. Describe a change, look at the result, repeat. Every result is kept as a version.")),
    el("span", {class: "chips"}, ...Object.entries(tools).filter(([k]) => k !== "libresprite" && k !== "godot")
      .map(([k, v]) => el("span", {class: "chip " + (v ? "on" : "off"), title: v ? "found on this PC" : "not found on this PC"}, k)))));
  if (!helperUp) {
    box.append(el("div", {class: "forge-empty"}, el("b", {}, "The local helper is off."),
      " Start ", el("code", {}, "backoffice/start.cmd"), " on this PC to forge items with Claude Code + Blender."));
    return box;
  }
  if (iUnsaved) {
    box.append(el("div", {class: "forge-empty"}, "Save the draft first, then forge it."));
    return box;
  }
  box.append(el("div", {class: "thread", id: "iThread"}));
  box.append(composer());
  setTimeout(fillThread, 0);
  return box;
}

function composer() {
  const tools = (iArt && iArt.tools) || {};
  const can = tools.claude && tools.blender;
  const first = !((iArt && iArt.files && iArt.files.glb) || forgeJobs().some((j) => j.status === "done"));
  const ta = el("textarea", {id: "iAsk", rows: 2, placeholder: first
    ? "Anything to add to the brief? (optional) e.g. a short curved blade, jaguar-tooth inlay"
    : "Describe a change… e.g. make the blade longer and curved, darker wood, add a leather wrap"});
  ta.value = iPrompt;
  ta.oninput = () => { iPrompt = ta.value; };
  ta.onkeydown = (e) => { if (e.key === "Enter" && (e.ctrlKey || e.metaKey)) { e.preventDefault(); send.click(); } };
  const busy = forgeBusy();
  const send = el("button", {class: "primary send", disabled: !can || busy ? "" : null,
    title: !can ? "Needs Claude Code and Blender on this PC" : busy ? "The AI is working on it" : "Ctrl+Enter"},
    first ? "✦ Forge it" : "Send");
  send.onclick = () => forgeSend(first ? "model" : "refine", ta.value.trim());
  const quick = el("div", {class: "quick"}, ...(first ? [] : QUICK.map((q) => el("button", {class: "ghost chipbtn", onclick: () => {
    ta.value = (ta.value ? ta.value.replace(/[.\s]*$/, ". ") : "") + q;
    iPrompt = ta.value;
    ta.focus();
  }}, q))));
  const more = el("div", {class: "forge-more"},
    el("button", {class: "ghost", disabled: !(tools.claude && tools.libresprite) ? "" : null, title: "Claude draws a 128 px pixel-art concept (LibreSprite) from the brief; the model job follows it",
      onclick: () => startArtJob("concept", ta.value.trim())}, "Concept art (AI)"),
    el("label", {class: "button ghost", title: "Your own concept image (PNG): the AI follows it"}, "Upload concept",
      el("input", {type: "file", accept: "image/png", hidden: true, onchange: (e) => uploadConcept(e.target.files[0])})),
    el("button", {class: "ghost", disabled: !(iArt && iArt.files && iArt.files.glb) ? "" : null, title: "Render the hero wearing it again (Blender, no AI)",
      onclick: () => startArtJob("preview", "")}, "Re-render previews"),
    first ? "" : el("button", {class: "ghost", title: "Build it again from the brief in a NEW Claude session (it forgets the conversation)",
      onclick: async () => {
        if (await uiConfirm("Build it again from the brief, in a new Claude session? The versions you have stay.", {title: "Start over", ok: "Start over"}))
          forgeSend("model", ta.value.trim());
      }}, "Start over"));
  for (const b of [...more.querySelectorAll("button"), send]) if (b.getAttribute("disabled") === "null") b.removeAttribute("disabled");
  return el("div", {class: "composer"}, quick, el("div", {class: "ask"}, ta, send), more);
}

function fmtDur(s) { return s < 60 ? Math.round(s) + " s" : Math.floor(s / 60) + " min " + Math.round(s % 60) + " s"; }

function fillThread() {
  const box = $("iThread");
  if (!box) return;
  const atEnd = box.scrollTop + box.clientHeight >= box.scrollHeight - 30;
  box.innerHTML = "";
  const jobs = forgeJobs();
  if (!jobs.length) {
    const had = iArt && iArt.files && iArt.files.glb;
    box.append(el("div", {class: "forge-empty"}, ...(had
      ? [el("b", {}, "Made before the forge."), " Describe a change below: Claude edits its builder in Blender, checks it on the hero and exports it again. Every result becomes a version you can go back to."]
      : [el("b", {}, "Nothing forged yet."), " Write the art brief (How it looks, below), then ✦ Forge it: Claude reads the game's art conventions, writes the item's builder, builds it in Blender, checks it on the hero and exports the model and its icon. It takes a few minutes and shows its cost."])));
  }
  const vers = (iArt && iArt.versions) || [];
  const current = iArt && iArt.current;
  for (const j of jobs) {
    box.append(el("div", {class: "msg me"}, el("div", {class: "bubble"},
      j.notes || (j.kind === "model" ? "Build it from the brief." : "(no words)")),
      el("small", {}, new Date(j.created * 1000).toLocaleString() + (j.kind === "model" && jobs.indexOf(j) > 0 ? " · new session" : ""))));
    const ai = el("div", {class: "bubble"});
    const meta = [];
    if (j.started) meta.push(fmtDur((j.ended || Date.now() / 1000) - j.started));
    if (j.cost) meta.push("$" + j.cost.toFixed(2));
    if (j.status === "queued") {
      ai.append(el("div", {class: "working"}, el("span", {class: "spin"}), "Waiting for its turn (jobs run one at a time)…"));
    } else if (j.status === "running") {
      ai.append(el("div", {class: "working"}, el("span", {class: "spin"}), el("b", {}, j.step || "Starting"), j.tools ? el("small", {}, ` · ${j.tools} steps`) : ""));
      if (j.said) ai.append(el("div", {class: "said"}, j.said));
    } else if (j.status === "done") {
      ai.append(el("div", {class: "sum"}, j.summary || "Done."));
      const v = j.version && vers.find((x) => x.n === j.version);
      if (v) {
        const shots = el("div", {class: "vshots"});
        for (const [file, label] of [["preview_game.png", "game camera"], ["preview_front.png", "front"], ["icon.png", "icon"]])
          if (v.files.includes(file)) shots.append(el("img", {src: verUrl(v.n, file), alt: label, title: label + " (click to enlarge)", class: file === "icon.png" ? "icon" : "",
            onclick: () => lightbox(verUrl(v.n, file), `${iDef.name}, version ${v.n}: ${label}`)}));
        ai.append(shots);
        const acts = el("div", {class: "vacts"},
          el("span", {class: "vtag" + (v.n === current ? " cur" : "")}, `v${v.n}` + (v.n === current ? " · in use" : "")),
          el("button", {class: "ghost", onclick: () => { iStage = v.n === current ? null : v.n; showItemModel(); }}, "View in 3D"));
        if (v.n !== current) acts.append(el("button", {class: "ghost", onclick: () => restoreVersion(v.n)}, `Go back to v${v.n}`));
        ai.append(acts);
      }
      if (j.suggest) {
        const same = (iDef.desc || "") === j.suggest;
        ai.append(el("div", {class: "suggest"}, el("span", {}, "Item card: ", el("i", {}, "“" + j.suggest + "”")),
          same ? el("small", {}, " ✓ in use") : el("button", {class: "ghost", onclick: () => { iDef.desc = j.suggest; iChanged(true); status("Card text set: Save to keep it."); }}, "Use it")));
      }
    } else {
      ai.append(el("div", {class: "sum"}, (j.status === "cancelled" ? "Cancelled. " : "It failed: ") + (j.summary || "")));
    }
    const foot = el("small", {}, meta.join(" · "), " ");
    if (["queued", "running"].includes(j.status)) foot.append(el("a", {href: "#", onclick: async (e) => { e.preventDefault(); await helperCall(`/api/jobs/${j.id}/cancel`, {}); refreshArt(); }}, "Cancel"), " · ");
    foot.append(el("a", {href: "#", onclick: (e) => { e.preventDefault(); iJob = iJob === j.id ? null : j.id; fillThread(); }}, iJob === j.id ? "Hide the log" : "Show the log"));
    const msg = el("div", {class: "msg ai " + j.status}, el("div", {class: "who"}, "Claude"), ai, foot);
    if (iJob === j.id) msg.append(el("pre", {class: "log", id: "iLog"}, "…"));
    box.append(msg);
  }
  const others = ((iArt && iArt.jobs) || []).filter((j) => !FORGE_KINDS.includes(j.kind) && ["queued", "running"].includes(j.status));
  for (const j of others) box.append(el("div", {class: "msg sys"}, el("span", {class: "spin"}), ` ${j.kind === "concept" ? "Drawing the concept" : j.kind === "preview" ? "Rendering previews" : j.kind}…`));
  if (atEnd || forgeBusy()) box.scrollTop = box.scrollHeight;
  if (iJob !== null) showLog().catch(() => {});
}

function lightbox(src, caption) {
  uiDialog({title: caption, node: el("img", {src, class: "lightbox"}), ok: "Close", cancel: false, wide: true});
}

async function forgeSend(kind, words) {
  if (iDirty) {
    try { await saveItem("Saved (the AI reads the item as it is now)."); } catch (e) { status(e.message, true); return; }
  }
  if (kind === "refine" && !words) { status("Write what to change.", true); $("iAsk") && $("iAsk").focus(); return; }
  if (kind === "model" && !(iDef.art_brief || "").trim() && !words) {
    status("Write the art brief (How it looks) or a few words: what should Claude build?", true);
    return;
  }
  try {
    const r = await helperCall(`/api/items/${encodeURIComponent(iId)}/${kind}`, {item: itemForHelper(), notes: words});
    iPrompt = "";
    iJob = null;
    iStage = null;
    status(kind === "model" ? "Claude is forging it: watch it here (a few minutes)." : "Sent: Claude is changing it.");
    await refreshArt(true);
  } catch (e) { status(e.message, true); }
}

async function restoreVersion(n) {
  if (!(await uiConfirm(`Go back to version ${n}? Its model, icon, renders and builder script come back (the newer versions stay in the list). The next change you ask for continues from it.`,
    {title: `Back to v${n}`, ok: `Use v${n}`}))) return;
  try {
    await helperCall(`/api/items/${encodeURIComponent(iId)}/restore`, {version: n});
    iStage = null;
    status(`Version ${n} is in use again.`);
    await refreshArt(true);
  } catch (e) { status(e.message, true); }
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

async function refreshArt(force = false) {
  clearTimeout(iPoll);
  if (!iId || !helperUp) { showItemModel(); return; }
  const id = iId;
  try {
    const a = await helperCall(`/api/art/${encodeURIComponent(id)}?model=${encodeURIComponent(iDef.model || id)}`);
    if (id !== iId) return;
    const before = JSON.stringify(iArt && iArt.files) + JSON.stringify(iArt && iArt.tools) + JSON.stringify(iArt && iArt.current);
    const wasActive = iArt && iArt.jobs.some((j) => ["queued", "running"].includes(j.status));
    iArt = a;
    const active = a.jobs.some((j) => ["queued", "running"].includes(j.status));
    if (force || !$("iThread") || before !== JSON.stringify(a.files) + JSON.stringify(a.tools) + JSON.stringify(a.current) || (wasActive && !active)) {
      const keep = $("iForm").scrollTop;
      buildItemForm();
      $("iForm").scrollTop = keep;
      fillItems();
    } else {
      fillThread();
    }
    if (active) iPoll = setTimeout(refreshArt, 1500);
  } catch (e) {
    helperUp = false;
    buildItemForm();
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
    await helperCall(`/api/items/${encodeURIComponent(iId)}/${kind}`, {item: itemForHelper(), notes});
    status(kind === "concept" ? "Claude is drawing a concept." : "Rendering the previews.");
    refreshArt(true);
  } catch (e) { status(e.message, true); }
}

async function uploadConcept(file) {
  if (!file) return;
  if (iUnsaved) { status("Save it first (as a draft).", true); return; }
  try {
    await helperCall(`/api/items/${encodeURIComponent(iId)}/sync`, {item: itemForHelper()});
    await helperCall(`/api/items/${encodeURIComponent(iId)}/concept-upload`, undefined, await file.arrayBuffer());
    status("Concept saved: the AI follows it.");
    refreshArt(true);
  } catch (e) { status(e.message, true); }
}

// ------------------------------------------------------------------ preview (right side)

function showItemModel() {
  const box = $("iModel");
  const shots = $("iShots");
  const model = iDef && iDef.model;
  shots.innerHTML = "";
  if (!helperUp) {
    box.innerHTML = '<div class="stage-empty">Start the local helper (<b>backoffice/start.cmd</b>) to see its 3D model, icon and art here.</div>';
    box.dataset.model = "";
    return;
  }
  const f = (iArt && iArt.files) || {};
  const vers = (iArt && iArt.versions) || [];
  const v = iStage !== null ? vers.find((x) => x.n === iStage) : null;
  if (iStage !== null && !v) iStage = null;
  const src = v ? verUrl(v.n, "model.glb") : f.glb ? `${HELPER}/game/models/items/${encodeURIComponent(model)}.glb?v=${f.glb}` : "";
  if (!src) {
    box.innerHTML = `<div class="stage-empty">No 3D model yet.<br><small>✦ Forge it with the AI, or point "Model" at an existing one.</small></div>`;
    box.dataset.model = "";
  } else if (box.dataset.model !== src || !box.querySelector("model-viewer")) {
    box.dataset.model = src;
    box.innerHTML = "";
    const mv = document.createElement("model-viewer");
    for (const [k, val] of Object.entries({src, "camera-controls": "", "auto-rotate": "", "camera-orbit": "35deg 65deg auto", exposure: "1.1",
      "shadow-intensity": "0.6", "environment-image": "neutral", alt: model})) mv.setAttribute(k, val);
    box.append(mv);
  }
  const label = el("div", {class: "stage-label"}, v ? `Version ${v.n}` + (v.n === (iArt && iArt.current) ? " (in use)" : " (not in use)") : f.glb ? "The model in use" : "");
  if (v) label.append(" ", el("button", {class: "ghost", onclick: () => { iStage = null; showItemModel(); }}, "Back to the one in use"));
  box.append(label);
  if (vers.length > 1 || (vers.length && iStage !== null)) {
    const strip = el("div", {class: "vstrip"});
    for (const x of vers) {
      const file = x.files.includes("icon.png") ? "icon.png" : x.files.includes("preview_game.png") ? "preview_game.png" : null;
      strip.append(el("button", {class: "vthumb" + (x.n === (iStage ?? iArt.current) ? " on" : ""), title: `Version ${x.n}: ${x.prompt || "from the brief"}`,
        onclick: () => { iStage = x.n === iArt.current ? null : x.n; showItemModel(); }},
        file ? el("img", {src: verUrl(x.n, file), alt: ""}) : "", el("span", {}, "v" + x.n + (x.n === iArt.current ? "•" : ""))));
    }
    box.append(strip);
  }
  const shot = (url, labelText, cls = "") => shots.append(el("figure", {class: cls, onclick: () => lightbox(url, labelText)}, el("img", {src: url, alt: labelText}), el("figcaption", {}, labelText)));
  if (v) {
    if (v.files.includes("icon.png")) shot(verUrl(v.n, "icon.png"), "icon", "small");
    if (v.files.includes("preview_game.png")) shot(verUrl(v.n, "preview_game.png"), "on the hero (game camera)");
    if (v.files.includes("preview_front.png")) shot(verUrl(v.n, "preview_front.png"), "on the hero (front)");
    return;
  }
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

const SLOT_ICONS = {weapon: "⚔", helmet: "⛑", armor: "🛡", gloves: "🧤", pants: "👖", boots: "🥾", amulet: "📿", ring: "💍"};
const slugify = (t) => t.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[^a-z0-9]+/g, "_").replace(/^_+|_+$/g, "").replace(/^(\d)/, "i_$1").slice(0, 40);
const idField = (value) => ({id: "id", label: "Id", value, required: true, hint: "Saves and drops refer to it by this; it can't change later",
  pattern: /^[a-z][a-z0-9_]{1,40}$/, patternMsg: "2-41 lowercase letters, digits or _, starting with a letter.",
  check: (v) => iList.some((m) => m.id === v) ? "There is already an item " + v + "." : ""});

async function startNewItem(copy) {
  if (iDirty && !(await uiConfirm("You have changes to " + iId + " that aren't saved. Drop them?", {title: "Unsaved changes", ok: "Drop them", danger: true}))) return;
  let d, forge = false;
  if (copy) {
    const r = await uiDialog({title: `Duplicate ${iDef.name}`, text: "A copy with its own id, as a draft. It reuses the model: give it its own and forge it, or keep it.",
      ok: "Duplicate", fields: [{id: "name", label: "Name", value: iDef.name + " (copy)", required: true}, idField(iId + "_2")],
      onOpen: (inp) => wireId(inp)});
    if (!r) return;
    d = JSON.parse(JSON.stringify(iDef));
    d.name = r.name;
    delete d.retired;
    d.id = r.id;
  } else {
    const r = await uiDialog({title: "New item", wide: true, ok: "Create",
      text: "It starts as a draft: only the studio sees it until you put it in the game.",
      fields: [
        {id: "slot", label: "What is it?", type: "cards", value: "weapon",
          options: im().slots.map((x) => ({value: x.id, label: SLOT_NAMES[x.id] || x.id, icon: SLOT_ICONS[x.id] || "◆"}))},
        {id: "name", label: "Name", placeholder: "e.g. Presa de Onça", required: true, hint: "Shown in the game"},
        idField(""),
        {id: "look", label: "How does it look?", type: "textarea", rows: 3, placeholder: "e.g. a short machete with a curved, notched blade, jaguar-tooth inlay on a dark wood handle wrapped in fiber",
          hint: "The art brief: Claude reads it to build the model"},
        ...(helperUp ? [{id: "forge", label: "✦ Forge it with AI right away (Claude Code + Blender on this PC)", type: "checkbox", value: true}] : [])],
      validate: (v) => v.forge && !v.look ? "Describe how it looks, so the AI knows what to build (or untick Forge)." : "",
      onOpen: (inp) => wireId(inp)});
    if (!r) return;
    d = {slot: r.slot, name: r.name, model: r.id, id: r.id};
    if (r.look) d.art_brief = r.look;
    if (r.slot === "weapon") d.damage = 1;
    else if (isArmorSlot(r.slot)) d.armor = 3;
    forge = !!r.forge;
  }
  const id = d.id;
  delete d.id;
  d.draft = true;
  iList = iList.filter((m) => !m.unsaved);
  iId = id;
  iDef = d;
  iInfo = {builtIn: false, state: "draft", droppedBy: []};
  iUnsaved = true;
  iArt = null;
  iJob = null;
  iStage = null;
  iPrompt = "";
  iList.push({id, name: d.name, slot: d.slot, model: d.model, builtIn: false, state: "draft", unsaved: true});
  location.hash = "items/" + id;
  try {
    await saveItem(copy ? "Copied, as a draft." : "Created, as a draft.");
  } catch (e) {
    buildItemList();
    buildItemForm();
    iChanged();
    status("Not saved yet: " + e.message, true);
    return;
  }
  await refreshArt(true);
  if (forge) forgeSend("model", "");
}

/** The id follows the name until it is typed by hand. */
function wireId(inp) {
  let auto = !inp.id.value || inp.id.value.endsWith("_2");
  inp.id.addEventListener("input", () => { auto = false; });
  inp.name.addEventListener("input", () => {
    if (!auto) return;
    let id = slugify(inp.name.value);
    if (id.length < 2) id = "";
    let k = 2, base = id;
    while (id && iList.some((m) => m.id === id)) id = base + "_" + k++;
    inp.id.value = id;
  });
}

async function putInGame() {
  if (iDirty || iUnsaved) {
    try { await saveItem("Saved."); } catch (e) { status(e.message, true); return; }
  }
  const f = iArt && iArt.files;
  const known = iList.some((m) => m.builtIn && m.model === iDef.model);
  const node = el("div", {class: "checklist"});
  const line = (ok, text, warn = false) => node.append(el("div", {class: ok ? "ok" : warn ? "warn" : "bad"}, el("span", {}, ok ? "✓" : warn ? "!" : "✗"), text));
  const hasDesc = !!(iDef.desc || "").trim();
  line(hasDesc, hasDesc ? "Item card text written" : "No item card text yet (Item card → Description; the forge suggests one)");
  if (!helperUp) line(false, "The local helper is off: its 3D model and icon can't be checked", true);
  else {
    line(!!(f && f.glb), f && f.glb ? "3D model" : "No 3D model yet: players would see it without one", true);
    line(!!(f && f.icon), f && f.icon ? "Inventory icon" : "No icon yet", true);
  }
  line(known, known ? "Its model ships with the game already" : "Its model is new: players get it with the next build (Export for the build, commit, build)", true);
  node.append(el("p", {class: "d-text"}, "It drops and sells at once, and monsters can name it as a drop. It can't be removed afterwards (only retired)."));
  if (!hasDesc) {
    await uiDialog({title: `Put ${iDef.name} in the game`, node, ok: "OK", cancel: false});
    return;
  }
  if (!(await uiDialog({title: `Put ${iDef.name} in the game`, node, ok: "Put it in the game"}))) return;
  const was = {...iDef};
  delete iDef.draft;
  try { await saveItem(`${iDef.name} is in the game: it drops and sells from now on.`); }
  catch (e) { iDef = was; status(e.message, true); }
}

async function setRetired(on) {
  if (iDirty) { status("Save it first.", true); return; }
  if (on && !(await uiConfirm(`Retire ${iDef.name}? It stops dropping and selling. The ones players hold stay (and keep working).`, {title: "Retire " + iDef.name, ok: "Retire", danger: true}))) return;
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
  if (!(await uiConfirm(builtIn ? `Put ${iDef.name} back as it is in the build (forget the studio's edits)?` : `Delete the draft ${iDef.name}? Its art files stay on disk.`,
    {title: builtIn ? "Reset " + iDef.name : "Delete " + iDef.name, ok: builtIn ? "Reset" : "Delete", danger: true}))) return;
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
    if (!(await uiConfirm(`Import ${missing.length} item(s) from the workshop as drafts: ${missing.map((o) => o.name).join(", ")}?`, {title: "Import drafts", ok: "Import"}))) return;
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
    const head = el("div", {class: "working"}, el("span", {class: "spin"}), "Running the game's headless checks…");
    const pre = el("pre", {class: "log tall"});
    uiDialog({title: "Smoke test", node: el("div", {}, head, pre), ok: "Close", cancel: false, wide: true});
    const tick = async () => {
      if (!pre.isConnected) return;
      const {job: j, log} = await helperCall(`/api/jobs/${job}/log`);
      const atEnd = pre.scrollTop + pre.clientHeight >= pre.scrollHeight - 20;
      pre.textContent = log;
      if (atEnd) pre.scrollTop = pre.scrollHeight;
      if (["queued", "running"].includes(j.status)) setTimeout(tick, 1500);
      else head.replaceWith(el("div", {class: "result " + (j.status === "done" ? "ok" : "bad")}, j.status === "done" ? "✓ " : "✗ ", j.summary || j.status));
    };
    setTimeout(tick, 300);
  } catch (e) { status("Needs the local helper (backoffice/start.cmd): " + e.message, true); }
};

window.addEventListener("beforeunload", (e) => { if (iDirty) { e.preventDefault(); e.returnValue = ""; } });
