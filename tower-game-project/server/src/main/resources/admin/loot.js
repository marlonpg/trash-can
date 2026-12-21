// Tower Studio, Loot tab: the loot rules (data/loot.json, or the studio's version in MySQL) and a drop simulator.
// Rarity chances, gold per pile, loot tables (monsters' and chests'), champion extras, jewel weights,
// precious-jewel odds (bosses, elites) and the upgrade table. Saving applies at once; Export bakes them into the build.
"use strict";

let lootDef = null;       // the rules being edited
let lootInfo = null;      // {shipped, custom, jewels: {id: {name, upgrade}}, maxPlus}
let lootDirty = false;
let lootJewelLevel = 5;   // the level the jewel shares are shown for

studioTabs.loot = {show: () => openLoot()};

async function openLoot() {
  try {
    if (!meta) meta = await api("meta");
    if (!lootDef || !lootDirty) {
      const r = await api("loot");
      lootInfo = r;
      lootDef = r.def;
      lootDirty = false;
    }
    location.hash = "loot";
    buildLootForm();
    await fillSimChoices();
  } catch (e) { status(e.message, true); }
}

function lootChanged(rebuild = false) {
  lootDirty = true;
  if (rebuild) buildLootForm(); else lootBadge();
}

function lootBadge() {
  const same = JSON.stringify(sortKeys(lootDef)) === JSON.stringify(sortKeys(lootInfo.shipped));
  $("lBadge").textContent = lootDirty ? "not saved" : same ? "as in the build" : "the studio's rules (differ from the build)";
  $("lBadge").className = "badge" + (lootDirty || !same ? " custom" : "");
}

/** A number input on obj[key]; pct: shown as % (stored 0..1). */
function lNum(obj, key, lo, hi, step, pct = false, after = null) {
  const v = obj[key];
  const i = el("input", {type: "number", min: pct ? lo * 100 : lo, max: pct ? hi * 100 : hi, step: pct ? step * 100 : step,
    value: v === undefined ? "" : pct ? round2(v * 100) : v});
  i.oninput = () => {
    if (i.value === "") return;
    const x = clamp(+i.value, pct ? lo * 100 : lo, pct ? hi * 100 : hi);
    obj[key] = pct ? Math.round(x * 100) / 10000 : x;
    lootChanged();
    if (after) after();
  };
  return i;
}

function lBool(obj, key, title) {
  const c = el("input", {type: "checkbox", checked: !!obj[key], title: title || ""});
  c.onchange = () => { if (c.checked) obj[key] = true; else delete obj[key]; lootChanged(); };
  return c;
}

function lootSet(legend, desc) {
  const f = el("fieldset", {}, el("legend", {}, legend));
  if (desc) f.append(el("div", {class: "desc"}, desc));
  return f;
}

function jewelName(id) { return (lootInfo.jewels[id] || {}).name || id; }

function buildLootForm() {
  const f = $("lForm");
  f.innerHTML = "";
  lootBadge();
  const d = lootDef;

  // --- rarity and gold
  const rar = lootSet("Item rarity", "Chance of each rarity per item that drops, before magic find (which multiplies all three). The rest are plain (common).");
  const rarOut = el("span", {class: "hint"});
  const rarSum = () => { rarOut.textContent = `common: ${round2((1 - d.rarity.unique - d.rarity.rare - d.rarity.magic) * 100)}%`; };
  rar.append(row("Unique", el("span", {}, lNum(d.rarity, "unique", 0, 1, 0.001, true, rarSum), "%")));
  rar.append(row("Rare", el("span", {}, lNum(d.rarity, "rare", 0, 1, 0.001, true, rarSum), "%")));
  rar.append(row("Magic", el("span", {}, lNum(d.rarity, "magic", 0, 1, 0.001, true, rarSum), "%")));
  rar.append(row("", rarOut));
  rarSum();
  const gold = lootSet("Gold per pile", "min..max (random) × (base + per level × the monster's level).");
  const goldOut = el("span", {class: "hint"});
  const goldEx = () => {
    const g = d.gold, at = (l) => `${Math.round(g.min * (g.base + g.per_level * l))}–${Math.round(g.max * (g.base + g.per_level * l))}`;
    goldOut.textContent = `level 1: ${at(1)} · level 10: ${at(10)} · level 30: ${at(30)}`;
  };
  gold.append(row("Base", lNum(d.gold, "base", 0, 1000, 0.5, false, goldEx)));
  gold.append(row("Per level", lNum(d.gold, "per_level", 0, 1000, 0.1, false, goldEx)));
  gold.append(row("Random", el("span", {}, lNum(d.gold, "min", 0.01, 10, 0.05, false, goldEx), " to ", lNum(d.gold, "max", 0.01, 10, 0.05, false, goldEx))));
  gold.append(row("", goldOut));
  goldEx();
  f.append(el("div", {style: "display:flex;gap:12px;flex-wrap:wrap"}, rar, gold));

  // --- loot tables
  const tb = lootSet("Loot tables", "Each roll picks ONE of gold / potion / jewel / item, or nothing. Monsters use their table (set in the Monsters tab); "
    + "chests use \"chest\". Sure = always one more; precious = its jewels use the precious odds below; item level + raises the item level; MF adds magic find.");
  const grid = el("table", {class: "grid"});
  grid.append(el("tr", {}, ...["table", "rolls", "gold %", "potion %", "jewel %", "item %", "nothing", "sure item", "sure jewel", "precious", "extra jewel", "item lvl +", "MF %"].map((h) => el("th", {}, h))));
  for (const [id, t] of Object.entries(d.tables)) {
    const nothing = el("td", {class: "out"});
    const upd = () => { nothing.textContent = round2((1 - (t.gold || 0) - (t.potion || 0) - (t.jewel || 0) - (t.item || 0)) * 100) + "%"; };
    grid.append(el("tr", {},
      el("td", {}, el("b", {}, id)),
      el("td", {}, lNum(t, "rolls", 0, 20, 1)),
      ...["gold", "potion", "jewel", "item"].map((k) => el("td", {}, lNum(t, k, 0, 1, 0.005, true, upd))),
      nothing,
      el("td", {}, lBool(t, "sure_item", "Always at least one item")),
      el("td", {}, lBool(t, "sure_jewel", "Always one more jewel")),
      el("td", {}, lBool(t, "precious", "Its jewels use the precious odds")),
      el("td", {}, lBool(t, "extra_jewel", "One more jewel (chests)")),
      el("td", {}, lNum(t, "ilvl_bonus", 0, 10, 1)),
      el("td", {}, lNum(t, "mf", 0, 1000, 5))));
    upd();
  }
  tb.append(grid);
  f.append(tb);

  // --- champions
  const c = d.champion;
  const ch = lootSet("Champions", "A champion (gold ring) drops its own loot, plus these extras.");
  const tsel = el("select", {}, ...Object.keys(d.tables).map((k) => el("option", {value: k}, k)));
  tsel.value = c.table;
  tsel.onchange = () => { c.table = tsel.value; lootChanged(); };
  ch.append(row("Extra rolls", el("span", {}, lNum(c, "times", 0, 10, 1), " × table ", tsel)));
  ch.append(row("Level +", lNum(c, "level_bonus", 0, 10, 1)));
  ch.append(row("Magic find +", el("span", {}, lNum(c, "mf", 0, 1000, 5), "%")));
  ch.append(row("Jewel", el("span", {}, lNum(c, "jewel", 0, 1, 0.01, true), "% chance")));
  f.append(ch);

  // --- jewels
  const jw = lootSet("Jewels", "Which jewel a normal jewel drop is: weighted among those whose monster level is reached.");
  const lv = el("input", {type: "number", min: 1, max: 100, value: lootJewelLevel, style: "width:56px"});
  const jg = el("table", {class: "grid"});
  const shares = {};
  const jUpd = () => {
    let total = 0;
    for (const j of Object.values(d.jewels)) if (lootJewelLevel >= (j.min_level || 1)) total += j.weight;
    for (const [id, j] of Object.entries(d.jewels))
      shares[id].textContent = lootJewelLevel >= (j.min_level || 1) && total > 0 ? round2(j.weight / total * 100) + "%" : "—";
  };
  lv.oninput = () => { lootJewelLevel = clamp(+lv.value || 1, 1, 100); jUpd(); };
  jg.append(el("tr", {}, el("th", {}, "jewel"), el("th", {}, "weight"), el("th", {}, "from level"), el("th", {}, "", "share at level ", lv)));
  for (const [id, j] of Object.entries(d.jewels)) {
    shares[id] = el("td", {class: "out"});
    const ml = el("input", {type: "number", min: 1, max: 100, step: 1, value: j.min_level || 1});
    ml.oninput = () => { const v = clamp(+ml.value || 1, 1, 100); if (v > 1) j.min_level = v; else delete j.min_level; lootChanged(); jUpd(); };
    jg.append(el("tr", {}, el("td", {}, jewelName(id) + (lootInfo.jewels[id] && lootInfo.jewels[id].upgrade ? " (upgrade)" : "")),
      el("td", {}, lNum(j, "weight", 0, 1000, 0.5, false, jUpd)), el("td", {}, ml), shares[id]));
  }
  jw.append(jg);
  jUpd();
  f.append(jw);

  // --- precious jewels
  const pr = lootSet("Precious jewels", "What bosses and elites drop (tables marked precious) from the level below up: these odds, in this order. "
    + "Must add up to 100%. Weaker bosses and elites drop from the normal jewel list, like everyone else.");
  if (d.precious_min_level === undefined) d.precious_min_level = 1;
  pr.append(row("from monster level", lNum(d, "precious_min_level", 1, 100, 1)));
  const pOut = el("span", {class: "hint"});
  const pUpd = () => {
    const s = Object.values(d.precious_jewels).reduce((a, b) => a + b, 0);
    pOut.textContent = `total ${round2(s * 100)}%` + (Math.abs(s - 1) > 0.001 ? " — must be 100%" : "");
    pOut.style.color = Math.abs(s - 1) > 0.001 ? "#ff8a70" : "";
  };
  for (const id of Object.keys(d.precious_jewels))
    pr.append(row(jewelName(id), el("span", {}, lNum(d.precious_jewels, id, 0, 1, 0.01, true, pUpd), "%",
      el("button", {title: "Take it out", onclick: () => { delete d.precious_jewels[id]; lootChanged(true); }}, "×"))));
  const missing = Object.keys(lootInfo.jewels).filter((id) => !(id in d.precious_jewels));
  if (missing.length) {
    const s = el("select", {}, ...missing.map((id) => el("option", {value: id}, jewelName(id))));
    pr.append(row("", el("span", {}, s, el("button", {onclick: () => { d.precious_jewels[s.value] = 0; lootChanged(true); }}, "+ Add"))));
  }
  pr.append(row("", pOut));
  pUpd();
  f.append(pr);

  // --- upgrades
  const up = lootSet("Upgrades (+1 … +" + lootInfo.maxPlus + ")", "Each step covers its + up to the next step: the jewel it takes, the chance "
    + "(+ step per level above its start), what a failure does (nothing, drop a level, or DESTROY the item), and what each level adds to an "
    + "armor piece and to a weapon's damage: a % of what it has so far (so it grows on earlier levels) plus a flat amount.");
  const ug = el("table", {class: "grid"});
  ug.append(el("tr", {}, ...["from", "jewel", "chance %", "step % per +", "on failure", "armor % per +", "flat armor per +", "damage % per +", "flat damage per +", ""].map((h) => el("th", {}, h))));
  const upJewels = Object.keys(lootInfo.jewels).filter((id) => lootInfo.jewels[id].upgrade);
  d.upgrades.forEach((u, i) => {
    const js = el("select", {}, ...upJewels.map((id) => el("option", {value: id}, jewelName(id))));
    js.value = u.jewel;
    js.onchange = () => { u.jewel = js.value; lootChanged(true); };
    const fs = el("select", {}, ...["none", "drop", "destroy"].map((k) => el("option", {value: k}, {none: "nothing", drop: "drops a level", destroy: "DESTROYED"}[k])));
    fs.value = u.fail;
    fs.onchange = () => { u.fail = fs.value; lootChanged(true); };
    const step = el("input", {type: "number", min: -50, max: 50, step: 0.5, value: round2((u.step || 0) * 100)});
    step.oninput = () => { const v = clamp(+step.value || 0, -50, 50) / 100; if (v) u.step = v; else delete u.step; lootChanged(); drawUpgradeOdds(); };
    const from = el("input", {type: "number", min: 0, max: lootInfo.maxPlus - 1, step: 1, value: u.from});
    if (i === 0) from.disabled = true;
    from.oninput = () => { u.from = clamp(+from.value || 0, 0, lootInfo.maxPlus - 1); lootChanged(); drawUpgradeOdds(); };
    ug.append(el("tr", {}, el("td", {}, "+", from), el("td", {}, js), el("td", {}, lNum(u, "chance", 0.01, 1, 0.01, true, drawUpgradeOdds)),
      el("td", {}, step), el("td", {}, fs),
      el("td", {}, lNum(u, "armor_pct", 0, 1, 0.01, true, drawUpgradeOdds)), el("td", {}, lNum(u, "armor_flat", 0, 1000, 0.5, false, drawUpgradeOdds)),
      el("td", {}, lNum(u, "damage_pct", 0, 1, 0.01, true, drawUpgradeOdds)), el("td", {}, lNum(u, "damage_flat", 0, 1000, 0.5, false, drawUpgradeOdds)),
      el("td", {}, i === 0 ? "" : el("button", {title: "Remove this step", onclick: () => { d.upgrades.splice(i, 1); lootChanged(true); }}, "×"))));
  });
  up.append(ug);
  up.append(el("button", {onclick: () => {
    const last = d.upgrades[d.upgrades.length - 1];
    d.upgrades.push({from: Math.min(lootInfo.maxPlus - 1, last.from + 1), jewel: last.jewel, chance: 0.5, fail: last.fail, armor_pct: last.armor_pct || 0, armor_flat: last.armor_flat || 0, damage_pct: last.damage_pct || 0, damage_flat: last.damage_flat || 0});
    lootChanged(true);
  }}, "+ Add a step"));
  up.append(el("div", {id: "lUpOdds"}));
  f.append(up);
  drawUpgradeOdds();

  const raw = el("details", {}, el("summary", {}, "Raw JSON (everything, for advanced edits)"),
    el("textarea", {id: "lRaw", spellcheck: "false", style: "width:100%;height:220px;font:11px/1.3 monospace"}),
    el("button", {onclick: () => {
      try { lootDef = JSON.parse($("lRaw").value); lootChanged(true); status("Applied."); } catch (e) { status(e.message, true); }
    }}, "Apply JSON"));
  f.append(raw);
  $("lRaw").value = JSON.stringify(lootDef, null, 2);
}

/** Per +: the chance, and what it takes on average (jewels by kind), counting the levels a failure drops. */
function drawUpgradeOdds() {
  const box = $("lUpOdds");
  if (!box) return;
  const ups = [...lootDef.upgrades].sort((a, b) => a.from - b.from);
  const rule = (p) => { let r = null; for (const u of ups) if (p >= u.from) r = u; return r; };
  const t = el("table", {class: "grid", style: "margin-top:8px"});
  t.append(el("tr", {}, ...["+", "chance", "on failure", "jewels to get here from +0 (average)", "items that survive"].map((h) => el("th", {}, h))));
  let prev = {};          // expected jewels to go from +(p-1) to +p
  let total = {};         // expected jewels from +0 to +p
  let survive = 1;
  for (let p = 0; p < lootInfo.maxPlus; p++) {
    const r = rule(p);
    if (!r) break;
    const ch = clamp(r.chance + (r.step || 0) * (p - r.from), 0.0001, 1);
    // E[p -> p+1] = (one jewel + (1 - ch) x E[p-1 -> p] if a failure drops a level) / ch
    const e = {};
    e[r.jewel] = 1;
    if (r.fail === "drop") for (const [k, v] of Object.entries(prev)) e[k] = (e[k] || 0) + (1 - ch) * v;
    for (const k of Object.keys(e)) e[k] /= ch;
    if (r.fail === "destroy") { for (const k of Object.keys(e)) e[k] = 1 / ch; survive *= ch; }
    for (const [k, v] of Object.entries(e)) total[k] = (total[k] || 0) + v;
    prev = e;
    const cost = Object.entries(total).map(([k, v]) => `${Math.round(v * 10) / 10} ${jewelName(k).split(" ")[0]}`).join(", ");
    t.append(el("tr", {}, el("td", {}, `+${p} → +${p + 1}`), el("td", {class: "out"}, round2(ch * 100) + "%"),
      el("td", {}, {none: "—", drop: "drops a level", destroy: "DESTROYED"}[r.fail]), el("td", {}, cost),
      el("td", {class: "out"}, r.fail === "destroy" || survive < 1 ? round2(survive * 100) + "%" : "100%")));
  }
  box.innerHTML = "";
  box.append(t);
  box.append(el("div", {class: "hint"}, "\"Items that survive\": of 100 items pushed this far with Obsidian-like steps, how many are not destroyed on the way."));
}

// ------------------------------------------------------------------ simulator

async function fillSimChoices() {
  const what = $("lWhat").value;
  const s = $("lId");
  const keep = s.value;
  s.innerHTML = "";
  if (what === "monster") {
    $("lIdLabel").textContent = "Monster";
    for (const m of meta.monsters) s.append(el("option", {value: m.id}, `${m.name} (${m.id})`));
  } else if (what === "floor") {
    $("lIdLabel").textContent = "Floor";
    const fl = await api("floors");
    for (const x of fl) s.append(el("option", {value: x.n}, `Floor ${x.n} — ${x.name}`));
  } else {
    $("lIdLabel").textContent = "Loot table";
    for (const k of Object.keys(lootDef.tables)) s.append(el("option", {value: k}, k));
  }
  if ([...s.options].some((o) => o.value === keep)) s.value = keep;
  $("lLevelRow").hidden = what === "floor";
  $("lChampRow").hidden = what !== "monster";
  $("lRuns").value = what === "floor" ? Math.min(+$("lRuns").value || 20, 100) : $("lRuns").value;
}

$("lWhat").onchange = () => { if (lootDef) fillSimChoices().catch((e) => status(e.message, true)); };

$("lRun").onclick = async () => {
  const box = $("lResult");
  box.innerHTML = '<p class="hint">Rolling…</p>';
  const req = {def: lootDef, what: $("lWhat").value, id: $("lWhat").value === "floor" ? +$("lId").value : $("lId").value,
    level: +$("lLevel").value || 1, runs: +$("lRuns").value || 1, mf: +$("lMf").value || 0, champion: $("lChamp").checked};
  try {
    const r = await api("loot/simulate", {method: "POST", body: JSON.stringify(req)});
    showSim(r);
  } catch (e) {
    box.innerHTML = "";
    box.append(el("div", {style: "color:#ff8a70"}, e.message));
  }
};

function showSim(r) {
  const box = $("lResult");
  box.innerHTML = "";
  const unit = r.unit, n = r.runs;
  const pace = Math.max(1, +$("lPace").value || 12);
  const killsPerRun = r.kills / Math.max(1, n);
  const minutesPerRun = unit === "chest" ? 0 : killsPerRun / pace;
  const every = (count) => {
    if (!count) return "never in " + n;
    const per = n / count;
    let s = per < 1 ? `${round2(1 / per)} per ${unit}` : `1 every ${per < 10 ? round2(per) : Math.round(per)} ${unit}s`;
    if (minutesPerRun > 0 && per >= 1) {
      const min = per * minutesPerRun;
      s += min < 60 ? ` (~${Math.max(1, Math.round(min))} min)` : ` (~${round2(min / 60)} h)`;
    }
    return s;
  };
  box.append(el("div", {class: "hint", style: "margin-top:8px"},
    `${n} ${unit}s` + (unit === "climb" ? `, ${r.kills} kills (${Math.round(killsPerRun)} a climb), ${r.champions} champions, ${r.chests} chests` : "")
    + (minutesPerRun ? ` · time at ${pace} kills a minute` : "")));
  if (r.note) box.append(el("div", {class: "hint"}, r.note));
  const t = el("table", {});
  const add = (k, v) => t.append(el("tr", {}, el("td", {}, k), el("td", {class: "n"}, v)));
  add("Gold", `${Math.round(r.gold / n * 10) / 10} per ${unit} (${r.goldPiles} piles)`);
  add("Potions", every(r.potions));
  add("Items", every(r.items));
  for (const [rar, c] of Object.entries(r.rarity)) add(`  ${rar}`, every(c));
  box.append(t);
  box.append(el("h4", {}, "Jewels"));
  const jt = el("table", {});
  for (const [id, c] of Object.entries(r.jewels)) jt.append(el("tr", {}, el("td", {}, jewelName(id)), el("td", {class: "n"}, every(c))));
  box.append(jt);
  if (r.bases.length) {
    box.append(el("h4", {}, "Items by kind"));
    const it = el("table", {});
    for (const b of r.bases.slice(0, 14))
      it.append(el("tr", {}, el("td", {}, b.name + (b.named ? ` (${b.named} named drops)` : "")), el("td", {class: "n"}, every(b.count))));
    box.append(it);
  }
}

// ------------------------------------------------------------------ actions

$("lSave").onclick = async () => {
  try {
    const r = await api("loot", {method: "PUT", body: JSON.stringify(lootDef)});
    lootInfo = r;
    lootDef = r.def;
    lootDirty = false;
    buildLootForm();
    status(r.msg);
  } catch (e) { status(e.message, true); }
};

$("lReset").onclick = async () => {
  if (!(await uiConfirm("Forget the studio's loot rules and use the build's (data/loot.json)?", {title: "Reset the loot rules", ok: "Reset", danger: true}))) return;
  try {
    const r = await api("loot", {method: "DELETE"});
    lootInfo = r;
    lootDef = r.def;
    lootDirty = false;
    buildLootForm();
    status("Back to the build's rules.");
  } catch (e) { status(e.message, true); }
};

$("lDownload").onclick = () => {
  const a = el("a", {href: URL.createObjectURL(new Blob([JSON.stringify(lootDef, null, "\t") + "\n"], {type: "application/json"})), download: "loot.json"});
  a.click();
};

$("lExport").onclick = async () => {
  if (lootDirty) { status("Save to game first: Export writes what the server uses.", true); return; }
  try {
    const all = await api("loot/export");
    const r = await fetch(HELPER + "/api/game-data/loot", {method: "POST", body: JSON.stringify(all), headers: {"Content-Type": "text/plain"}});
    const body = await r.json();
    if (!r.ok) throw new Error(body.error || r.statusText);
    status(`Written: ${body.written.join(", ")}. Run the smoke test, commit, and make the build.`);
  } catch (e) {
    status("The local helper isn't running (backoffice/start.cmd): start it, or use Download JSON and put it in data/loot.json. (" + e.message + ")", true);
  }
};

window.addEventListener("beforeunload", (e) => { if (lootDirty) { e.preventDefault(); e.returnValue = ""; } });
