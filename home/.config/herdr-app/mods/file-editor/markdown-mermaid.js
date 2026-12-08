// Renders Mermaid fenced blocks in Markdown preview via headless Chrome (mermaid-render.mjs).
// Batches all unrendered diagrams for a document into a single Chrome invocation.
import { appHome, exec, home } from "herdr";
import { writeFile } from "fs/promises";
import { directory, discard } from "./preview.js";

const documents = new WeakMap();
const MAX_DIAGRAMS = 24;
const TIMEOUT_MS = 35000;

function hashKey(text) {
  let h1 = 0x811c9dc5, h2 = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) {
    const c = text.charCodeAt(i);
    h1 = Math.imul(h1 ^ c, 0x01000193);
    h2 = Math.imul(h2 ^ (c + i), 0x01000193);
  }
  return `m-${(h1 >>> 0).toString(36)}-${(h2 >>> 0).toString(36)}`;
}

function isDarkHex(hex) {
  const m = /^#([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})/i.exec(hex ?? "");
  if (!m) return true;
  const r = parseInt(m[1], 16), g = parseInt(m[2], 16), b = parseInt(m[3], 16);
  return (0.299 * r + 0.587 * g + 0.114 * b) < 128;
}

export function mermaidTheme(t) {
  const bg = t.surface || t.background || "#18181b";
  const fg = t.foreground || "#e4e4e7";
  const accent = t.accent || "#60a5fa";
  const surface = t.raised || t.background || "#27272a";
  const border = t.border || "#3f3f46";
  const dark = isDarkHex(bg);
  return { key: `${dark ? "d" : "l"}:${bg}:${fg}:${accent}`, dark, bg, fg, accent, surface, border };
}

function helperScript() {
  return `${appHome()}/mods/file-editor/mermaid-render.mjs`;
}

function vendorDir() {
  return `${appHome()}/data/file-editor-preview/vendor`;
}

function asset(path) {
  return path.slice(appHome().length + 1);
}

function pump(state, cx) {
  if (state.running) return;
  const pending = [];
  for (const entry of state.entries.values()) {
    if (!entry.media && !entry.error) pending.push(entry);
  }
  if (!pending.length) return;
  state.running = true;
  const themeCfg = state.theme;
  const batch = pending.slice(0, MAX_DIAGRAMS);

  cx.spawn(async (cx) => {
    let dir = null;
    let retained = false;
    try {
      await cx.sleep(0);
      if (documents.get(state.doc) !== state) return;
      dir = await directory();
      const inputPath = `${dir}/input.json`;
      await writeFile(inputPath, JSON.stringify({
        dark: themeCfg.dark,
        bg: themeCfg.bg,
        fg: themeCfg.fg,
        accent: themeCfg.accent,
        surface: themeCfg.surface,
        border: themeCfg.border,
        diagrams: batch.map((e) => ({ key: e.key, code: e.code })),
      }));
      const res = await exec("sh", [
        "-c",
        'PATH="/etc/profiles/per-user/$USER/bin:/opt/homebrew/bin:/usr/local/bin:$PATH" exec node "$@"',
        "mermaid-render",
        helperScript(), inputPath, dir, vendorDir(), home(),
      ], { timeout: TIMEOUT_MS });
      if (documents.get(state.doc) !== state) return;
      if (res.code !== 0) {
        const msg = res.stderr.trim().split("\n")[0] || "Could not render Mermaid diagram";
        for (const e of batch) {
          if (state.entries.get(e.key) === e) e.error = msg;
        }
        return;
      }
      const parsed = JSON.parse(res.stdout.trim() || "[]");
      const byKey = new Map(parsed.map((item) => [item.key, item]));
      for (const e of batch) {
        if (state.entries.get(e.key) !== e) continue;
        const out = byKey.get(e.key);
        if (!out) {
          e.error = "Mermaid renderer returned no output";
        } else if (out.error) {
          e.error = out.error;
        } else {
          e.media = { asset: asset(out.file), width: out.width, height: out.height, dir };
          retained = true;
        }
      }
      if (retained) state.dirs.add(dir);
    } catch (err) {
      if (documents.get(state.doc) === state) {
        const msg = String(err?.message ?? err).split("\n")[0];
        for (const e of batch) {
          if (state.entries.get(e.key) === e && !e.media) e.error = msg;
        }
      }
    } finally {
      if (dir && !retained) await discard(dir);
      state.running = false;
      if (documents.get(state.doc) === state) {
        cx.notify();
        // Pick up any diagrams queued while this batch ran.
        pump(state, cx);
      }
    }
  }, { owner: null });
}

export function prepareMermaid(doc, codes, themeInfo, cx, mode) {
  let state = documents.get(doc);
  const oldDirs = [];
  if (!state || state.theme.key !== themeInfo.key || mode === "reload") {
    if (state) oldDirs.push(...state.dirs);
    state = { doc, theme: themeInfo, entries: new Map(), dirs: new Set(), running: false };
    documents.set(doc, state);
  }
  const keep = new Set();
  for (const code of codes.slice(0, MAX_DIAGRAMS)) {
    const key = hashKey(`${themeInfo.key}\n${code}`);
    keep.add(key);
    if (!state.entries.has(key)) {
      state.entries.set(key, { key, code, media: null, error: null });
    }
  }
  for (const key of [...state.entries.keys()]) {
    if (!keep.has(key)) state.entries.delete(key);
  }
  if (oldDirs.length) cx.spawn(async () => { await Promise.all(oldDirs.map((d) => discard(d))); }, { owner: null });
  pump(state, cx);
}

export function mermaidFor(doc, code, themeInfo) {
  const state = documents.get(doc);
  if (!state || state.theme.key !== themeInfo.key) return null;
  const entry = state.entries.get(hashKey(`${themeInfo.key}\n${code}`));
  if (!entry) return null;
  if (entry.error) return { error: entry.error, retryable: true };
  if (!entry.media) return null;
  return entry.media;
}

export function retryMermaid(doc, code, themeInfo, cx) {
  const state = documents.get(doc);
  if (!state || state.theme.key !== themeInfo.key) return;
  const key = hashKey(`${themeInfo.key}\n${code}`);
  const entry = state.entries.get(key);
  if (!entry?.error) return;
  state.entries.set(key, { key, code, media: null, error: null });
  pump(state, cx);
}

export async function closeMermaid(doc, renderContext) {
  const state = documents.get(doc);
  if (!state) return;
  documents.delete(doc);
  const dirs = [...state.dirs];
  state.dirs.clear();
  state.entries.clear();
  if (!dirs.length) return;
  if (renderContext) {
    renderContext.spawn(async (cx) => {
      await cx.sleep(0);
      await Promise.all(dirs.map((d) => discard(d)));
    }, { owner: null });
  } else {
    await Promise.all(dirs.map((d) => discard(d)));
  }
}
