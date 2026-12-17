import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { registerHooks } from "node:module";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";

const calls = {
  exec: [],
  hc: [],
  notify: [],
};

let execHandler = async () => ({ code: 0, stdout: "", stderr: "" });
let hcHandler = async () => ({ code: 0, stdout: JSON.stringify({ machines: [] }), stderr: "" });

globalThis.__herdrMock = {
  exec: async (cmd, args, opts) => {
    calls.exec.push({ cmd, args, opts });
    return execHandler(cmd, args, opts);
  },
  hc: async (args) => {
    calls.hc.push(args);
    return hcHandler(args);
  },
  notify: (payload) => {
    calls.notify.push(payload);
    return "n1";
  },
  window: () => ({ platform: "macos" }),
};

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (specifier === "herdr") {
      return {
        url: "data:text/javascript,export const exec=(...a)=>globalThis.__herdrMock.exec(...a);export const hc=(...a)=>globalThis.__herdrMock.hc(...a);export const notify=(...a)=>globalThis.__herdrMock.notify(...a);export const window=(...a)=>globalThis.__herdrMock.window(...a);",
        shortCircuit: true,
      };
    }
    return nextResolve(specifier, context);
  },
});

const root = resolve(import.meta.dirname, "..");
const modDir = resolve(root, "home/.config/herdr-app/mods/remote-localhost");
const {
  parseLoopbackUrl,
  rewriteLocalUrl,
  preferredLocalPort,
  parseSshTarget,
  controlSocketPath,
  parseMasterPid,
  forwardSpec,
} = await import(pathToFileURL(resolve(modDir, "url.js")).href);
const { handleLink } = await import(pathToFileURL(resolve(modDir, "link.js")).href);

function resetMocks() {
  calls.exec.length = 0;
  calls.hc.length = 0;
  calls.notify.length = 0;
  const store = new Map();
  globalThis.localStorage = {
    getItem: (k) => (store.has(k) ? store.get(k) : null),
    setItem: (k, v) => store.set(k, String(v)),
    removeItem: (k) => store.delete(k),
  };
}

test("parseLoopbackUrl handles localhost, 127.0.0.1, 0.0.0.0, [::1], [::], default ports, and rejects external URLs", () => {
  const a = parseLoopbackUrl("http://localhost:3000/app?x=1#top");
  assert.equal(a.remoteHost, "localhost");
  assert.equal(a.remotePort, 3000);
  assert.equal(a.displayHost, "localhost");
  assert.equal(rewriteLocalUrl(a, 3000), "http://localhost:3000/app?x=1#top");
  assert.equal(rewriteLocalUrl(a, 45678), "http://localhost:45678/app?x=1#top");

  const b = parseLoopbackUrl("http://0.0.0.0:5173/");
  assert.equal(b.remoteHost, "localhost");
  assert.equal(b.displayHost, "localhost");
  assert.equal(rewriteLocalUrl(b, 5173), "http://localhost:5173/");

  const c = parseLoopbackUrl("http://127.0.0.1:8080/health");
  assert.equal(c.remoteHost, "127.0.0.1");
  assert.equal(c.displayHost, "127.0.0.1");
  assert.equal(rewriteLocalUrl(c, 9090), "http://127.0.0.1:9090/health");

  const d = parseLoopbackUrl("http://[::1]:4000/test");
  assert.equal(d.remoteHost, "[::1]");
  assert.equal(d.displayHost, "[::1]");
  assert.equal(rewriteLocalUrl(d, 4000), "http://[::1]:4000/test");

  const e = parseLoopbackUrl("https://localhost/login");
  assert.equal(e.remotePort, 443);
  assert.equal(preferredLocalPort(e.remotePort), 8443);
  assert.equal(rewriteLocalUrl(e, 8443), "https://localhost:8443/login");

  assert.equal(parseLoopbackUrl("https://localhost.example.com:3000"), null);
  assert.equal(parseLoopbackUrl("https://github.com/herdrdev/herdr-core"), null);
  assert.equal(parseLoopbackUrl("ws://localhost:3000"), null);
});

test("parseSshTarget parses aliases, user@host, host:port, IPv6, and rejects option injection", () => {
  assert.deepEqual(parseSshTarget("yuri-herdr"), { host: "yuri-herdr", sshArgs: [] });
  assert.deepEqual(parseSshTarget("ci@10.0.0.7"), { host: "ci@10.0.0.7", sshArgs: [] });
  assert.deepEqual(parseSshTarget("ci@10.0.0.7:2222"), { host: "ci@10.0.0.7", sshArgs: ["-p", "2222"] });
  assert.deepEqual(parseSshTarget("ci@[2001:db8::1]:2222"), {
    host: "ci@2001:db8::1",
    sshArgs: ["-p", "2222"],
  });
  assert.equal(parseSshTarget("-oProxyCommand=evil"), null);
  assert.equal(parseSshTarget("host with spaces"), null);
  assert.equal(parseSshTarget(""), null);
});

test("controlSocketPath stays short and parseMasterPid extracts OpenSSH master PID", () => {
  const sock = controlSocketPath("very-long-machine-name-with-lots-of-characters-on-tailscale");
  assert.ok(sock.startsWith("/tmp/hc-fwd-"));
  assert.ok(sock.endsWith(".sock"));
  assert.ok(sock.length < 64);
  assert.equal(parseMasterPid("Master running (pid=19849)\n"), 19849);
  assert.equal(parseMasterPid("Control socket connect(/tmp/x): No such file"), null);
  assert.equal(forwardSpec(3000, "localhost", 3000), "localhost:3000:localhost:3000");
});

test("mod.json and personal.json wire remote-localhost before cockpit-browser", () => {
  const modJson = JSON.parse(readFileSync(resolve(modDir, "mod.json"), "utf8"));
  assert.equal(modJson.place, "none");
  assert.equal(modJson.link_handlers[0].kind, "url");

  const layoutJson = JSON.parse(
    readFileSync(resolve(root, "home/.config/herdr-app/layouts/personal.json"), "utf8"),
  );
  assert.ok(Array.isArray(layoutJson.link_handlers));
  const idx = layoutJson.link_handlers.indexOf("remote-localhost");
  const cockpitIdx = layoutJson.link_handlers.indexOf("cockpit-browser");
  assert.ok(idx !== -1, "remote-localhost must be listed in personal.json link_handlers");
  assert.ok(idx < cockpitIdx, "remote-localhost should precede cockpit-browser");
});

test("handleLink passes through local terminal clicks and non-loopback remote URLs", async () => {
  resetMocks();
  const localRes = await handleLink({
    link: { kind: "url", raw: "http://localhost:3000", url: "http://localhost:3000" },
    source: { terminal: "t1", machine: null, cwd: "/tmp", pane: "p1", tab: "tb1", space: "s1" },
  });
  assert.equal(localRes, "pass");
  assert.equal(calls.exec.length, 0);

  const externalRes = await handleLink({
    link: { kind: "url", raw: "https://example.com", url: "https://example.com" },
    source: { terminal: "yuri-herdr/t1", machine: "yuri-herdr", cwd: "/tmp", pane: "p1", tab: "tb1", space: "s1" },
  });
  assert.equal(externalRes, "pass");
  assert.equal(calls.exec.length, 0);
});

test("handleLink opens SSH ControlMaster, forwards port, opens browser, and reuses cached port on second click", async () => {
  resetMocks();
  let masterRunning = false;
  hcHandler = async () => ({
    code: 0,
    stdout: JSON.stringify({
      machines: [{ name: "yuri-herdr", target: "yuri-herdr", via: false, state: "connected" }],
    }),
    stderr: "",
  });
  execHandler = async (cmd, args) => {
    if (cmd === "ssh" && args.includes("-O") && args.includes("check")) {
      return masterRunning
        ? { code: 0, stdout: "", stderr: "Master running (pid=4242)\n" }
        : { code: 255, stdout: "", stderr: "No such file\n" };
    }
    if (cmd === "/bin/sh") {
      masterRunning = true;
      return { code: 0, stdout: "", stderr: "" };
    }
    if (cmd === "python3") {
      // Simulate local port 3000 busy, returning fallback 54321
      return { code: 0, stdout: "54321\n", stderr: "" };
    }
    if (cmd === "ssh" && args.includes("-O") && args.includes("forward")) {
      return { code: 0, stdout: "", stderr: "" };
    }
    if (cmd === "open") {
      return { code: 0, stdout: "", stderr: "" };
    }
    throw new Error(`Unexpected exec: ${cmd} ${args.join(" ")}`);
  };

  const click = {
    link: { kind: "url", raw: "http://localhost:3000/dashboard", url: "http://localhost:3000/dashboard" },
    source: { terminal: "yuri-herdr/t2", machine: "yuri-herdr", cwd: "/app", pane: "p2", tab: "tb2", space: "s2" },
  };

  const first = await handleLink(click);
  assert.equal(first, "handled");
  const openCalls1 = calls.exec.filter((c) => c.cmd === "open");
  assert.equal(openCalls1.length, 1);
  assert.equal(openCalls1[0].args[0], "http://localhost:54321/dashboard");

  // Second click should reuse cached port 54321 without invoking python3 port picker again
  calls.exec.length = 0;
  const second = await handleLink(click);
  assert.equal(second, "handled");
  assert.equal(calls.exec.filter((c) => c.cmd === "python3").length, 0);
  const openCalls2 = calls.exec.filter((c) => c.cmd === "open");
  assert.equal(openCalls2.length, 1);
  assert.equal(openCalls2[0].args[0], "http://localhost:54321/dashboard");
});
