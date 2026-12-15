// Tower backoffice UI: plain JS, no build step.
const $ = (sel, el = document) => el.querySelector(sel);
const api = async (method, url, body, raw) => {
  const opt = { method, headers: {} };
  if (raw) { opt.body = raw; opt.headers["Content-Type"] = "image/png"; }
  else if (body !== undefined) { opt.body = JSON.stringify(body); opt.headers["Content-Type"] = "application/json"; }
  const r = await fetch(url, opt);
  const data = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(data.error || r.statusText);
  return data;
};
const esc = (s) => String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

let META = null, ITEMS = [], SEL = null, JOB_SEL = null, POLL = null;
const STEPS = ["idea", "concept", "modeled", "published"];

async function boot() {
  META = await api("GET", "/api/meta");
  $("#tools").innerHTML = Object.entries(META.tools)
    .map(([k, v]) => `<span class="tool ${v ? "on" : "off"}" title="${v ? "found" : "not found"}">${k}</span>`).join("");
  for (const [id, s] of Object.entries(META.slots)) $("#f-slot").insertAdjacentHTML("beforeend", `<option value="${id}">${esc(s.name)}</option>`);
  for (const s of META.statuses) $("#f-status").insertAdjacentHTML("beforeend", `<option>${s}</option>`);
  for (const el of ["#search", "#f-slot", "#f-status"]) $(el).addEventListener("input", renderList);
  $("#new").onclick = () => { location.hash = ""; SEL = null; renderDetail(null); renderList(); };
  $("#smoke").onclick = runSmoke;
  $("#smoke").disabled = !META.tools.godot;
  await loadItems();
  const id = decodeURIComponent(location.hash.replace(/^#/, ""));
  if (id && ITEMS.some((i) => i.id === id)) select(id);
  window.addEventListener("hashchange", () => {
    const h = decodeURIComponent(location.hash.replace(/^#/, ""));
    if (h && h !== SEL) select(h);
  });
}

async function loadItems() { ITEMS = await api("GET", "/api/items"); renderList(); }

function iconUrl(it) { return it.files.icon ? `/game/icons/items/${it.model}.png?v=${it.files.icon}` : ""; }

function badge(it) {
  if (it.out_of_date) return `<span class="badge stale" title="changed since it was published">changed</span>`;
  return `<span class="badge ${it.status}">${it.status}</span>`;
}

function renderList() {
  const q = $("#search").value.toLowerCase(), slot = $("#f-slot").value, st = $("#f-status").value;
  const rows = ITEMS.filter((i) => (!q || i.name.toLowerCase().includes(q) || i.id.includes(q))
    && (!slot || i.slot === slot) && (!st || i.status === st));
  $("#list").innerHTML = rows.map((it) => `
    <li data-id="${it.id}" class="${it.id === SEL ? "sel" : ""}">
      ${it.files.icon ? `<img src="${iconUrl(it)}" alt="">` : `<div class="noicon"></div>`}
      <div class="name"><b>${esc(it.name)}</b><small>${esc(META.slots[it.slot]?.name || it.slot)} · ${it.id}</small></div>
      ${badge(it)}
    </li>`).join("") || `<li class="empty">nothing</li>`;
  for (const li of $("#list").querySelectorAll("li[data-id]")) li.onclick = () => { location.hash = li.dataset.id; select(li.dataset.id); };
}

async function select(id) {
  SEL = id; JOB_SEL = null;
  renderList();
  const it = await api("GET", `/api/items/${id}`);
  renderDetail(it);
}

function renderDetail(it) {
  const root = $("#detail");
  root.innerHTML = "";
  root.append($("#tpl-detail").content.cloneNode(true));
  const form = $("form", root);
  const isNew = !it;
  for (const [id, s] of Object.entries(META.slots)) form.slot.insertAdjacentHTML("beforeend", `<option value="${id}">${esc(s.name)}</option>`);
  for (const [id, s] of Object.entries(META.sets)) form.set_id.insertAdjacentHTML("beforeend", `<option value="${id}" style="color:${s.color}">${esc(s.name)}</option>`);
  for (const s of META.statuses) form.status.insertAdjacentHTML("beforeend", `<option>${s}</option>`);
  const v = it || { id: "", model: "", name: "", slot: "weapon", status: "idea", damage: 1.0 };
  for (const k of ["id", "model", "name", "slot", "damage", "armor", "min_level", "status", "desc", "art_brief", "notes"]) form[k].value = v[k] ?? "";
  form.set_id.value = v.set_id || "";
  form.id.readOnly = !isNew;
  form.status.disabled = isNew;
  const slotChanged = () => {
    const s = form.slot.value, jewel = META.slots[s]?.jewelry;
    $(".stat-damage", form).style.display = s === "weapon" ? "" : "none";
    $(".stat-armor", form).style.display = s !== "weapon" && !jewel ? "" : "none";
    form.set_id.disabled = s === "weapon" || jewel;
  };
  form.slot.onchange = slotChanged; slotChanged();
  if (isNew) form.id.oninput = () => { form.model.value = form.id.value; };

  $(".title", root).textContent = isNew ? "New item" : it.name;
  $(".sub", root).textContent = isNew ? "Fill in the details and save; then make its art." :
    `${META.slots[it.slot]?.name} · id ${it.id} · model ${it.model}${it.in_game ? " · in the game" : ""}${it.out_of_date ? " (changed since publishing)" : ""}`;
  if (it?.files.icon) $(".icon", root).src = iconUrl(it); else $(".icon", root).style.visibility = "hidden";
  const at = it ? STEPS.indexOf(it.status) : 0;
  $(".pipeline", root).innerHTML = STEPS.map((s, i) => `<span class="${i < at ? "done" : i === at ? "now" : ""}">${s}</span>`).join("→");

  form.onsubmit = async (e) => {
    e.preventDefault();
    const data = Object.fromEntries(new FormData(form));
    if (form.set_id.disabled) data.set_id = "";
    if (form.slot.value !== "weapon") data.damage = "";
    if (form.slot.value === "weapon" || META.slots[form.slot.value]?.jewelry) data.armor = "";
    if (!isNew) delete data.id;
    const msg = $(".msg", form);
    try {
      const saved = isNew ? await api("POST", "/api/items", { ...data, id: form.id.value }) : await api("PUT", `/api/items/${it.id}`, data);
      await loadItems();
      location.hash = saved.id;
      await select(saved.id);
      $(".msg", $("#detail form")).className = "msg ok";
      $(".msg", $("#detail form")).textContent = "saved";
    } catch (err) { msg.className = "msg err"; msg.textContent = err.message; }
  };
  $(".delete", form).disabled = isNew || it.in_game;
  $(".delete", form).title = it?.in_game ? "remove it from the game first" : "";
  $(".delete", form).onclick = async () => {
    if (!confirm(`Delete ${it.name}? Its art files stay on disk.`)) return;
    try { await api("DELETE", `/api/items/${it.id}`); location.hash = ""; SEL = null; await loadItems(); renderDetail(null); }
    catch (err) { alert(err.message); }
  };

  const art = $(".art", root);
  if (isNew) {
    art.querySelectorAll("button, input").forEach((b) => (b.disabled = true));
    $(".jobs", root).style.display = "none";
    $(".json", root).style.display = "none";
    return;
  }
  $(".json pre", root).textContent = JSON.stringify(it.game_entry, null, 1);
  const shot = (sel, url, cls) => { if (url) $(sel, art).innerHTML = `<img src="${url}" alt="" class="${cls || ""}">`; };
  shot(".concept", it.files.concept && `/media/${it.id}/concept.png?v=${it.files.concept}`);
  shot(".pv-game", it.files.preview_game && `/media/${it.id}/preview_game.png?v=${it.files.preview_game}`);
  shot(".pv-front", it.files.preview_front && `/media/${it.id}/preview_front.png?v=${it.files.preview_front}`);
  if (it.files.glb) {
    $(".viewer", art).innerHTML = `<model-viewer src="/game/models/items/${it.model}.glb?v=${it.files.glb}" camera-controls auto-rotate
      exposure="1.1" shadow-intensity="0.6" environment-image="neutral" alt="${esc(it.name)}"></model-viewer>`;
  }
  const fb = () => $(".feedback", art).value;
  $(".gen-concept", art).disabled = !(META.tools.claude && META.tools.libresprite);
  $(".gen-model", art).disabled = !(META.tools.claude && META.tools.blender);
  $(".gen-preview", art).disabled = !(META.tools.blender && it.files.glb);
  $(".gen-concept", art).onclick = () => startJob(it, "concept", fb());
  $(".gen-model", art).onclick = () => startJob(it, "model", fb());
  $(".gen-preview", art).onclick = () => startJob(it, "preview", "");
  $(".upload", art).onchange = async (e) => {
    const f = e.target.files[0];
    if (!f) return;
    try { await api("POST", `/api/items/${it.id}/concept-upload`, undefined, await f.arrayBuffer()); await loadItems(); select(it.id); }
    catch (err) { alert(err.message); }
  };
  $(".problems", art).innerHTML = it.problems.length && !it.in_game
    ? `Before it can go into the game:<ul>${it.problems.map((p) => `<li>${esc(p)}</li>`).join("")}</ul>` : "";
  const pub = $(".publish", art);
  pub.textContent = it.in_game ? (it.out_of_date ? "Update in game" : "In the game ✓") : "Publish to game";
  pub.disabled = it.problems.length > 0 || (it.in_game && !it.out_of_date);
  pub.onclick = async () => {
    try { await api("POST", `/api/items/${it.id}/publish`); await loadItems(); select(it.id); }
    catch (err) { alert(err.message); }
  };
  const unpub = $(".unpublish", art);
  unpub.disabled = !it.in_game;
  unpub.onclick = async () => {
    if (!confirm(`Remove ${it.name} from the game? It stops dropping and selling; saves holding one keep a nameless item.`)) return;
    try { await api("POST", `/api/items/${it.id}/unpublish`); await loadItems(); select(it.id); }
    catch (err) { alert(err.message); }
  };
  refreshJobs(it.id);
}

async function startJob(it, kind, notes) {
  try {
    const r = await api("POST", `/api/items/${it.id}/${kind}`, { notes });
    JOB_SEL = r.job;
    refreshJobs(it.id);
  } catch (err) { alert(err.message); }
}

const fmtTime = (t) => (t ? new Date(t * 1000).toLocaleString() : "");
const dur = (j) => (j.started ? `${Math.round(((j.ended || Date.now() / 1000) - j.started))} s` : "");

async function refreshJobs(itemId) {
  clearTimeout(POLL);
  if (SEL !== itemId) return;
  const list = await api("GET", `/api/jobs?item=${itemId}`);
  const ul = $("#detail .job-list");
  if (!ul) return;
  if (JOB_SEL === null && list.length) JOB_SEL = list[0].id;
  ul.innerHTML = list.map((j) => `
    <li data-id="${j.id}" class="${j.id === JOB_SEL ? "sel" : ""}">
      <span class="st ${j.status}">${j.status}</span><b>${j.kind}</b>
      <span class="sum">${esc(j.summary || j.notes || "")}</span>
      <small>${dur(j)}${j.cost ? ` · $${j.cost.toFixed(2)}` : ""} · ${fmtTime(j.created)}</small>
      ${["queued", "running"].includes(j.status) ? `<button class="cancel" data-id="${j.id}">Cancel</button>` : ""}
    </li>`).join("") || `<li class="empty">no jobs yet</li>`;
  for (const li of ul.querySelectorAll("li[data-id]")) li.onclick = () => { JOB_SEL = +li.dataset.id; refreshJobs(itemId); };
  for (const b of ul.querySelectorAll(".cancel")) b.onclick = async (e) => { e.stopPropagation(); await api("POST", `/api/jobs/${b.dataset.id}/cancel`); refreshJobs(itemId); };
  if (JOB_SEL !== null) {
    const { log } = await api("GET", `/api/jobs/${JOB_SEL}/log`);
    const pre = $("#detail .log");
    const atEnd = pre.scrollTop + pre.clientHeight >= pre.scrollHeight - 20;
    pre.textContent = log;
    if (atEnd) pre.scrollTop = pre.scrollHeight;
  }
  const active = list.some((j) => ["queued", "running"].includes(j.status));
  const wasActive = ul.dataset.active === "1";
  ul.dataset.active = active ? "1" : "0";
  if (active) POLL = setTimeout(() => refreshJobs(itemId), 1500);
  else if (wasActive) { await loadItems(); select(itemId); }   // a job just finished: show its results
}

async function runSmoke() {
  const { job } = await api("POST", "/api/jobs/smoke");
  const dlg = document.createElement("dialog");
  dlg.innerHTML = `<h3>Smoke test</h3><pre class="log" style="width:80vw;max-height:65vh"></pre><div class="row"><button>Close</button></div>`;
  document.body.append(dlg);
  $("button", dlg).onclick = () => { dlg.close(); dlg.remove(); };
  dlg.showModal();
  const tick = async () => {
    if (!dlg.open) return;
    const { job: j, log } = await api("GET", `/api/jobs/${job}/log`);
    const pre = $("pre", dlg);
    pre.textContent = `[${j.status}] ${j.summary || ""}\n\n` + log;
    pre.scrollTop = pre.scrollHeight;
    if (["queued", "running"].includes(j.status)) setTimeout(tick, 1500);
  };
  tick();
}

boot().catch((e) => { document.body.insertAdjacentHTML("afterbegin", `<pre style="color:#f66">${esc(e.stack || e)}</pre>`); });
