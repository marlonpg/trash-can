// Tower Studio UI kit: dialogs (instead of the browser's prompt/confirm) and toasts (instead of a status line).
//   await uiConfirm("Delete it?", {ok: "Delete", danger: true})            -> true / false
//   await uiDialog({title, text, fields: [...], ok, validate})              -> {field: value} / null
//   status("Saved.")  status("Nope", true)                                 -> a toast
// Fields: {id, label, type: text|textarea|number|password|select|cards, value, placeholder, options, hint,
//          required, pattern (RegExp), patternMsg, min, max, rows, autofocus}
"use strict";

const uiRoot = el("div", {id: "uiRoot"});
const uiToasts = el("div", {id: "uiToasts", role: "status", "aria-live": "polite"});
document.body.append(uiRoot, uiToasts);

/** A toast (replaces the old status line). Errors stay longer; an empty message clears nothing. */
function status(msg, err = false) {
  if (!msg) return;
  const t = el("div", {class: "toast" + (err ? " err" : "")}, el("span", {class: "ic"}, err ? "!" : "✓"), el("span", {}, String(msg)));
  const close = () => { t.classList.add("out"); setTimeout(() => t.remove(), 250); };
  t.append(el("button", {class: "x", title: "Close", onclick: close}, "×"));
  uiToasts.append(t);
  while (uiToasts.children.length > 4) uiToasts.firstChild.remove();
  setTimeout(close, err ? 9000 : 4500);
}

function uiField(f) {
  let input;
  const type = f.type || "text";
  if (type === "textarea") {
    input = el("textarea", {rows: f.rows || 4, placeholder: f.placeholder || ""});
    input.value = f.value ?? "";
  } else if (type === "select") {
    input = el("select", {}, ...(f.options || []).map((o) => typeof o === "string" ? el("option", {value: o}, o) : el("option", {value: o.value}, o.label)));
    if (f.value !== undefined) input.value = f.value;
  } else if (type === "cards") {
    input = el("div", {class: "cards", role: "radiogroup"});
    input.value = f.value ?? (f.options[0] && f.options[0].value);
    for (const o of f.options) {
      const c = el("button", {type: "button", class: "card" + (o.value === input.value ? " on" : ""), role: "radio", title: o.desc || ""},
        o.icon ? el("span", {class: "card-ic"}, o.icon) : "", el("span", {class: "card-l"}, o.label), o.desc ? el("small", {}, o.desc) : "");
      c.onclick = () => {
        input.value = o.value;
        input.querySelectorAll(".card").forEach((x) => x.classList.toggle("on", x === c));
        input.dispatchEvent(new Event("input"));
      };
      input.append(c);
    }
  } else if (type === "checkbox") {
    input = el("input", {type: "checkbox"});
    input.checked = !!f.value;
    input.dataset.field = f.id;
    const err = el("div", {class: "f-err"});
    return {f, input, err, wrap: el("label", {class: "field check"}, input, el("span", {}, f.label), f.hint ? el("span", {class: "f-hint"}, f.hint) : "")};
  } else {
    input = el("input", {type, placeholder: f.placeholder || "", autocomplete: type === "password" ? "new-password" : "off"});
    if (f.min !== undefined) input.min = f.min;
    if (f.max !== undefined) input.max = f.max;
    input.value = f.value ?? "";
  }
  input.dataset.field = f.id;
  const err = el("div", {class: "f-err"});
  const wrap = el("label", {class: "field"}, f.label ? el("span", {class: "f-label"}, f.label) : "", input, f.hint ? el("span", {class: "f-hint"}, f.hint) : "", err);
  return {f, input, err, wrap};
}

/** A dialog. Resolves with the fields' values ({} when there are none), or null when cancelled. */
function uiDialog(o) {
  return new Promise((resolve) => {
    const fields = (o.fields || []).map(uiField);
    const okBtn = el("button", {class: o.danger ? "danger solid" : "primary"}, o.ok || "OK");
    const cancelBtn = el("button", {class: "ghost"}, o.cancel || "Cancel");
    const box = el("div", {class: "dialog" + (o.wide ? " wide" : ""), role: "dialog", "aria-modal": "true"},
      el("div", {class: "d-head"}, el("h2", {}, o.title || ""), el("button", {class: "x", title: "Close (Esc)", onclick: () => done(null)}, "×")));
    const body = el("div", {class: "d-body"});
    if (o.text) body.append(el("p", {class: "d-text"}, o.text));
    if (o.node) body.append(o.node);
    for (const x of fields) body.append(x.wrap);
    const formErr = el("div", {class: "f-err d-err"});
    body.append(formErr);
    box.append(body, el("div", {class: "d-foot"}, o.cancel === false ? "" : cancelBtn, okBtn));
    const back = el("div", {class: "backdrop"}, box);
    uiRoot.append(back);
    requestAnimationFrame(() => back.classList.add("in"));
    const prevFocus = document.activeElement;

    const values = () => Object.fromEntries(fields.map((x) => [x.f.id, x.f.type === "checkbox" ? x.input.checked : x.f.type === "number" ? (x.input.value === "" ? null : +x.input.value)
      : typeof x.input.value === "string" ? x.input.value.trim() : x.input.value]));
    const check = () => {
      let ok = true;
      for (const x of fields) {
        const v = x.input.value;
        let m = "";
        if (x.f.required && (v === "" || v == null)) m = "Required.";
        else if (x.f.pattern && v && !x.f.pattern.test(v)) m = x.f.patternMsg || "Not valid.";
        else if (x.f.check) m = x.f.check(typeof v === "string" ? v.trim() : v) || "";
        x.err.textContent = m;
        x.wrap.classList.toggle("bad", !!m);
        if (m) ok = false;
      }
      const g = ok && o.validate ? o.validate(values()) : "";
      formErr.textContent = g || "";
      return ok && !g;
    };
    for (const x of fields) x.input.addEventListener("input", () => { if (x.wrap.classList.contains("bad")) check(); });

    function done(v) {
      back.classList.remove("in");
      document.removeEventListener("keydown", key, true);
      setTimeout(() => back.remove(), 180);
      if (prevFocus && prevFocus.focus) prevFocus.focus();
      resolve(v);
    }
    function key(e) {
      if (e.key === "Escape") { e.preventDefault(); e.stopPropagation(); done(null); }
      else if (e.key === "Enter" && !(e.target.tagName === "TEXTAREA" && !e.ctrlKey && !e.metaKey) && e.target.tagName !== "BUTTON") {
        e.preventDefault(); e.stopPropagation(); okBtn.click();
      } else if (e.key === "Tab") {   // keep the focus inside the dialog
        const f = [...box.querySelectorAll("button, input, select, textarea")].filter((n) => !n.disabled);
        if (!f.length) return;
        if (e.shiftKey && document.activeElement === f[0]) { e.preventDefault(); f[f.length - 1].focus(); }
        else if (!e.shiftKey && document.activeElement === f[f.length - 1]) { e.preventDefault(); f[0].focus(); }
      }
    }
    document.addEventListener("keydown", key, true);
    okBtn.onclick = () => { if (check()) done(values()); };
    cancelBtn.onclick = () => done(null);
    back.addEventListener("mousedown", (e) => { if (e.target === back) done(null); });
    setTimeout(() => {
      if (o.onOpen) o.onOpen(Object.fromEntries(fields.map((x) => [x.f.id, x.input])), box);
      const first = fields.find((x) => x.f.autofocus) || fields.find((x) => !["cards", "checkbox"].includes(x.f.type));
      (first ? first.input : okBtn).focus();
      if (first && first.input.select && first.f.type !== "select") first.input.select();
    }, 30);
  });
}

/** Yes or no. */
async function uiConfirm(text, o = {}) {
  const r = await uiDialog({title: o.title || "Are you sure?", text, ok: o.ok || "OK", cancel: o.cancel || "Cancel", danger: o.danger});
  return r !== null;
}

/** One value (or null). */
async function uiAsk(title, field, o = {}) {
  const r = await uiDialog({title, text: o.text, ok: o.ok || "OK", fields: [{id: "v", ...field}]});
  return r === null ? null : r.v;
}
