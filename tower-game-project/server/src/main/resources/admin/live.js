// Tower Studio, Live tab: the running server. Who is online and where, the climbs running, the game loop's
// tick time (vs its budget), what happens each second (swings, near misses, refused swings, step corrections,
// logins, saves), and the latest warnings and errors. Read-only; asks the server every 2 seconds.
"use strict";

const LV_BLUE = "#338ced", LV_ORANGE = "#e76624";   // categorical slots 1 and 2 (dark), validated on #15120f
const LV_GRID = "#2a231c", LV_AXIS = "#9d8a70", LV_BUDGET = "#6b5e4e";
let lvSamples = [];       // the last ten minutes, a sample a second
let lvLast = null;        // the last answer
let lvTimer = 0;
let lvHover = false;      // no redraw while the mouse reads a chart (it would drop the tooltip)

studioTabs.live = {show: () => lvStart()};

function lvStart() {
  history.replaceState(null, "", "#live");
  lvPoll();
}

function lvVisible() {
  return !$("tab-live").hidden;
}

async function lvPoll() {
  clearTimeout(lvTimer);
  if (!lvVisible()) return;
  try {
    const since = lvSamples.length ? lvSamples[lvSamples.length - 1].t : 0;
    const r = await api("live?since=" + since);
    if (lvLast && r.start !== lvLast.start) lvSamples = [];   // the server restarted
    lvSamples.push(...r.samples);
    if (lvSamples.length > 600) lvSamples = lvSamples.slice(-600);
    lvLast = r;
    if (!lvHover) lvDraw();
  } catch (e) { status(e.message, true); }
  if ($("lvAuto").checked) lvTimer = setTimeout(lvPoll, 2000);
}

$("lvAuto").onchange = () => { if ($("lvAuto").checked) lvPoll(); };

function lvDur(ms) {
  const s = Math.floor(ms / 1000);
  if (s < 3600) return `${Math.floor(s / 60)} min`;
  if (s < 86400) return `${Math.floor(s / 3600)} h ${Math.floor(s % 3600 / 60)} min`;
  return `${Math.floor(s / 86400)} days ${Math.floor(s % 86400 / 3600)} h`;
}

/** Sum of a counter over the last n samples. */
function lvSum(key, n = 60) {
  let t = 0;
  for (const s of lvSamples.slice(-n)) t += s.c[key] || 0;
  return t;
}

function lvTile(k, v, sub, cls = "", title = "") {
  return el("div", {class: "lv-tile " + cls, title}, el("div", {class: "v"}, String(v)), el("div", {class: "k"}, k), sub ? el("div", {class: "s"}, sub) : "");
}

function lvDraw() {
  const r = lvLast, g = r.gauges;
  $("lvGauges").textContent = `up ${lvDur(r.now - r.start)} · ${r.tickRate} ticks/s · ${g.connections ?? "?"} connections · `
    + `memory ${g.memoryMb}/${g.memoryMaxMb} MB · ${g.threads} threads · ${g.cpus} CPUs`;
  const m = $("lvMain");
  const scroll = m.scrollTop;
  m.innerHTML = "";

  // --- the headline numbers (the last minute)
  const last60 = lvSamples.slice(-60);
  const avg = last60.length ? last60.reduce((a, s) => a + s.avg, 0) / last60.length : 0;
  const max = last60.reduce((a, s) => Math.max(a, s.max), 0);
  const slow = last60.filter((s) => s.max > r.budgetMs).length;
  const swings = lvSum("swing"), near = lvSum("swing.near_miss");
  const tiles = el("div", {class: "lv-tiles"},
    lvTile("online", r.players.length, `${r.zones.filter((z) => z.floor).length} climbs running`),
    lvTile("tick avg (1 min)", avg.toFixed(2) + " ms", `budget ${r.budgetMs} ms`),
    lvTile("tick max (1 min)", max.toFixed(1) + " ms", slow ? `⚠ over budget in ${slow} s` : "✓ always in budget",
      max > r.budgetMs ? "bad" : max > r.budgetMs / 2 ? "warn" : "", "The slowest tick: over the budget, the world stutters for everyone"),
    lvTile("swings / min", swings, swings ? `${Math.round(100 * lvSum("swing.hit") / swings)}% hit` : ""),
    lvTile("near misses / min", near, swings ? `${Math.round(100 * near / swings)}% of swings` : "",
      swings > 20 && near / swings > 0.25 ? "warn" : "", "Swings that hit nothing while a monster was in reach + 1.5 m: lag or aim? (TOWER_DEBUG=1 logs each)"),
    lvTile("refused swings / min", lvSum("swing.refused"), "too early (cooldown)", "", "A client swinging faster than its weapon allows: lag bursts, or a cheat"),
    lvTile("step corrections / min", lvSum("step.corrected"), "moves too far / blocked", "", "The server put a hero back: lag, or a speed cheat"),
    lvTile("kills / min", lvSum("kill"), `${lvSum("hero.death")} heroes died`),
    lvTile("logins / min", lvSum("login"), `${lvSum("login.failed")} wrong passwords`),
    lvTile("saves / min", lvSum("save"), lvSum("save.failed") ? `⚠ ${lvSum("save.failed")} failed` : "", lvSum("save.failed") ? "bad" : ""),
    lvTile("errors / warnings", `${lvSum("error", 600)} / ${lvSum("warn", 600)}`, "last 10 min", lvSum("error", 600) ? "bad" : ""));
  m.append(tiles);

  // --- charts
  const times = lvSamples.map((s) => s.t);
  m.append(lvChart("Tick time (ms), each second", times, [
    {name: "slowest tick", color: LV_ORANGE, values: lvSamples.map((s) => s.max)},
    {name: "average tick", color: LV_BLUE, values: lvSamples.map((s) => s.avg)},
  ], {budget: r.budgetMs, unit: "ms"}));
  m.append(lvChart("Players online", times, [{name: "online", color: LV_BLUE, values: lvSamples.map((s) => s.online)}], {unit: "", integer: true}));
  m.append(lvChart("Swings each second", times, [
    {name: "swings", color: LV_BLUE, values: lvSamples.map((s) => s.c.swing || 0)},
    {name: "near misses", color: LV_ORANGE, values: lvSamples.map((s) => s.c["swing.near_miss"] || 0)},
  ], {unit: "", integer: true}));

  // --- the table view (the same numbers as the charts)
  const tv = el("details", {}, el("summary", {}, "The last 60 seconds as a table"));
  const t = el("table", {class: "grid"});
  t.append(el("tr", {}, ...["time", "tick avg ms", "tick max ms", "online", "swings", "near misses", "refused", "corrections", "kills"].map((h) => el("th", {}, h))));
  for (const s of last60.slice().reverse()) {
    t.append(el("tr", {}, el("td", {}, new Date(s.t).toLocaleTimeString()), el("td", {}, s.avg.toFixed(2)), el("td", {}, s.max.toFixed(2)),
      el("td", {}, String(s.online)), ...["swing", "swing.near_miss", "swing.refused", "step.corrected", "kill"].map((k) => el("td", {}, String(s.c[k] || 0)))));
  }
  tv.append(t);
  m.append(tv);
  const tot = el("details", {}, el("summary", {}, "Totals since the server started"));
  tot.append(el("table", {class: "grid"}, ...Object.entries(r.totals).map(([k, v]) => el("tr", {}, el("td", {}, k), el("td", {}, String(v))))));
  m.append(tot);
  m.scrollTop = scroll;

  // --- side: who, where, what went wrong
  const side = $("lvSide");
  side.innerHTML = "";
  side.append(el("h3", {}, `Online (${r.players.length})`));
  if (!r.players.length) side.append(el("p", {class: "hint"}, "Nobody."));
  else {
    const pt = el("table", {}, el("tr", {}, ...["player", "where", "HP", "lv", "heard"].map((h) => el("th", {}, h))));
    for (const p of r.players.sort((a, b) => a.name.localeCompare(b.name))) {
      pt.append(el("tr", {},
        el("td", {}, el("a", {href: "#players/" + p.id, onclick: (e) => { e.preventDefault(); showTab("players", String(p.id)); }}, p.name)),
        el("td", {}, p.floor ? `floor ${p.floor}` : p.zone), el("td", {}, `${p.hp}/${p.maxHp}`), el("td", {}, String(p.level)),
        el("td", {class: p.idleMs > 5000 ? "lv-WARN" : ""}, (p.idleMs / 1000).toFixed(1) + " s")));
    }
    side.append(pt);
  }
  side.append(el("h3", {}, "Zones"));
  const zt = el("table", {}, el("tr", {}, ...["zone", "heroes", "monsters left", "loot on the ground"].map((h) => el("th", {}, h))));
  for (const z of r.zones) {
    zt.append(el("tr", {}, el("td", {}, z.floor ? `floor ${z.floor}` : z.id), el("td", {}, z.heroes.join(", ") || "—"),
      el("td", {}, z.floor ? String(z.monsters) : ""), el("td", {}, z.floor ? String(z.drops) : "")));
  }
  side.append(zt);
  side.append(el("h3", {}, "Warnings and errors"));
  if (!r.lines.length) side.append(el("p", {class: "hint"}, "None since the server started. ✓"));
  else {
    const lt = el("table");
    for (const l of r.lines.slice().reverse().slice(0, 50)) {
      lt.append(el("tr", {}, el("td", {class: "small"}, new Date(l.t).toLocaleTimeString()),
        el("td", {class: "lv-" + l.level}, (l.level === "ERROR" ? "✖ " : "⚠ ") + l.level), el("td", {}, `[${l.tag}] ${l.msg}`)));
    }
    side.append(lt);
  }
}

/** A line chart: thin 2 px lines, recessive grid, one y axis from 0, a crosshair with a tooltip. */
function lvChart(title, times, series, opts) {
  const box = el("div", {class: "lv-chart"}, el("h4", {}, title));
  if (series.length > 1) {
    box.append(el("div", {class: "lv-legend"}, ...series.map((s) => el("span", {}, el("i", {style: `background:${s.color}`}), s.name)),
      opts.budget ? el("span", {}, el("i", {style: `background:${LV_BUDGET}`}), `budget (${opts.budget} ms)`) : ""));
  }
  const W = 900, H = 150, L = 38, R = 82, T = 8, B = 20;
  const NS = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(NS, "svg");
  svg.setAttribute("viewBox", `0 0 ${W} ${H}`);
  const mk = (tag, a) => {
    const e = document.createElementNS(NS, tag);
    for (const [k, v] of Object.entries(a)) e.setAttribute(k, v);
    svg.append(e);
    return e;
  };
  const n = times.length;
  let top = Math.max(opts.budget ? opts.budget * 1.1 : 0, ...series.flatMap((s) => s.values), opts.integer ? 2 : 0.5);
  const step = lvNiceStep(top / 4, opts.integer);
  top = Math.ceil(top / step) * step;
  const x = (i) => L + (n <= 1 ? 0 : (i / (n - 1)) * (W - L - R));
  const y = (v) => T + (1 - v / top) * (H - T - B);
  for (let v = 0; v <= top + 1e-9; v += step) {
    mk("line", {x1: L, x2: W - R, y1: y(v), y2: y(v), stroke: LV_GRID, "stroke-width": 1});
    const tx = mk("text", {x: L - 5, y: y(v) + 4, fill: LV_AXIS, "font-size": 11, "text-anchor": "end"});
    tx.textContent = opts.integer ? String(Math.round(v)) : String(+v.toFixed(2));
  }
  if (n > 1) {
    for (const [i, label] of [[0, times[0]], [n - 1, times[n - 1]]]) {
      const tx = mk("text", {x: x(i), y: H - 5, fill: LV_AXIS, "font-size": 11, "text-anchor": i ? "end" : "start"});
      tx.textContent = new Date(label).toLocaleTimeString();
    }
  }
  if (opts.budget) {
    mk("line", {x1: L, x2: W - R, y1: y(opts.budget), y2: y(opts.budget), stroke: LV_BUDGET, "stroke-width": 1.5, "stroke-dasharray": "5 4"});
  }
  for (const s of series) {
    if (n < 1) continue;
    mk("path", {d: s.values.map((v, i) => `${i ? "L" : "M"}${x(i).toFixed(1)},${y(v).toFixed(1)}`).join(""),
      fill: "none", stroke: s.color, "stroke-width": 2, "stroke-linejoin": "round"});
    const lt = mk("text", {x: x(n - 1) + 6, y: y(s.values[n - 1]) + 4, fill: "#ddd2c2", "font-size": 11});
    lt.textContent = series.length > 1 ? s.name : "";   // direct labels at the ends (text in text ink, not series color)
  }
  if (series.length > 1 && n > 0) {   // keep the end labels apart
    const ends = [...svg.querySelectorAll("text")].slice(-series.length).sort((a, b) => +a.getAttribute("y") - +b.getAttribute("y"));
    for (let i = 1; i < ends.length; i++) {
      const prev = +ends[i - 1].getAttribute("y");
      if (+ends[i].getAttribute("y") - prev < 12) ends[i].setAttribute("y", prev + 12);
    }
  }
  if (!n) {
    const tx = mk("text", {x: W / 2, y: H / 2, fill: LV_AXIS, "font-size": 12, "text-anchor": "middle"});
    tx.textContent = "Waiting for the first second…";
  }
  // crosshair + tooltip
  const cross = mk("line", {y1: T, y2: H - B, stroke: "#8a7a64", "stroke-width": 1, visibility: "hidden"});
  const dots = series.map((s) => mk("circle", {r: 4, fill: s.color, stroke: "#1a1611", "stroke-width": 2, visibility: "hidden"}));
  const tip = el("div", {class: "lv-tip", style: "display:none"});
  svg.addEventListener("mousemove", (ev) => {
    lvHover = true;
    if (n < 1) return;
    const rect = svg.getBoundingClientRect();
    const px = (ev.clientX - rect.left) / rect.width * W;
    const i = Math.max(0, Math.min(n - 1, Math.round((px - L) / (W - L - R) * (n - 1))));
    cross.setAttribute("x1", x(i));
    cross.setAttribute("x2", x(i));
    cross.setAttribute("visibility", "visible");
    series.forEach((s, k) => {
      dots[k].setAttribute("cx", x(i));
      dots[k].setAttribute("cy", y(s.values[i]));
      dots[k].setAttribute("visibility", "visible");
    });
    tip.innerHTML = "";
    tip.append(el("div", {}, new Date(times[i]).toLocaleTimeString()));
    for (const s of series) {
      tip.append(el("div", {}, el("span", {style: `display:inline-block;width:8px;height:8px;border-radius:50%;background:${s.color};margin-right:5px`}),
        `${s.name}: ${opts.integer ? s.values[i] : s.values[i].toFixed(2)}${opts.unit ? " " + opts.unit : ""}`));
    }
    tip.style.display = "block";
    const left = (x(i) / W) * rect.width + 14;
    tip.style.left = Math.min(left, rect.width - 170) + "px";
    tip.style.top = "26px";
  });
  svg.addEventListener("mouseleave", () => {
    lvHover = false;
    cross.setAttribute("visibility", "hidden");
    dots.forEach((d) => d.setAttribute("visibility", "hidden"));
    tip.style.display = "none";
  });
  box.append(svg, tip);
  return box;
}

function lvNiceStep(raw, integer) {
  const p = Math.pow(10, Math.floor(Math.log10(Math.max(raw, 1e-6))));
  const f = raw / p;
  let s = (f <= 1 ? 1 : f <= 2 ? 2 : f <= 5 ? 5 : 10) * p;
  if (integer) s = Math.max(1, Math.round(s));
  return s;
}

routeFromHash();
