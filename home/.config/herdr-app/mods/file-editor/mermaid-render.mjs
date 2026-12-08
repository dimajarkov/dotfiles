#!/usr/bin/env node
// Renders one or more Mermaid diagrams to exact-cropped 2x Retina PNGs using headless Chrome + CDP.
import { spawn } from "node:child_process";
import { accessSync, constants, mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const MERMAID_URL = "https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js";

function findChrome(homeDir) {
  const candidates = [];
  for (const name of ["chromium", "chromium-browser", "google-chrome", "chrome", "msedge"]) {
    for (const dir of (process.env.PATH ?? "").split(":")) {
      if (dir) candidates.push(join(dir, name));
    }
  }
  for (const folder of ["/Applications", join(homeDir, "Applications")]) {
    for (const name of ["Google Chrome", "Chromium", "Brave Browser", "Microsoft Edge"]) {
      candidates.push(join(folder, `${name}.app/Contents/MacOS/${name}`));
    }
  }
  for (const p of candidates) {
    try {
      accessSync(p, constants.X_OK);
      return p;
    } catch { /* next */ }
  }
  throw new Error("Install Chrome or Chromium on this desktop to render Mermaid diagrams.");
}

async function ensureMermaid(vendorDir) {
  const target = join(vendorDir, "mermaid.min.js");
  try {
    accessSync(target, constants.R_OK);
    return target;
  } catch { /* download once */ }
  mkdirSync(vendorDir, { recursive: true });
  const res = await fetch(MERMAID_URL);
  if (!res.ok) throw new Error(`Could not download mermaid.min.js (HTTP ${res.status})`);
  const buf = Buffer.from(await res.arrayBuffer());
  const tmp = `${target}.tmp-${process.pid}-${Date.now()}`;
  writeFileSync(tmp, buf);
  renameSync(tmp, target);
  return target;
}

class CDP {
  constructor(wsUrl) {
    this.id = 0;
    this.pending = new Map();
    this.ws = new WebSocket(wsUrl);
    this.ready = new Promise((resolve, reject) => {
      this.ws.addEventListener("open", resolve, { once: true });
      this.ws.addEventListener("error", (e) => reject(new Error(e.message || "WebSocket error")), { once: true });
    });
    this.ws.addEventListener("message", (event) => {
      const msg = JSON.parse(String(event.data));
      if (msg.id && this.pending.has(msg.id)) {
        const { resolve, reject } = this.pending.get(msg.id);
        this.pending.delete(msg.id);
        if (msg.error) reject(new Error(msg.error.message || JSON.stringify(msg.error)));
        else resolve(msg.result);
      }
    });
  }

  async send(method, params = {}) {
    await this.ready;
    const id = ++this.id;
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject });
      this.ws.send(JSON.stringify({ id, method, params }));
    });
  }

  close() {
    try { this.ws.close(); } catch { /* ignore */ }
  }
}

function launchChrome(chromeBin, profileDir) {
  return new Promise((resolve, reject) => {
    const proc = spawn(chromeBin, [
      "--headless=new",
      "--remote-debugging-port=0",
      `--user-data-dir=${profileDir}`,
      "--disable-extensions",
      "--disable-gpu",
      "--no-first-run",
      "--no-proxy-server",
      "--hide-scrollbars",
      "--window-size=1600,1200",
      "about:blank",
    ], { stdio: ["ignore", "ignore", "pipe"] });

    let stderr = "";
    const timer = setTimeout(() => {
      proc.kill("SIGKILL");
      reject(new Error("Timed out starting headless Chrome for Mermaid"));
    }, 15000);

    proc.stderr.on("data", (chunk) => {
      stderr += chunk.toString();
      const m = /DevTools listening on (ws:\/\/127\.0\.0\.1:(\d+)\/\S+)/.exec(stderr);
      if (m) {
        clearTimeout(timer);
        resolve({ proc, port: Number(m[2]) });
      }
    });
    proc.once("exit", (code) => {
      clearTimeout(timer);
      reject(new Error(`Chrome exited early (${code}): ${stderr.trim().split("\n").slice(-3).join(" ")}`));
    });
  });
}

function harnessHtml(mermaidFileUrl, bg) {
  return `<!doctype html>
<html>
<head>
<meta charset="utf-8">
<style>
  html, body {
    margin: 0;
    padding: 0;
    background: ${bg};
    overflow: hidden;
  }
  #root {
    display: inline-block;
    padding: 16px;
    background: ${bg};
    box-sizing: border-box;
  }
  #root svg {
    display: block;
    max-width: 1400px;
    height: auto;
  }
</style>
<script src="${mermaidFileUrl}"></script>
</head>
<body>
<div id="root"></div>
<script>
let seq = 0;
window.renderMermaid = async function(code, cfg) {
  const root = document.getElementById("root");
  root.innerHTML = "";
  document.documentElement.style.background = cfg.bg;
  document.body.style.background = cfg.bg;
  root.style.background = cfg.bg;
  mermaid.initialize({
    startOnLoad: false,
    securityLevel: "strict",
    theme: cfg.dark ? "dark" : "default",
    themeVariables: {
      background: cfg.bg,
      primaryColor: cfg.surface,
      primaryTextColor: cfg.fg,
      primaryBorderColor: cfg.border,
      lineColor: cfg.accent,
      secondaryColor: cfg.surface,
      tertiaryColor: cfg.bg,
      fontFamily: "system-ui, -apple-system, BlinkMacSystemFont, sans-serif",
      fontSize: "14px",
    },
  });
  const id = "m_" + (++seq);
  const { svg } = await mermaid.render(id, code);
  root.innerHTML = svg;
  const el = root.querySelector("svg");
  if (el) {
    const vb = el.viewBox && el.viewBox.baseVal;
    if (vb && vb.width > 0 && vb.height > 0) {
      const targetW = Math.min(1200, Math.ceil(vb.width));
      const targetH = Math.ceil(targetW * (vb.height / vb.width));
      el.setAttribute("width", String(targetW));
      el.setAttribute("height", String(targetH));
      el.style.width = targetW + "px";
      el.style.height = targetH + "px";
      el.style.maxWidth = "none";
    }
  }
  await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
  const rect = root.getBoundingClientRect();
  return {
    width: Math.max(1, Math.ceil(rect.width)),
    height: Math.max(1, Math.ceil(rect.height)),
  };
};
</script>
</body>
</html>`;
}

async function main() {
  const [inputPath, outputDir, vendorDir, homeDir] = process.argv.slice(2);
  if (!inputPath || !outputDir || !vendorDir || !homeDir) {
    throw new Error("Usage: mermaid-render.mjs <input.json> <outputDir> <vendorDir> <homeDir>");
  }
  const spec = JSON.parse(readFileSync(inputPath, "utf8"));
  const diagrams = spec.diagrams ?? [];
  if (!diagrams.length) {
    console.log("[]");
    return;
  }

  const chromeBin = findChrome(homeDir);
  const mermaidJs = await ensureMermaid(vendorDir);
  const profileDir = mkdtempSync(join(tmpdir(), "herdr-mermaid-"));
  const harnessPath = join(profileDir, "harness.html");
  writeFileSync(harnessPath, harnessHtml(pathToFileURL(mermaidJs).href, spec.bg || "#18181b"));
  mkdirSync(outputDir, { recursive: true });

  let chromeProc = null;
  let cdp = null;
  try {
    const launched = await launchChrome(chromeBin, profileDir);
    chromeProc = launched.proc;
    const targets = await (await fetch(`http://127.0.0.1:${launched.port}/json/list`)).json();
    const page = targets.find((t) => t.type === "page") ?? targets[0];
    if (!page?.webSocketDebuggerUrl) throw new Error("No Chrome page target found");

    cdp = new CDP(page.webSocketDebuggerUrl);
    await cdp.send("Page.enable");
    await cdp.send("Runtime.enable");
    await cdp.send("Emulation.setDeviceMetricsOverride", {
      width: 1600,
      height: 1200,
      deviceScaleFactor: 2,
      mobile: false,
    });
    await cdp.send("Page.navigate", { url: pathToFileURL(harnessPath).href });

    // Wait for mermaid global to load.
    for (let i = 0; i < 100; i++) {
      const r = await cdp.send("Runtime.evaluate", {
        expression: "typeof window.mermaid !== 'undefined' && typeof window.renderMermaid === 'function'",
        returnByValue: true,
      });
      if (r.result?.value === true) break;
      await new Promise((r) => setTimeout(r, 50));
    }

    const themeCfg = {
      dark: Boolean(spec.dark),
      bg: spec.bg || "#18181b",
      fg: spec.fg || "#e4e4e7",
      accent: spec.accent || "#60a5fa",
      surface: spec.surface || "#27272a",
      border: spec.border || "#3f3f46",
    };

    const results = [];
    for (const item of diagrams) {
      try {
        const evalRes = await cdp.send("Runtime.evaluate", {
          expression: `window.renderMermaid(${JSON.stringify(item.code)}, ${JSON.stringify(themeCfg)})`,
          awaitPromise: true,
          returnByValue: true,
        });
        if (evalRes.exceptionDetails) {
          const msg = evalRes.exceptionDetails.exception?.description
            || evalRes.exceptionDetails.text
            || "Mermaid render error";
          results.push({ key: item.key, error: String(msg).split("\n")[0] });
          continue;
        }
        const { width, height } = evalRes.result.value;
        const shot = await cdp.send("Page.captureScreenshot", {
          format: "png",
          captureBeyondViewport: true,
          clip: { x: 0, y: 0, width, height, scale: 1 },
        });
        const file = join(outputDir, `${item.key}.png`);
        writeFileSync(file, Buffer.from(shot.data, "base64"));
        results.push({ key: item.key, file, width, height });
      } catch (err) {
        results.push({ key: item.key, error: String(err?.message ?? err).split("\n")[0] });
      }
    }
    console.log(JSON.stringify(results));
  } finally {
    cdp?.close();
    if (chromeProc) {
      try { chromeProc.kill("SIGKILL"); } catch { /* ignore */ }
    }
    try { rmSync(profileDir, { recursive: true, force: true }); } catch { /* ignore */ }
  }
}

main().catch((err) => {
  console.error(String(err?.message ?? err));
  process.exit(1);
});
