/* reav studio components. No dependencies. Everything on the page is drawn from the JSON in #data:
   the agent writes that data and never writes markup. */
(() => {
  "use strict";
  const D = JSON.parse(document.getElementById("data").textContent);
  const $ = (id) => document.getElementById(id);
  const DUR = D.facts.duration,
    FPS = D.facts.fps || 25,
    S = D.sheets;
  const esc = (s) =>
    String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
  const fmt = (t, d = 3) => {
    const k = 10 ** d;
    t = Math.max(0, d ? Math.round(t * k) / k : Math.floor(t + 1e-6));
    const m = Math.floor(t / 60),
      s = t - m * 60;
    const seconds = d ? s.toFixed(d).padStart(3 + d, "0") : String(s).padStart(2, "0");
    return m + ":" + (d === 3 ? seconds.replace(/\.?0+$/, "") : seconds);
  };
  const pct = (t) => (100 * t) / DUR + "%";
  /* Any timecode the agent writes in plain text becomes a control that moves the monitor. */
  const rich = (s) =>
    esc(s).replace(/\b(?:(\d+):)?(\d+):([0-5]\d)(\.\d{1,3})?(?![\d:])/g, (m, h, a, b, c) => {
      const t = +(h || 0) * 3600 + +a * 60 + +b + (c ? +c : 0);
      return t <= DUR + 0.5 ? `<button type="button" class="tc" data-t="${t}">${m}</button>` : m;
    });
  const kind = (k) => `<span class="kind k-${esc(k)}"><i></i>${esc(k)}</span>`;

  /* ---- state that survives a live reload: the frame keeps its window.name ---- */
  const KEY = "reav1:" + D.id + ":";
  const st = {
    t: 0,
    tab: "choices",
    claim: null,
    sel: null,
    view: [0, DUR],
    look: null,
    rate: 1,
    loop: false,
    looks: (D.closer || []).length,
    mine: D.planId,
  };
  let restored = false;
  const validRange = (r) =>
    Array.isArray(r) && r.length === 2 && r.every(Number.isFinite) && r[0] >= 0 && r[1] <= DUR && r[0] < r[1];
  try {
    if (window.name.startsWith(KEY)) {
      const old = JSON.parse(window.name.slice(KEY.length));
      if (
        validRange(old.view) &&
        (!old.sel || validRange(old.sel)) &&
        Number.isFinite(old.t) &&
        [0.25, 0.5, 1].includes(old.rate)
      ) {
        for (const key of Object.keys(st)) if (Object.hasOwn(old, key)) st[key] = old[key];
        restored = true;
      }
    }
  } catch {
    /* A reused browsing context may have an unrelated name. */
  }
  const save = () => {
    try {
      window.name = KEY + JSON.stringify(st);
    } catch {
      /* nowhere to keep it */
    }
  };

  /* ---- the agent bridge: one prompt per control, sent at once ---- */
  const OFF = "Open this page with lavish-axi to ask the agent.";
  function ask(text, opts) {
    const L = window.lavish;
    if (!L || typeof L.queuePrompt !== "function") return OFF;
    L.queuePrompt(text, opts);
    if (typeof L.sendQueuedPrompts !== "function") return "Queued. Press Send in lavish-axi.";
    L.sendQueuedPrompts();
    return "Sent to the agent.";
  }

  /* ---- frames from the overview sheets, used as sprites ---- */
  function sprite(el, sec, w) {
    // Long videos have sparse and occasionally irregular samples.
    let nearest = 0;
    for (let n = 1; n < S.count; n++) {
      if (Math.abs(S.times[n] - sec) < Math.abs(S.times[nearest] - sec)) nearest = n;
    }
    sec = nearest;
    const per = S.cols * S.rows,
      sheet = Math.floor(sec / per),
      i = sec % per,
      k = w / S.cellw;
    const x = S.pad + (i % S.cols) * (S.cellw + S.pad),
      y = S.pad + Math.floor(i / S.cols) * (S.cellh + S.lab + S.pad) + S.lab;
    el.dataset.sh = sheet;
    el.style.width = w + "px";
    el.style.height = S.cellh * k + "px";
    el.style.backgroundSize = S.width * k + "px auto";
    el.style.backgroundPosition = `${-x * k}px ${-y * k}px`;
    return S.times[nearest];
  }
  document.documentElement.style.setProperty("--ar", S.cellw + "/" + S.cellh);

  /* ---- bar ---- */
  $("title").textContent = D.facts.title;
  $("facts").textContent = [D.facts.form, fmt(Math.round(DUR)), D.facts.aspect, +FPS.toFixed(2) + " fps"]
    .filter(Boolean)
    .join("  ·  ");
  $("credit").textContent = [D.facts.credit, D.facts.license].filter(Boolean).join(" · ");
  $("total").textContent = fmt(Math.round(DUR));

  /* ---- monitor ---- */
  const video = $("video"),
    screen = $("screen"),
    still = $("still"),
    head = $("head");
  let hasVideo = !!video.getAttribute("src") && !video.error,
    playing = false,
    timer = 0;
  function fitStill() {
    const r = screen.getBoundingClientRect(),
      pad = r.width > 500 ? 16 : 0,
      ar = S.cellw / S.cellh;
    let w = r.width - 2 * pad;
    if (w / ar > r.height - 2 * pad) w = (r.height - 2 * pad) * ar;
    const sample = sprite(still, st.t, Math.max(40, w));
    $("vnote").textContent = `Video unavailable · overview at ${fmt(sample)}`;
  }
  function noVideo() {
    hasVideo = false;
    screen.classList.add("no-video");
    $("vnote").hidden = false;
    fitStill();
  }
  function seek(t, o = {}) {
    if (!o.fromVideo && (t < st.view[0] || t > st.view[1])) setView(0, DUR);
    st.t = Math.max(0, Math.min(DUR, t));
    if (hasVideo) {
      if (!o.fromVideo && Math.abs(video.currentTime - st.t) > 0.00001) video.currentTime = st.t;
    } else fitStill();
    $("clock").textContent = fmt(st.t, 3);
    head.style.left = pct(st.t);
    if (!o.quiet) save();
  }
  function setPlaying(p) {
    playing = p;
    $("play").classList.toggle("is-playing", p);
    $("play").setAttribute("aria-label", p ? "Pause" : "Play");
  }
  function loopBack(t) {
    return st.loop && st.sel && (t < st.sel[0] - 0.05 || t >= st.sel[1]);
  }
  function play() {
    if (st.look !== null) closeLook();
    if (loopBack(st.t)) seek(st.sel[0]);
    if (hasVideo) {
      video.playbackRate = st.rate;
      video.play().catch((error) => {
        if (error.name === "NotSupportedError") noVideo();
      });
      return;
    }
    clearInterval(timer);
    setPlaying(true);
    timer = setInterval(() => {
      let t = st.t + 1;
      if (loopBack(t)) t = st.sel[0];
      if (t >= DUR) {
        pause();
        return;
      }
      seek(t);
    }, 1000 / st.rate);
  }
  function pause() {
    if (hasVideo) video.pause();
    else {
      clearInterval(timer);
      setPlaying(false);
    }
  }
  function frame() {
    if (!playing || !hasVideo) return;
    let t = video.currentTime;
    if (loopBack(t)) {
      t = st.sel[0];
      video.currentTime = t;
    }
    seek(t, { fromVideo: true, quiet: true });
    requestAnimationFrame(frame);
  }
  video.addEventListener("play", () => {
    setPlaying(true);
    frame();
  });
  video.addEventListener("timeupdate", () => {
    if (playing) save();
  });
  video.addEventListener("pause", () => {
    setPlaying(false);
    save();
  });
  video.addEventListener("ended", () => {
    if (st.loop && st.sel) {
      seek(st.sel[0]);
      play();
    } else setPlaying(false);
  });
  video.addEventListener("seeked", () => {
    if (!playing) seek(video.currentTime, { fromVideo: true, quiet: true });
  });
  video.addEventListener("error", noVideo);
  video.addEventListener("click", () => (playing ? pause() : play()));
  $("play").addEventListener("click", () => (playing ? pause() : play()));
  function stepBy(delta) {
    if (st.look !== null) closeLook();
    pause();
    seek(st.t + delta);
  }
  $("back").addEventListener("click", () => stepBy(-1 / FPS));
  $("fwd").addEventListener("click", () => stepBy(1 / FPS));
  function drawRate() {
    $("rates")
      .querySelectorAll("button")
      .forEach((b) => b.setAttribute("aria-pressed", +b.dataset.rate === st.rate));
    video.playbackRate = st.rate;
  }
  $("rates").addEventListener("click", (e) => {
    const b = e.target.closest("button");
    if (!b) return;
    st.rate = +b.dataset.rate;
    drawRate();
    if (playing && !hasVideo) play();
    save();
  });

  /* closer looks open in the monitor */
  function openLook(i) {
    const c = (D.closer || [])[i];
    if (!c) return;
    pause();
    st.look = i;
    st.loop = false;
    st.sel = [c.start, c.end];
    $("look-img")
      .querySelectorAll("img")
      .forEach((im) => {
        im.hidden = +im.dataset.look !== i;
      });
    $("look-range").textContent = `${fmt(c.start)} – ${fmt(c.end)}`;
    $("look-find").innerHTML = rich(c.caption);
    $("look").hidden = false;
    seek(c.start, { quiet: true });
    drawSel();
    drawLooks();
    save();
  }
  function closeLook() {
    st.look = null;
    $("look").hidden = true;
    drawLooks();
    save();
  }
  $("look-close").addEventListener("click", closeLook);

  /* ---- timeline: every lane is one of four kinds, declared in the data ---- */
  const tl = $("timeline"),
    body = $("tl-body"),
    over = $("tl-over");
  const LANE = {
    segments(l) {
      const dur = Object.create(null);
      l.items.forEach((s) => {
        if (s.kind) dur[s.kind] = (dur[s.kind] || 0) + s.end - s.start;
      });
      const order = Object.keys(dur).sort((a, b) => dur[b] - dur[a]);
      return l.items
        .map(
          (s) =>
            `<div class="sg ${s.kind ? "t" + (order.indexOf(s.kind) % 3) : "tq"}" style="left:${pct(s.start)};width:${s.name ? `calc(${pct(s.end - s.start)} - 1px)` : pct(s.end - s.start)}" title="${esc((s.name || "Unnamed") + ", " + fmt(s.start) + " to " + fmt(s.end))}">${esc(s.name || "")}</div>`,
        )
        .join("");
    },
    image() {
      return "";
    },
    ticks(l) {
      return l.at
        .map((a) => {
          const t = Array.isArray(a) ? a[0] : a,
            s = Array.isArray(a) ? a[1] : 1;
          return `<i class="tk" style="left:${pct(t)};height:${Math.round(35 + 65 * Math.min(1, s))}%"></i>`;
        })
        .join("");
    },
    curve(l) {
      const v = l.values,
        step = l.step || 1,
        fin = v.filter((x) => x > -60),
        lo = fin.reduce((n, x) => Math.min(n, x), fin[0] ?? -60),
        hi = fin.reduce((n, x) => Math.max(n, x), fin[0] ?? 0);
      let d = "M0,40";
      v.forEach((x, i) => {
        d += ` L${((1000 * (i + 0.5) * step) / DUR).toFixed(1)},${(38 - 34 * Math.max(0, Math.min(1, (x - lo) / (hi - lo || 1)))).toFixed(1)}`;
      });
      return `<svg viewBox="0 0 1000 40" preserveAspectRatio="none" aria-hidden="true"><path d="${d} L1000,40 Z"/></svg>`;
    },
  };
  const HEIGHT = { segments: 24, image: 16, ticks: 14, curve: 28 };
  {
    let h =
      '<div class="ll"></div><div class="lt ruler" style="height:23px"><div class="w" id="ruler"></div></div>';
    D.lanes.forEach((l, i) => {
      h += `<div class="ll">${esc(l.label)}</div><div class="lt ${l.cls || ""}" style="height:${l.cls === "quiet" ? 10 : HEIGHT[l.type]}px"><div class="w" data-lane="${i}">${LANE[l.type](l)}</div></div>`;
    });
    over.insertAdjacentHTML("beforebegin", h);
    document
      .querySelectorAll("#assets img[data-lane]")
      .forEach((im) => body.querySelector(`.w[data-lane="${im.dataset.lane}"]`).append(im));
  }
  function drawRuler() {
    const [a, b] = st.view,
      steps = [0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 1800],
      step = steps.find((s) => (b - a) / s <= Math.max(2, Math.floor(over.clientWidth / 72))) || 3600;
    let h = "";
    for (let t = Math.ceil(a / step) * step; t <= b; t += step)
      h += `<span class="rt${(t - a) / (b - a) > 1 - 50 / over.clientWidth ? " e" : ""}" style="left:${pct(t)}">${fmt(t, step < 1 ? 1 : 0)}</span>`;
    (D.closer || []).forEach((c) => {
      h += `<i class="mk" style="left:${pct((c.start + c.end) / 2)}" title="Closer look"></i>`;
    });
    $("ruler").innerHTML = h;
  }
  function setView(a, b) {
    const min = Math.min(DUR, 3);
    if (b - a < min) {
      const c = (a + b) / 2;
      a = c - min / 2;
      b = c + min / 2;
    }
    if (a < 0) {
      b -= a;
      a = 0;
    }
    if (b > DUR) {
      a = Math.max(0, a - (b - DUR));
      b = DUR;
    }
    st.view = [a, b];
    tl.style.setProperty("--wl", (-a / (b - a)) * 100 + "%");
    tl.style.setProperty("--ww", (DUR / (b - a)) * 100 + "%");
    const zoomed = !(a <= 0 && b >= DUR);
    drawRuler();
    $("tl-fit").hidden = !zoomed;
    $("sel-zoom").hidden = zoomed;
    save();
    setTimeout(fitLabels, 260);
  }
  /* a section too narrow for its name shows no name; its tooltip still carries it */
  function fitLabels() {
    body.querySelectorAll(".sg").forEach((s) => {
      s.classList.remove("tight");
      s.classList.toggle("tight", s.scrollWidth > s.clientWidth + 1);
    });
  }
  $("tl-fit").addEventListener("click", () => setView(0, DUR));

  const selEl = $("sel"),
    ghost = $("ghost"),
    thumb = $("thumb");
  function note(text) {
    $("tl-hint").textContent = text;
    $("tl-hint").hidden = false;
  }
  function drawSel() {
    $("selection-status").textContent = "";
    const s = st.sel;
    selEl.hidden = !s;
    $("tl-selbar").hidden = !s;
    $("tl-hint").hidden = !!s;
    if (s) {
      selEl.style.left = pct(s[0]);
      selEl.style.width = pct(s[1] - s[0]);
      $("sel-range").textContent = `${fmt(s[0])} – ${fmt(s[1])}`;
      $("sel-len").textContent = +(s[1] - s[0]).toFixed(3) + " s";
    }
    $("sel-loop").setAttribute("aria-pressed", !!(s && st.loop));
  }
  const at = (ev) => {
    const r = over.getBoundingClientRect(),
      f = Math.max(0, Math.min(1, (ev.clientX - r.left) / r.width));
    return st.view[0] + f * (st.view[1] - st.view[0]);
  };
  let drag = null;
  over.addEventListener("pointermove", (ev) => {
    const r = over.getBoundingClientRect(),
      x = Math.max(0, Math.min(r.width, ev.clientX - r.left)),
      t = at(ev),
      W = 168,
      g = over.offsetLeft;
    ghost.style.display = "block";
    ghost.style.left = x + "px";
    thumb.style.display = "block";
    const sample = sprite($("thumb-sp"), t, W);
    thumb.style.left = Math.max(g, Math.min(g + r.width - W, g + x - W / 2)) + "px";
    const labels = D.lanes
      .filter((l) => l.type === "segments")
      .map((l) => {
        const item = l.items.find((s) => s.start <= t && t < s.end);
        return item?.name ? `${l.label}: ${item.name}` : null;
      })
      .filter(Boolean);
    over.title = labels.join(" · ");
    $("thumb-t").textContent = [`${fmt(t)} · preview ${fmt(sample)}`, ...labels].join("\n");
    if (drag && (drag.on || Math.abs(ev.clientX - drag.x) > 3)) {
      drag.on = true;
      st.sel = [Math.min(drag.t, t), Math.max(drag.t, t)];
      drawSel();
    }
  });
  over.addEventListener("pointerleave", () => {
    ghost.style.display = "none";
    thumb.style.display = "none";
  });
  over.addEventListener("pointercancel", () => {
    if (drag) st.sel = drag.previous;
    drag = null;
    drawSel();
  });
  over.addEventListener("pointerdown", (ev) => {
    drag = { t: at(ev), x: ev.clientX, on: false, previous: st.sel };
    over.setPointerCapture(ev.pointerId);
  });
  over.addEventListener("pointerup", (ev) => {
    if (!drag) return;
    const d = drag,
      t = at(ev);
    drag = null;
    if (st.look !== null) closeLook();
    if (d.on) {
      const a = Math.max(0, Math.min(d.t, t, DUR - 2 / FPS)),
        z = Math.min(DUR, Math.max(d.t, t, a + 2 / FPS));
      st.sel = [a, z];
      st.loop = false;
      pause();
      seek(a);
      drawSel();
    } else {
      st.loop = false;
      drawSel();
      seek(t);
    }
    save();
  });
  over.addEventListener("dblclick", (ev) => {
    const t = at(ev),
      lane = D.lanes.find((l) => l.type === "segments"),
      s = lane && lane.items.find((s) => t >= s.start && t < s.end);
    if (st.view[0] > 0 || st.view[1] < DUR || !s) setView(0, DUR);
    else {
      const p = (s.end - s.start) * 0.08;
      setView(s.start - p, s.end + p);
    }
  });
  $("sel-clear").addEventListener("click", () => {
    st.sel = null;
    st.loop = false;
    drawSel();
    note("Click to move. Drag to select a moment. Double-click a section to zoom.");
    save();
  });
  $("sel-zoom").addEventListener("click", () => {
    const [a, z] = st.sel,
      p = Math.max(z - a, 1.5);
    setView(a - p, z + p);
  });
  $("sel-loop").addEventListener("click", () => {
    st.loop = !st.loop;
    drawSel();
    if (st.loop) play();
    save();
  });
  $("sel-look").addEventListener("click", () => {
    const [a, z] = st.sel;
    const status = ask(
      `Look closer at ${fmt(a)} to ${fmt(z)}: read that moment frame by frame and add what you find to the board.`,
      {
        tag: "reav-look-closer",
        queueKey: `closer-${a}-${z}`,
        text: `Look closer ${fmt(a)} to ${fmt(z)}`,
        element: body,
        data: { start: a, end: z },
      },
    );
    if (status !== OFF) {
      st.loop = false;
      pause();
    }
    $("selection-status").textContent = status;
    save();
  });

  /* ---- panel ---- */
  const TABS = [
    ["choices", "Choices"],
    ["recipe", "Recipe"],
    ["evidence", "Evidence"],
  ].concat(D.mine ? [["mine", "My version"]] : []);
  $("tabs").innerHTML = TABS.map(
    ([id, name]) =>
      `<button type="button" class="tab" role="tab" data-tab="${id}" aria-selected="false">${name}</button>`,
  ).join("");
  function showTab(id) {
    if (!TABS.some((t) => t[0] === id)) id = "choices";
    st.tab = id;
    TABS.forEach(([t]) => {
      $("pane-" + t).hidden = t !== id;
      $("tabs")
        .querySelector(`[data-tab="${t}"]`)
        .setAttribute("aria-selected", t === id);
    });
    $("spans").hidden = id !== "choices";
    if (id === "choices") sizeFrames();
    save();
  }
  $("tabs").addEventListener("click", (e) => {
    const b = e.target.closest(".tab");
    if (b) showTab(b.dataset.tab);
  });

  /* Choices: the ranked claims. Each row carries a small map of where the choice happens. */
  const claims = [...D.claims, ...D.findings];
  const choiceRows = (items, ranked) =>
    `<ol class="choices">` +
    items
      .map(
        (c, i) => `
  <li class="choice" id="c-${esc(c.id)}">
    <button type="button" class="choice-head" data-claim="${esc(c.id)}" aria-expanded="false"><span class="n mono">${ranked ? String(i + 1).padStart(2, "0") : "·"}</span><span><span class="ttl">${esc(c.title)}</span><span class="sub"><span class="mini">${c.spans.map(([a, z]) => `<i style="left:${pct(a)};width:${pct(z - a)}"></i>`).join("")}</span>${kind(c.kind)}</span></span></button>
    <div class="choice-body">
      ${c.why ? `<p class="why">${rich(c.why)}</p>` : ""}
      <p><span class="eyebrow">Evidence</span>${rich(c.evidence)}</p>
      ${c.check ? `<p><span class="eyebrow">Re-checked</span>${rich(c.check)}</p>` : ""}
      ${(c.frames || []).length ? `<div class="frames">${c.frames.map((t) => `<button type="button" class="frame" data-t="${t}"><span class="sp" data-at="${t}"></span><span class="mono">${fmt(t)}</span><small></small></button>`).join("")}</div>` : ""}
      <div class="where">${c.spans.map(([a, z]) => `<button type="button" class="tc" data-span="${a},${z}">${fmt(a)}–${fmt(z)}</button>`).join("")}</div>
      <div class="row"><button type="button" class="btn" data-play="${esc(c.id)}">Play this</button><button type="button" class="btn quiet" data-recheck="${esc(c.id)}">Re-check</button><span class="status" id="s-${esc(c.id)}"></span></div>
    </div>
  </li>`,
      )
      .join("") +
    "</ol>";
  const intro = `${D.summary ? `<p class="thesis">${rich(D.summary)}</p>` : ""}<p class="lede">${D.partial ? esc(D.partial) : `${D.claims.length} choices define this video, strongest first. Pick one to see where it happens.`}</p>`;

  const groups = new Map();
  for (const c of D.findings) {
    if (!groups.has(c.lens)) groups.set(c.lens, []);
    groups.get(c.lens).push(c);
  }
  $("pane-choices").innerHTML =
    intro +
    choiceRows(D.claims, true) +
    (groups.size ? "<h2>Further findings</h2>" : "") +
    [...groups]
      .map(
        ([lens, items]) =>
          `<details><summary>${esc(lens)} · ${items.length}</summary>${choiceRows(items, false)}</details>`,
      )
      .join("");
  function sizeFrames() {
    const on = document.querySelector(".choice.on .frames");
    if (!on) return;
    const n = Math.min(3, on.children.length),
      w = Math.floor((on.clientWidth - 6 * (n - 1)) / n);
    on.querySelectorAll(".sp").forEach((sp) => {
      const sample = sprite(sp, +sp.dataset.at, Math.max(40, w));
      sp.parentElement.querySelector("small").textContent = `Preview ${fmt(sample)}`;
    });
  }
  function showClaim(id, o = {}) {
    const c = claims.find((c) => c.id === id);
    st.claim = c ? id : null;
    document.querySelectorAll(".choice").forEach((li) => {
      const on = !!c && li.id === "c-" + st.claim;
      li.classList.toggle("on", on);
      li.querySelector(".choice-head").setAttribute("aria-expanded", on);
    });
    $("spans").innerHTML = c
      ? c.spans
          .map(([a, z]) => `<div class="span" style="left:${pct(a)};width:${pct(z - a)}"></div>`)
          .join("")
      : "";
    if (c) {
      const group = $("c-" + id).closest("details");
      if (group) group.open = true;
      sizeFrames();
      if (!o.keepTime) {
        if (st.look !== null) closeLook();
        pause();
        st.loop = false;
        drawSel();
        seek(c.spans[0][0]);
      }
    }
    save();
  }
  function useSpan(a, z, loop) {
    if (st.look !== null) closeLook();
    if (!loop) pause();
    st.sel = [a, z];
    st.loop = !!loop;
    drawSel();
    seek(a);
    if (loop) play();
    save();
  }
  $("pane-choices").addEventListener("click", (e) => {
    const b = e.target.closest("button");
    if (!b) return;
    if (b.dataset.claim) showClaim(st.claim === b.dataset.claim ? null : b.dataset.claim);
    else if (b.dataset.play) {
      const c = claims.find((c) => c.id === b.dataset.play),
        [a, z] = c.spans[0];
      useSpan(a, z, true);
    } else if (b.dataset.recheck) {
      const c = claims.find((c) => c.id === b.dataset.recheck);
      $("s-" + c.id).textContent = ask(
        `Re-check choice ${c.id} ("${c.title}") against its cited frames and say whether it holds.`,
        {
          tag: "reav-recheck",
          queueKey: "recheck-" + c.id,
          text: `Re-check ${c.id}`,
          element: $("c-" + c.id),
          data: { claim: c.id, spans: c.spans },
        },
      );
    }
  });

  /* Plan tables run on the new video's own clock, so their times are plain text, never seek controls. */
  function clock(title, rows) {
    return `<details><summary>${title}</summary><table><thead><tr><th>Time</th><th>Beat</th><th>Action</th></tr></thead><tbody>${rows.map((s) => `<tr><td class="mono">${fmt(s.start)}–<br>${fmt(s.end)}</td><td>${esc(s.beat)}</td><td>${esc(s.action)}</td></tr>`).join("")}</tbody></table></details>`;
  }
  /* One carry row's rule results on the reference, the animatic and the made video; a look is never a pass. */
  const SOURCES = [["reference", "Reference"], ["animatic", "Animatic"], ["made", "Made video"]];
  function result(id) {
    const got = (D.results || {})[id] || {};
    return `<ul class="results">${SOURCES.map(([k, name]) => {
      const r = got[k];
      if (!r) return `<li><span class="res none">–</span><span>${name}: not checked yet</span></li>`;
      return r.rows.map((x) => {
        const [cls, word] = x.pass === null ? ["eye", "To look at"] : x.pass ? ["ok", "Pass"] : ["bad", "Fail"];
        return `<li><span class="res ${cls}">${word}</span><span>${name}${r.folder ? ` <small class="mono">${esc(r.folder)}</small>` : ""}: ${esc(x.detail.replace(/^to look at: /, ""))}</span></li>`;
      }).join("");
    }).join("")}</ul>`;
  }
  /* What the route leaves short of the reference is marked; the word none is not a gap. */
  const gap = (g) => `<dt${g === "none" ? "" : ' class="gap"'}>Gap</dt><dd>${esc(g)}</dd>`;
  /* Recipe: how an agent makes a new video that carries the ranked choices, then the form that asks for one. */
  const R = D.recipe,
    titles = Object.fromEntries(D.claims.map((c) => [c.id, c.title]));
  $("pane-recipe").innerHTML =
    `<p class="lede">How an agent could make a new video with the same choices. A recipe is the agent's judgement, not a measurement.</p>
  <p class="premise">${esc(R.premise)} <span class="mono">${fmt(R.duration)}</span></p>
  <h2>Choices to carry</h2>
  <ol class="carry">${R.carry.map((c) => `<li><p class="carry-head"><span class="mono">${esc(c.choice)}</span> ${esc(titles[c.choice] || "")}</p><dl class="meta"><dt>Rule</dt><dd>${esc(c.rule)}</dd><dt>Make</dt><dd>${esc(c.make)}</dd><dt>Check</dt><dd>${esc(c.check)}</dd><dt>Free</dt><dd>${esc(c.free)}</dd><dt>Result</dt><dd>${result(c.choice)}</dd></dl></li>`).join("")}</ol>
  <h2>Look to carry</h2>
  <ul class="carry">${R.look.map((l) => `<li><p class="carry-head">${esc(l.class)}</p><dl class="meta"><dt>Beats</dt><dd>${l.beats.map(esc).join(", ")}</dd><dt>Reference</dt><dd>${esc(l.reference)}</dd><dt>Ours</dt><dd>${esc(l.ours)}</dd><dt>Finish</dt><dd>${esc(l.finish)}</dd><dt>Role</dt><dd>${esc(l.role)}</dd>${gap(l.gap)}</dl></li>`).join("")}</ul>
  <h2>Sound to carry</h2>
  <ul class="carry">${R.sound.map((s) => `<li><p class="carry-head">${esc(s.layer)}</p><dl class="meta"><dt>Reference</dt><dd>${esc(s.reference)}</dd><dt>Ours</dt><dd>${esc(s.ours)}</dd><dt>Role</dt><dd>${esc(s.role)}</dd>${gap(s.gap)}</dl></li>`).join("")}</ul>
  <h2>Toolbox</h2>
  <dl class="meta toolbox">${R.toolbox.map((t) => `<dt>${esc(t.role)}</dt><dd>${esc(t.use)}<br><span class="route">${esc(t.route)}</span><br><small>Check: ${esc(t.check)}</small></dd>`).join("")}</dl>
  <h2>Build order</h2>
  <ol class="steps">${R.build.map((b) => `<li><span><b>${esc(b.step)}</b> <small class="mono">${esc(b.role)}</small><br>${esc(b.makes)}<br><small>Check: ${esc(b.check)}</small></span></li>`).join("")}</ol>
  ${clock("Beat sheet", D.beat_sheet)}
  <details><summary>Materials</summary><table><thead><tr><th>Beat</th><th>What</th><th>Count</th><th>Role · how</th></tr></thead><tbody>${D.materials.map((m) => `<tr><td>${esc(m.beat)}</td><td>${esc(m.what)}</td><td class="mono">${m.count}</td><td>${esc(m.role)} · ${esc(m.how)}</td></tr>`).join("")}</tbody></table></details>
  ${(D.verify || []).map((v) => `<details class="verify" ${v.current ? "open" : ""}><summary>Recipe check · ${v.pass ? "pass" : "fail"} · ${esc(v.measured.title)}</summary><p class="lede">${esc(v.recipe)} measured in ${esc(v.measured.folder)}${v.current ? "" : ", an earlier or other recipe than recipe.json"}.</p>${(v.choices || []).length ? `<table class="rules"><thead><tr><th>Result</th><th>Choice rule</th></tr></thead><tbody>${v.choices.map((x, i) => `<tr><td class="${x.pass === null ? "eye" : x.pass ? "ok" : "bad"}">${x.pass === null ? "To look at" : x.pass ? "Pass" : "Fail"}</td><td><span class="mono">${esc(x.choice)}</span> ${esc(x.kind)}<br>${x.pass === null ? esc(x.detail.replace(/^to look at: /, "")) : `Reference: ${esc((v.reference[i] || {}).detail || "")}<br>Measured: ${esc(x.detail)}`}</td></tr>`).join("")}</tbody></table>` : ""}<table><thead><tr><th>Result</th><th>Claim</th><th>Measured</th></tr></thead><tbody>${v.claims.map((c) => `<tr><td class="${c.pass ? "ok" : "bad"}">${c.pass ? "Pass" : "Fail"}</td><td>${esc(c.claim)}</td><td>${esc(c.detail)}</td></tr>`).join("")}</tbody></table><p class="lede">${esc(v.scope)}</p></details>`).join("")}
  <form id="mine-form" data-lavish-question="plan-mine" ${D.claims.length ? "" : "hidden"}>
    <h2>Plan my version</h2>
    <div class="field"><label for="subject">What is your video about?</label><input type="text" id="subject" name="subject" placeholder="A day at my bakery" autocomplete="off"></div>
    <div class="field"><label for="length">How long, in seconds?</label><input type="number" id="length" name="length" min="1" max="3600" step="1" value="${Math.round(R.duration)}"></div>
    <fieldset class="keep"><legend class="eyebrow">Tools</legend><label class="check"><input type="radio" name="tools" value="local" checked><span>Local tools only</span></label><label class="check"><input type="radio" name="tools" value="cloud"><span>Cloud allowed, asking before any spend</span></label></fieldset>
    <div class="keep"><span class="eyebrow">Keep these choices</span>${D.claims.map((c) => `<label class="check"><input type="checkbox" name="keep" value="${esc(c.id)}"><span>${esc(c.title)}</span></label>`).join("")}</div>
    <div class="row"><button type="submit" class="btn primary">Plan my version</button><span class="status" id="mine-status"></span></div>
  </form>`;
  $("mine-form").addEventListener("submit", (e) => {
    e.preventDefault();
    const f = new FormData(e.currentTarget),
      keep = f.getAll("keep"),
      subject = String(f.get("subject") || "").trim(),
      duration = Number(f.get("length")),
      tools = f.get("tools") === "cloud" ? "cloud" : "local";
    if (!subject || !keep.length || !(duration >= 1 && duration <= 3600)) {
      $("mine-status").textContent = "Name your subject, give a length from 1 to 3600 s and tick at least one choice.";
      return;
    }
    $("mine-status").textContent = ask(
      `Plan my own ${duration} s video about "${subject}" with ${tools === "cloud" ? "cloud tools allowed" : "local tools only"}, keeping these choices: ${keep.join(", ")}. Put its beats on the board.`,
      {
        tag: "reav-plan-mine",
        queueKey: "plan-mine",
        text: "Plan my version",
        element: e.currentTarget,
        data: { subject, duration, tools, keep },
      },
    );
  });

  /* Evidence: closer looks, what stayed unknown, and how to read the labels. */
  const LEGEND = {
    measured: "A script counted it.",
    seen: "The agent read it from frames.",
    heard: "A hosted model listened to it.",
    inferred: "A judgement from the evidence.",
    unknown: "Could not be told.",
  };
  function drawLooks() {
    const L = D.closer,
      tally = D.labels;
    $("pane-evidence").innerHTML =
      `<h2>Closer looks</h2>` +
      (L.length
        ? `<ul class="looks">${L.map((c, i) => `<li><button type="button" class="look-row" data-look="${i}" aria-current="${st.look === i}"><span class="mono">${fmt(c.start)} – ${fmt(c.end)}</span><span class="txt">${esc(c.caption)}</span></button></li>`).join("")}</ul>`
        : `<p class="none">None yet. Drag across a moment on the timeline and press Look closer.</p>`) +
      `<h2>What I could not tell</h2><ul class="plain">${(D.unknowns || []).map((u) => `<li>${rich(u)}</li>`).join("")}</ul>` +
      `<h2>How to read the labels</h2><dl class="legend">${Object.keys(tally)
        .map((k) => `<dt>${kind(k)}</dt><dd>${LEGEND[k]} ${tally[k]} supported.</dd>`)
        .join("")}</dl>` +
      `<h2>Audit</h2><p class="lede">${Object.entries(D.audit)
        .map(([key, n]) => `${key}: ${n}`)
        .join(" · ")}</p>` +
      `<details><summary>Supported claims</summary><ul class="plain">${D.citations.map((c) => `<li>${esc(c.id)} · ${esc(c.kind)} · ${esc(c.confidence)} confidence<br>${rich(c.title)}<br>${c.spans.map(([a, z]) => `<button class="tc" data-span="${a},${z}">${fmt(a)}–${fmt(z)}</button>`).join(" ")}<br>${c.paths.map(esc).join(", ")}</li>`).join("")}</ul></details>` +
      (D.rechecks.length
        ? `<details><summary>Re-checks</summary>${D.rechecks.map((r) => `<p>${esc(r.claim)} · ${rich(r.note)}</p>`).join("")}</details>`
        : "") +
      (D.lanes.some((l) => l.cls === "quiet")
        ? '<p class="lede">* Bars mark groups of four estimated beats, not verified downbeats.</p>'
        : "") +
      `<h2>Coverage</h2><p class="lede">${rich(D.coverage)}</p><p class="lede">${esc(D.source)}</p>`;
  }
  $("pane-evidence").addEventListener("click", (e) => {
    const b = e.target.closest("[data-look]");
    if (b) st.look === +b.dataset.look ? closeLook() : openLook(+b.dataset.look);
  });

  /* My version: the answer to the plan form, on the new video's own clock. */
  if (D.mine) {
    const M = D.mine;
    $("pane-mine").innerHTML =
      `${D.revision ? `<p class="thesis">${esc(D.revision)}</p>` : ""}<p class="lede">${esc(M.subject)} · ${fmt(M.duration)} · ${M.tools === "cloud" ? "cloud allowed" : "local tools only"} · Keep: ${M.keep.map(esc).join(", ") || "none"}</p><p class="lede">Times are on the new video's clock.</p><ol class="shots">${M.beats.map((s) => `<li><span class="slot mono">${fmt(s.start)}–${fmt(s.end)}<small>${esc(s.beat)}</small></span><span>${esc(s.action)}</span></li>`).join("")}</ol>`;
  }

  document.addEventListener("click", (e) => {
    const b = e.target.closest("[data-span]");
    if (b) {
      const [a, z] = b.dataset.span.split(",").map(Number);
      useSpan(a, z, false);
    }
  });
  document.addEventListener("click", (e) => {
    const b = e.target.closest(".tc[data-t], .frame[data-t]");
    if (!b) return;
    if (st.look !== null) closeLook();
    pause();
    st.loop = false;
    drawSel();
    seek(+b.dataset.t);
  });
  addEventListener("keydown", (e) => {
    if (/^(INPUT|TEXTAREA|SELECT)$/.test(e.target.tagName)) return;
    if (e.key === " " && !e.target.closest("button,summary")) {
      e.preventDefault();
      playing ? pause() : play();
    } else if (e.key === "ArrowRight" || e.key === "ArrowLeft") {
      e.preventDefault();
      stepBy((e.key === "ArrowRight" ? 1 : -1) * (e.shiftKey ? 1 : 1 / FPS));
    } else if (e.key === "Escape") {
      if (st.look !== null) closeLook();
      else if (st.sel) $("sel-clear").click();
    }
  });
  addEventListener("resize", () => {
    if (!hasVideo) fitStill();
    sizeFrames();
    drawRuler();
    fitLabels();
  });

  /* ---- first draw, then put back what the person had open ---- */
  if (!Number.isInteger(st.look) || !D.closer[st.look]) st.look = null;
  if (!hasVideo) noVideo();
  drawRate();
  drawLooks();
  setView(st.view[0], st.view[1]);
  drawSel();
  const fresh = (D.closer || []).length > st.looks,
    plan = D.mine && D.planId !== st.mine;
  st.looks = (D.closer || []).length;
  st.mine = D.planId;
  if (st.claim) showClaim(st.claim, { keepTime: true });
  showTab(plan ? "mine" : fresh ? "evidence" : st.tab);
  seek(st.t, { quiet: true });
  if (st.claim && st.tab === "choices" && innerWidth > 860)
    $("c-" + st.claim).scrollIntoView({ block: "nearest" });
  if (fresh) openLook(st.looks - 1);
  else if (st.look !== null) openLook(st.look);
  if (restored && hasVideo)
    video.addEventListener(
      "loadedmetadata",
      () => {
        video.currentTime = st.t;
      },
      { once: true },
    );
  save();
})();
