// Tower Studio, Players tab (support): find a player, see their character, fix what went wrong.
// Every change is a server action (on the live hero if they're online), needs a reason, and goes to the
// support log with your name. Items taken away are kept whole in the log: "Give back" returns them.
"use strict";

let plMeta = null;        // bases, jewels, rarities, sizes (players/meta)
let plList = [];
let plId = null;          // the open player
let plData = null;        // {player, save, log}
let plSearchTimer = 0;
const PL_SLOTS = ["weapon", "helmet", "armor", "gloves", "pants", "boots", "amulet", "ring"];

studioTabs.players = {show: (sub) => openPlayers(sub)};

async function openPlayers(sub) {
  try {
    if (!plMeta) plMeta = await api("players/meta");
    $("pBy").value = localStorage.getItem("towerSupportName") || "";
    await plRefreshList();
    if (sub) await plOpen(+sub);
    else if (plId == null) location.hash = "players";
  } catch (e) { status(e.message, true); }
}

$("pBy").oninput = () => localStorage.setItem("towerSupportName", $("pBy").value.trim());
$("pSearch").oninput = () => { clearTimeout(plSearchTimer); plSearchTimer = setTimeout(() => plRefreshList().catch((e) => status(e.message, true)), 250); };
$("pOnlineOnly").onchange = () => plDrawList();
$("pRefresh").onclick = async () => {
  try {
    await plRefreshList();
    if (plId != null) await plOpen(plId);
  } catch (e) { status(e.message, true); }
};
$("pAllLog").onclick = () => plShowAllLog().catch((e) => status(e.message, true));

async function plRefreshList() {
  const r = await api("players?q=" + encodeURIComponent($("pSearch").value.trim()));
  plList = r.players;
  $("pCount").textContent = `${r.online} online`;
  plDrawList();
}

function plAgo(ms) {
  if (!ms) return "never";
  const s = (Date.now() - ms) / 1000;
  if (s < 90) return "just now";
  if (s < 5400) return Math.round(s / 60) + " min ago";
  if (s < 129600) return Math.round(s / 3600) + " h ago";
  return Math.round(s / 86400) + " days ago";
}

function plWhen(ms) {
  return ms ? new Date(ms).toLocaleString() : "—";
}

function plWhere(o) {
  if (!o) return "";
  return o.floor ? `floor ${o.floor}` : o.zone === "camp" ? "camp" : o.zone;
}

function plDrawList() {
  const box = $("pList");
  box.innerHTML = "";
  const t = el("table");
  const only = $("pOnlineOnly").checked;
  for (const p of plList) {
    if (only && !p.online) continue;
    const tr = el("tr", {class: p.id === plId ? "on" : "", onclick: () => plOpen(p.id).catch((e) => status(e.message, true))},
      el("td", {}, el("span", {class: "dot" + (p.online ? " on" : "")}), el("span", {class: "name"}, p.username), " ",
        p.ban ? el("span", {class: "banned"}, "banned") : "",
        el("div", {class: "small"}, p.online ? `online · ${plWhere(p.online)}` : `last seen ${plAgo(p.lastLogin)}`)),
      el("td", {style: "text-align:right"}, p.hasCharacter ? `lv ${p.level}` : el("span", {class: "small"}, "no character"),
        el("div", {class: "small"}, p.hasCharacter ? `${p.gold} gold` : "")));
    t.append(tr);
  }
  box.append(t);
  if (!t.children.length) box.append(el("p", {class: "hint", style: "padding:10px"}, "Nobody found."));
}

async function plOpen(id) {
  plData = await api("players/" + id);
  plId = id;
  history.replaceState(null, "", "#players/" + id);
  plDrawList();
  plDraw();
}

/** Sends an action: asks why (it goes to the log), then shows the player again. */
async function plAct(action, params = {}, question = "Why? (it goes to the support log)", extra = []) {
  let by = $("pBy").value.trim();
  const danger = ["ban", "remove_item", "kick", "gold", "jewels"].includes(action) && !(params.amount > 0);
  const f = await uiDialog({title: question.split(":")[0].replace(/\?$/, ""), text: question.includes(":") ? "" : question,
    ok: "Do it", danger, fields: [
      ...extra,
      ...(by ? [] : [{id: "by", label: "Your name", hint: "Goes to the support log with every change (kept on this PC)", required: true}]),
      {id: "reason", label: "Why?", type: "textarea", rows: 3, required: true, placeholder: "e.g. lost it to a bug on floor 3 (ticket #123)",
        hint: "Goes to the support log" + (action === "ban" ? "; the player sees it" : ""), check: (v) => v.length < 3 ? "At least 3 letters." : v.length > 300 ? "At most 300." : ""}]});
  if (!f) return;
  if (f.by) { by = f.by; $("pBy").value = by; localStorage.setItem("towerSupportName", by); }
  const reason = f.reason;
  for (const x of extra) params[x.id] = f[x.id];
  try {
    const r = await api("players/" + plId, {method: "POST", body: JSON.stringify({action, by, reason, ...params})});
    plData = r;
    plDraw();
    status(r.msg);
    plRefreshList().catch(() => {});
  } catch (e) { status(e.message, true); }
}

function plSet(legend) {
  return el("fieldset", {}, el("legend", {}, legend));
}

function plItemName(it) {
  return el("span", {class: "r-" + (it.rarity || "common")}, (it.name || it.base) + (it.plus ? ` +${it.plus}` : ""));
}

function plItemInfo(it) {
  const bits = [];
  if (it.damage) bits.push(`dmg ${Math.round(it.damage * 10) / 10}`);
  if (it.armor) bits.push(`armor ${Math.round(it.armor * 10) / 10}`);
  if (it.ilvl) bits.push(`ilvl ${it.ilvl}`);
  if (it.durability != null && it.max_durability) bits.push(`dur ${Math.round(it.durability)}/${Math.round(it.max_durability)}`);
  for (const a of it.affixes || []) bits.push(`${a.id} ${a.value}`);
  if (it.starter) bits.push("starter");
  return el("span", {class: "small", title: JSON.stringify(it, null, 1)}, bits.join(" · "));
}

function plItemsTable(items, where) {
  const t = el("table", {class: "grid"});
  const entries = Array.isArray(items) ? items.map((it, i) => [i, it]) : Object.entries(items);
  if (!entries.length) return el("p", {class: "small"}, "Empty.");
  for (const [key, it] of entries) {
    t.append(el("tr", {},
      el("td", {class: "small"}, where === "worn" ? key : "#" + (+key + 1)),
      el("td", {}, plItemName(it), el("div", {}, plItemInfo(it))),
      el("td", {style: "text-align:right"}, it.starter && key === "weapon" ? "" :
        el("button", {class: "danger", title: "Take it away (kept in the support log: it can be given back)",
          onclick: () => plAct("remove_item", {where, key: where === "worn" ? key : +key},
            `Take away ${it.name || it.base}${it.plus ? " +" + it.plus : ""}: why? (e.g. duplicated)`)}, "Take away"))));
  }
  return t;
}

function plDraw() {
  const v = $("pView");
  v.innerHTML = "";
  const p = plData.player, s = plData.save;
  v.append(el("h2", {}, el("span", {class: "dot" + (p.online ? " on" : "")}), p.username, " ", p.ban ? el("span", {class: "banned"}, "banned") : ""));
  v.append(el("div", {class: "small"}, `account #${p.id} · created ${plWhen(p.created)} · last login ${plWhen(p.lastLogin)} · saved ${plWhen(p.saved)}`));
  if (p.online) {
    const o = p.online;
    v.append(el("div", {class: "hint"}, `Online now: ${plWhere(o)} (${o.x}, ${o.z}) · HP ${o.hp}/${o.maxHp} · heard from ${Math.round(o.idleMs / 1000)} s ago. Changes reach their game at once.`));
  }

  // --- account
  const acc = plSet("Account");
  if (p.ban) acc.append(el("div", {class: "banned", style: "display:inline-block;margin-bottom:6px"},
    `Banned ${p.ban.until ? "until " + plWhen(p.ban.until) : "for good"} by ${p.ban.by}: ${p.ban.reason}`));
  const hours = el("select", {}, ...[["1", "1 hour"], ["24", "1 day"], ["168", "7 days"], ["720", "30 days"], ["0", "for good"]]
    .map(([h, l]) => el("option", {value: h}, l)));
  hours.value = "24";
  acc.append(el("div", {class: "row"},
    p.online ? el("button", {onclick: () => plAct("kick", {}, "Disconnect them: why?")}, "Kick") : "",
    p.ban ? el("button", {onclick: () => plAct("unban", {}, "Lift the ban: why?")}, "Lift the ban")
      : el("span", {}, el("button", {class: "danger", onclick: () => plAct("ban", {hours: +hours.value}, "Ban: why? (the player sees it)")}, "Ban"), " ", hours),
    el("button", {title: "For a player who lost their password: set a new one and tell them through a channel you trust",
      onclick: () => {
        plAct("password", {}, "New password for " + p.username + ": why? (the password itself is never logged)",
          [{id: "password", label: "New password", type: "password", required: true, hint: "6 to 64 characters; tell the player through a channel you trust",
            check: (v) => v.length < 6 || v.length > 64 ? "6 to 64 characters." : ""}]);
      }}, "New password")));
  v.append(acc);

  if (!s) {
    v.append(el("p", {class: "hint"}, "This account has no character yet."));
    v.append(plLogSet(plData.log, false));
    return;
  }

  // --- character, gold, jewels
  const cols = el("div", {class: "cols"});
  const ch = plSet("Character");
  ch.append(el("div", {}, `Level ${s.level} · ${s.xp} xp · ${s.points} points to spend · best floor ${s.best_floor}`
    + (s.curupira_defeated ? " · beat the Curupira" : "")));
  ch.append(el("div", {class: "small"}, Object.entries(s.stats).map(([k, x]) => `${k} ${x}`).join(" · ")));
  const amt = el("input", {type: "number", value: 100, style: "width:90px"});
  const gw = el("select", {}, el("option", {value: "bag"}, "carried"), el("option", {value: "vault"}, "vault"));
  ch.append(el("div", {class: "row", style: "margin-top:6px"}, el("label", {}, "Gold"),
    el("span", {}, `${s.gold} carried · ${s.vault_gold} in the vault`)));
  ch.append(el("div", {class: "row"}, el("label", {}, ""), el("span", {}, amt, " ", gw, " ",
    el("button", {onclick: () => plAct("gold", {amount: Math.abs(+amt.value), where: gw.value}, `Give ${Math.abs(+amt.value)} gold: why?`)}, "Give"), " ",
    el("button", {onclick: () => plAct("gold", {amount: -Math.abs(+amt.value), where: gw.value}, `Take ${Math.abs(+amt.value)} gold: why?`)}, "Take"))));
  const pot = el("input", {type: "number", min: 0, max: plMeta.maxPotions, value: s.potions, style: "width:60px"});
  ch.append(el("div", {class: "row"}, el("label", {}, "Potions"), el("span", {}, pot, ` / ${plMeta.maxPotions} `,
    el("button", {onclick: () => plAct("potions", {amount: +pot.value}, `Set potions to ${pot.value}: why?`)}, "Set"))));
  cols.append(ch);

  const jw = plSet("Jewels");
  const jt = el("table", {class: "grid"});
  jt.append(el("tr", {}, el("th", {}, "jewel"), el("th", {}, "carried"), el("th", {}, "vault"), el("th", {}, "")));
  for (const [id, name] of Object.entries(plMeta.jewels)) {
    const n = el("input", {type: "number", value: 1, min: 1, style: "width:52px"});
    const where = el("select", {}, el("option", {value: "bag"}, "carried"), el("option", {value: "vault"}, "vault"));
    jt.append(el("tr", {}, el("td", {}, name), el("td", {}, String(s.jewels[id] || 0)), el("td", {}, String(s.vault_jewels[id] || 0)),
      el("td", {}, n, " ", where, " ",
        el("button", {onclick: () => plAct("jewels", {jewel: id, amount: Math.abs(+n.value), where: where.value}, `Give ${n.value} ${name}: why?`)}, "+"), " ",
        el("button", {onclick: () => plAct("jewels", {jewel: id, amount: -Math.abs(+n.value), where: where.value}, `Take ${n.value} ${name}: why?`)}, "−"))));
  }
  jw.append(jt);
  cols.append(jw);
  v.append(cols);

  // --- items
  const items = el("div", {class: "cols"});
  const worn = plSet("Worn");
  worn.append(plItemsTable(s.equipment, "worn"));
  items.append(worn);
  const bag = plSet(`Bag (${s.bag.length} items; ${plMeta.bagSize} slots with jewel stacks)`);
  bag.append(plItemsTable(s.bag, "bag"));
  items.append(bag);
  const vault = plSet(`Vault (${s.vault.length} items)`);
  vault.append(plItemsTable(s.vault, "vault"));
  items.append(vault);
  v.append(items);

  // --- give an item
  const give = plSet("Give an item");
  const bases = plMeta.bases.filter((b) => !b.retired);
  const bs = el("select", {}, ...PL_SLOTS.flatMap((slot) => {
    const list = bases.filter((b) => b.slot === slot);
    return list.length ? [el("optgroup", {label: slot}, ...list.map((b) => el("option", {value: b.id}, `${b.name} (lv ${b.minLevel})`)))] : [];
  }), ...bases.filter((b) => !PL_SLOTS.includes(b.slot))
    .map((b) => el("option", {value: b.id}, `${b.name} (${b.slot})`)));
  const rs = el("select", {}, ...plMeta.rarities.map((r) => el("option", {value: r, class: "r-" + r}, r)));
  const il = el("input", {type: "number", min: 1, max: 100, value: Math.max(1, s.level), style: "width:56px"});
  const pl = el("input", {type: "number", min: 0, max: plMeta.maxPlus, value: 0, style: "width:50px"});
  const gw2 = el("select", {}, el("option", {value: "bag"}, "to the bag"), el("option", {value: "vault"}, "to the vault"));
  give.append(el("div", {class: "row"}, bs, " ", rs, " item level ", il, " +", pl, " ", gw2, " ",
    el("button", {class: "primary", onclick: () => plAct("give_item", {base: bs.value, rarity: rs.value, ilvl: +il.value, plus: +pl.value, where: gw2.value},
      `Give a ${rs.value} ${bs.options[bs.selectedIndex].text}: why?`)}, "Give")));
  give.append(el("div", {class: "small"}, "A new roll of that item (its stats are random, like a drop). To return the exact item they lost, use Give back in the log below."));
  v.append(give);

  // --- corpse
  if (s.corpse && Object.keys(s.corpse).length) {
    const c = s.corpse;
    const cs = plSet("Corpse in the tower");
    const n = Object.keys(c.equipment || {}).length + (c.bag || []).length;
    cs.append(el("div", {}, `On floor ${c.floor}: ${n} items, ${c.gold || 0} gold, ${Object.values(c.jewels || {}).reduce((a, b) => a + b, 0)} jewels, ${c.potions || 0} potions.`));
    const list = el("div", {class: "small"});
    for (const it of [...Object.values(c.equipment || {}), ...(c.bag || [])]) list.append(plItemName(it), " · ");
    cs.append(list);
    cs.append(el("button", {onclick: () => plAct("corpse", {}, "Give them their corpse (as if they recovered it): why?")}, "Give them their corpse"));
    v.append(cs);
  }

  v.append(plLogSet(plData.log, false));
}

/** The support log (one player's, or everyone's). Items taken away can be given back. */
function plLogSet(log, everyone) {
  const f = plSet(everyone ? "Support log (everyone)" : "Support log");
  if (!log.length) {
    f.append(el("p", {class: "small"}, "Nothing yet."));
    return f;
  }
  const t = el("table", {class: "grid"});
  t.append(el("tr", {}, ...["when", "by", ...(everyone ? ["player"] : []), "what", "why", ""].map((h) => el("th", {}, h))));
  for (const e of log) {
    const d = typeof e.detail === "object" ? e.detail : {result: String(e.detail)};
    let back = "";
    if (!everyone && e.action === "remove_item" && d.item) {
      back = el("button", {title: "Return this exact item",
        onclick: () => plAct("give_back", {item: d.item, where: "bag", log: e.id}, `Give back ${d.item.name}: why?`)}, "Give back");
    }
    t.append(el("tr", {},
      el("td", {class: "small"}, plWhen(e.at)),
      el("td", {}, e.by),
      ...(everyone ? [el("td", {}, el("a", {href: "#players/" + e.account, onclick: (ev) => { ev.preventDefault(); plOpen(e.account).catch((x) => status(x.message, true)); }}, e.username || "#" + e.account))] : []),
      el("td", {}, el("b", {}, e.action), " ", el("span", {class: "small"}, d.result || ""), d.item ? el("div", {}, plItemName(d.item)) : ""),
      el("td", {class: "small"}, d.reason || ""),
      el("td", {}, back)));
  }
  f.append(t);
  return f;
}

async function plShowAllLog() {
  const r = await api("support-log");
  plId = null;
  history.replaceState(null, "", "#players");
  plDrawList();
  const v = $("pView");
  v.innerHTML = "";
  v.append(plLogSet(r.log, true));
}
