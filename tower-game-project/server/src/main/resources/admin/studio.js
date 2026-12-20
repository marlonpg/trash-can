// Tower Studio: the tabs (Maps = the map editor in editor.js, Monsters = monsters.js, more to come).
// The address remembers the tab: #3 = floor 3 in Maps, #monsters/ant = the bullet ant.
"use strict";

const studioTabs = {};   // name -> {show(sub)}

function showTab(name, sub) {
  document.querySelectorAll("nav#tabs button[data-tab]").forEach((b) => b.classList.toggle("on", b.dataset.tab === name));
  document.querySelectorAll(".page").forEach((p) => p.hidden = p.id !== "tab-" + name);
  status("");
  if (name === "maps") {
    history.replaceState(null, "", "#" + floorN);
    if (meta) reloadMeta().catch((e) => status(e.message, true));
  }
  if (studioTabs[name]) studioTabs[name].show(sub);
}

document.querySelectorAll("nav#tabs button[data-tab]").forEach((b) => b.onclick = () => showTab(b.dataset.tab));

/** Opens the tab in the address (called by the last script, once every tab is registered). */
function routeFromHash() {
  const [tab, sub] = location.hash.slice(1).split("/");
  if (tab && studioTabs[tab]) showTab(tab, sub ? decodeURIComponent(sub) : undefined);
}
