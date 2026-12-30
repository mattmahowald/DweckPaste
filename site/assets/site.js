// The page's demos. Nothing here reads the visitor's clipboard, stores anything or contacts another server.
(() => {
  const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const root = document.documentElement, still = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const mac = /Mac|iP(hone|ad)/.test(navigator.platform), commandOf = e => mac ? e.metaKey : e.ctrlKey;
  const typing = e => e.target.closest?.("input,textarea,[contenteditable]");
  const icon = id => `<svg class="ic" aria-hidden="true"><use href="#i-${id}"/></svg>`;

  // ---- The page, copied or pasted -------------------------------------------------------------
  const keys = $("#keys"), flip = $("#flip"), tip = $("#tip");
  const down = (el, ms = 160) => { el?.classList.add("down"); setTimeout(() => el?.classList.remove("down"), ms); };
  // Pasting bursts out from the V key, where the browser can animate between two states of a page.
  function paste() {
    if (still || !document.startViewTransition || document.hidden) return show(false);
    const b = keys?.lastElementChild.getBoundingClientRect(), near = b && b.bottom > 0 && b.top < innerHeight;
    root.style.setProperty("--x", (near ? b.left + b.width / 2 : innerWidth / 2) + "px");
    root.style.setProperty("--y", (near ? b.top + b.height / 2 : innerHeight / 2) + "px");
    root.classList.add("burst"); root.classList.toggle("fly", !!near);
    const t = document.startViewTransition(() => show(false));
    t.finished.finally(() => root.classList.remove("burst", "fly"));
  }
  function show(raw) {
    const here = $$("main > *").find(s => s.getBoundingClientRect().bottom > 80), was = here?.getBoundingClientRect().top;
    root.classList.remove("intro", "keys-in"); $$("i", keys || root).forEach(k => k.classList.remove("down"));
    root.classList.toggle("raw", raw); root.classList.toggle("pasted", !raw);
    if (flip) { flip.innerHTML = raw ? "<kbd>⌘V</kbd> <span>Paste this page</span>" : "<kbd>⌘Z</kbd> <span>Undo paste</span>"; }
    keys?.setAttribute("aria-label", raw ? "Paste this page" : "Undo the paste, and see this page as it was copied");
    if (tip && matchMedia("(pointer: coarse)").matches) tip.textContent = raw ? "Now tap the keys again" : "Tap the keys to undo the paste";
    else if (tip) tip.innerHTML = raw ? "Now press <kbd>⌘V</kbd>" : "Press <kbd>⌘Z</kbd> to undo the paste";
    if (here && scrollY > 0) scrollTo({ top: scrollY + here.getBoundingClientRect().top - was, behavior: "instant" });   // stay on the same section
  }
  const isRaw = () => root.classList.contains("raw");
  if (flip) { flip.hidden = false; flip.onclick = () => isRaw() ? paste() : show(true); }
  if (keys) keys.onclick = () => isRaw() ? paste() : show(true);
  if (root.classList.contains("intro")) {
    // Timed from when the page appeared, not from when it started loading, so a slow connection still sees all of it.
    const seen = performance.getEntriesByType("paint")[0]?.startTime ?? performance.now();
    const then = (ms, f) => setTimeout(() => { if (root.classList.contains("intro")) f(); }, Math.max(0, seen + ms - performance.now()));
    then(1400, () => root.classList.add("keys-in"));
    then(2000, () => keys.firstElementChild.classList.add("down"));
    then(2280, () => keys.lastElementChild.classList.add("down"));
    then(2420, paste);
  } else show(false);

  // ---- One copy, four apps --------------------------------------------------------------------
  const tabs = $$(".tabs [role=tab]");
  const choose = t => tabs.forEach(b => {
    const on = b === t;
    b.setAttribute("aria-selected", on); b.tabIndex = on ? 0 : -1; $("#" + b.getAttribute("aria-controls")).hidden = !on;
  });
  tabs.forEach((b, i) => {
    b.onclick = () => choose(b);
    b.onkeydown = e => {
      const to = { ArrowRight: i + 1, ArrowLeft: i - 1, Home: 0, End: tabs.length - 1 }[e.key];
      if (to === undefined) return;
      e.preventDefault(); const t = tabs.at(to % tabs.length); choose(t); t.focus();
    };
  });

  // ---- Hold Command, tap V, let go --------------------------------------------------------------
  const demo = $("#list-demo");
  let list = null;
  if (demo) {
    const panel = $(".list", demo), drop = $(".drop", demo), out = $("output", demo), cmd = $("#cmd"), v = $("#vee"), again = $("#again");
    const fresh = panel.innerHTML, START = 1;
    const plan = '<p class="h">Launch plan</p><ul><li><strong>Draft</strong> the brief</li><li>Review with design<ul><li>Icons</li><li>Colors</li></ul></li><li>Book the room</li></ul>';
    const paste = {
      sign: "<p>Best,\nSam Rivera\nOperations · 555 0100</p>", plan, pass: "<p>••••••••••••</p>",
      meet: "<p>The meeting moved to Thursday at 2:30. Same room as last time.</p>",
      link: '<p class="a">https://www.example.com/coast</p>', pic: '<div class="pass" style="width:190px;margin:4px 0"><em>Boarding pass</em><span>Gate<b>14</b></span><span>Seat<b>3C</b></span></div>',
      file: "<p>📄 Budget 2027.xlsx</p>", color: "<p>#2F7F86</p>",
    };
    let at = START, held = false, timer = 0, script = [];
    const rows = () => $$("li", panel);
    const mark = () => rows().forEach((r, i) => r.classList.toggle("on", i === at));
    const name = r => $("span", r).textContent;
    const open = on => { panel.hidden = !on; };
    const hold = on => { held = on; cmd.classList.toggle("down", on); cmd.setAttribute("aria-pressed", on); };
    const step = n => { at = (at + n + rows().length) % rows().length; mark(); out.textContent = name(rows()[at]); };
    const bind = () => rows().forEach((r, i) => { $("button", r).onclick = () => { stop(); at = i; mark(); finish(); }; });
    function finish() {
      clearTimeout(timer); hold(false); open(false);
      const row = rows()[at], kind = row.dataset.k;
      drop.innerHTML = paste[kind];
      out.textContent = kind === "pass" ? "Pasted the password. It’s gone from the list now, because passwords are kept for one paste." : `Pasted: ${name(row)}`;
      if (kind === "pass") { row.remove(); bind(); }
      at = START; mark(); again.hidden = false;
    }
    function press() {
      down(v, 120);
      if (!held) { at = START; finish(); return; }      // a quick press pastes the latest copy, as always
      if (panel.hidden) { at = START; mark(); open(true); out.textContent = name(rows()[at]); } else step(1);
    }
    function cancel() { clearTimeout(timer); hold(false); open(false); out.textContent = "Closed without pasting."; }
    function stop() { script.forEach(clearTimeout); script = []; }
    cmd.onclick = () => { stop(); if (held) { panel.hidden ? hold(false) : finish(); } else { open(false); hold(true); out.textContent = "Holding ⌘. Now press V."; } };
    v.onclick = () => { stop(); press(); };
    again.onclick = () => { stop(); hold(false); panel.innerHTML = fresh; bind(); drop.innerHTML = ""; at = START; mark(); open(true); again.hidden = true; out.textContent = ""; };
    bind(); mark();
    // The real keys, while the demo is on screen. The app waits a moment before showing its list, so quick pastes never flash it.
    list = {
      seen: false, v() {
        stop();
        if (held) { if (panel.hidden) { clearTimeout(timer); at = START + 1; mark(); open(true); down(v, 120); } else press(); return; }
        open(false); hold(true); down(v, 120); at = START; mark(); timer = setTimeout(() => open(true), 200);
      },
      up() { if (held) finish(); }, esc() { if (held) cancel(); },
      arrow(n) { if (held && !panel.hidden) { step(n); return true; } }, leave() { if (held) cancel(); },
    };
    new IntersectionObserver(([e]) => {
      list.seen = e.isIntersecting;
      if (!e.isIntersecting || demo.dataset.played) return;
      demo.dataset.played = 1;
      if (still) return;
      open(false);
      const s = (ms, f) => script.push(setTimeout(f, ms));     // plays once, and any press takes over
      s(500, () => hold(true)); s(900, press); s(1500, press); s(2100, press); s(3000, finish);
      s(3700, () => { out.innerHTML = "Your turn. Hold <kbd>⌘</kbd>, tap <kbd>V</kbd> a few times, then let go."; });
    }, { threshold: .55 }).observe($(".desk", demo));
  }

  addEventListener("keydown", e => {
    if (e.key === "Escape" && list) list.esc();
    if (list && (e.key === "ArrowDown" || e.key === "ArrowUp") && list.arrow(e.key === "ArrowDown" ? 1 : -1)) return e.preventDefault();
    if (!commandOf(e) || e.shiftKey || e.altKey || e.repeat || typing(e)) return;
    const k = e.key.toLowerCase();
    if (k === "v") {
      if (list?.seen) { e.preventDefault(); list.v(); }
      else if (isRaw()) { e.preventDefault(); down(keys); paste(); }
    } else if (k === "z" && !isRaw()) { e.preventDefault(); show(true); }
  });
  addEventListener("keyup", e => { if (e.key === (mac ? "Meta" : "Control")) list?.up(); });
  addEventListener("blur", () => list?.leave());

  // ---- The cards --------------------------------------------------------------------------------
  const cards = $("#card-demo");
  if (cards) {
    const rail = $(".rail", cards), all = $$(".card", rail), find = $("input", cards), say = $("#cards-say"), none = $(".none", rail), hints = $(".hints", cards);
    let picks = [], on = all.find(c => c.classList.contains("on"));
    const shown = () => all.filter(c => !c.parentNode.hidden), label = c => $("b", c).textContent;
    const reveal = c => rail.scrollTo({ left: c.parentNode.offsetLeft - rail.offsetLeft - 60, behavior: still ? "auto" : "smooth" });
    function select(c, focus) { on = c; draw(); if (c && focus) { c.focus({ preventScroll: true }); reveal(c); } }
    function draw() {
      all.forEach(c => {
        const n = picks.indexOf(c);
        c.classList.toggle("on", c === on); c.classList.toggle("pick", n >= 0); c.tabIndex = c === on ? 0 : -1;
        c.setAttribute("aria-pressed", n >= 0); $(".num", c).textContent = n >= 0 ? n + 1 : "";
      });
      const h = picks.length ? [["paste", "↩", `Paste ${picks.length} together`], ["pick", "⌥S", "Select"], ["clear", "Esc", "Clear"]] : [["paste", "↩", "Paste"], ["pick", "⌥S", "Select several"]];
      hints.innerHTML = h.map(([a, k, t]) => `<button type="button" data-a="${a}"><kbd>${k}</kbd> ${t}</button>`).join("");
    }
    function pick(c) {
      if (!c) return;
      if (c.dataset.once !== undefined) { say.textContent = "A one-paste password can’t be combined with other copies."; return; }
      picks = picks.includes(c) ? picks.filter(p => p !== c) : [...picks, c];
      say.textContent = picks.length ? "They paste in the order you pick them." : ""; draw();
    }
    const act = {
      paste() {
        say.textContent = picks.length > 1 ? `Pasted ${picks.length} together, in order: ${picks.map(label).join(", ")}.` : on ? `Pasted: ${label(picks[0] || on)}.` : "";
        picks = []; draw();
      },
      pick() { pick(on); }, clear() { picks = []; say.textContent = ""; draw(); },
    };
    hints.onclick = e => { const b = e.target.closest("button"); if (b) { const a = b.dataset.a; act[a](); $(`[data-a=${a}]`, hints)?.focus(); } };
    function search() {
      const q = find.value.trim().toLowerCase();
      all.forEach(c => { c.parentNode.hidden = !(c.textContent + " " + (c.dataset.w || "")).toLowerCase().includes(q); });
      none.hidden = shown().length > 0; none.textContent = `Nothing matches “${find.value}”`;
      if (!shown().includes(on)) on = shown()[0];
      rail.scrollLeft = 0; draw();
    }
    find.oninput = () => { search(); say.textContent = ""; };
    all.forEach(c => { c.onclick = e => { on = c; if (picks.length || e.metaKey || e.ctrlKey) pick(c); else draw(); }; });
    rail.onkeydown = e => {
      const s = shown(), i = s.indexOf(on), to = { ArrowRight: i + 1, ArrowLeft: i - 1, Home: 0, End: s.length - 1 }[e.key];
      if (to !== undefined) { e.preventDefault(); if (s[to]) select(s[to], true); }
      else if (e.altKey && e.code === "KeyS") { e.preventDefault(); act.pick(); }
      else if (e.key === "Enter") { e.preventDefault(); act.paste(); }
      else if (e.key === "Escape") act.clear();
    };
    const reset = () => { find.value = ""; picks = []; search(); };
    $("#try-find").onclick = () => {
      reset(); find.value = "gate"; search();
      say.textContent = "The word “gate” is only in the picture. Your Mac read it, so search can find it.";
    };
    $("#try-pick").onclick = () => {
      reset(); const w = ["c-plan", "c-pic", "c-note"].map(i => $("#" + i)); picks = w; on = w[0]; draw(); reveal(w[0]);
      say.textContent = "Three picked, text and a picture. They paste together in this order.";
    };
    $("#try-reset").onclick = () => { reset(); on = $("#c-plan"); draw(); say.textContent = ""; };
    draw();
  }

  // ---- One at a time ------------------------------------------------------------------------------
  const queue = $("#queue");
  if (queue) {
    const cells = $$(".form b", queue), n = $("#left"), b = $("#next"), start = b.innerHTML;
    let i = 0;
    const draw = () => {
      cells.forEach((c, j) => { c.textContent = j < i ? c.dataset.v : ""; c.parentNode.classList.toggle("next", j === i); });
      n.textContent = cells.length - i || ""; $("#left-say").textContent = i < cells.length ? `${cells.length - i} left to paste` : "All pasted. ⌘V is back to normal.";
      b.innerHTML = i < cells.length ? start : "Start over";
    };
    b.onclick = () => { i = i < cells.length ? i + 1 : 0; draw(); };
    draw();
  }
})();
