// Cmd-click (Ctrl-click) on a localhost/loopback URL in a remote Herdr terminal:
// opens (or reuses) a lightweight SSH ControlMaster port forward to that machine and opens
// the forwarded URL in the local browser. Local terminals pass through untouched.

import { exec, hc, notify, window as win } from "herdr";
import {
  controlSocketPath,
  forwardSpec,
  parseLoopbackUrl,
  parseMasterPid,
  parseSshTarget,
  preferredLocalPort,
  rewriteLocalUrl,
} from "./url.js";

const STORAGE_KEY = "herdr.remote-localhost.forwards.v1";
const SSH_TIMEOUT_MS = 12_000;
const SHORT_TIMEOUT_MS = 5_000;
const MAX_PORT_RETRIES = 3;

const START_MASTER_SH = `
sock="$1"
log="$2"
shift 2
rm -f "$sock" "$log"
if ! ssh -M -S "$sock" -E "$log" -fN \
  -o BatchMode=yes \
  -o ConnectTimeout=8 \
  -o ServerAliveInterval=15 \
  -o ServerAliveCountMax=3 \
  -o ControlPersist=4h \
  "$@" </dev/null >/dev/null 2>&1; then
  cat "$log" >&2 2>/dev/null || true
  exit 1
fi
`;

// Checks whether a preferred port is free on BOTH 127.0.0.1 and ::1; otherwise picks an
// ephemeral port that is free on both IPv4 and IPv6 loopback interfaces.
const PICK_FREE_PORT_PY = `
import socket, sys

def can_bind(port):
    sockets = []
    try:
        for family, addr in ((socket.AF_INET, "127.0.0.1"), (socket.AF_INET6, "::1")):
            try:
                s = socket.socket(family, socket.SOCK_STREAM)
            except OSError:
                continue
            sockets.append(s)
            if family == socket.AF_INET6 and hasattr(socket, "IPV6_V6ONLY"):
                try:
                    s.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1)
                except OSError:
                    pass
            s.bind((addr, port))
        return True
    except OSError:
        return False
    finally:
        for s in sockets:
            try:
                s.close()
            except OSError:
                pass

preferred = int(sys.argv[1]) if len(sys.argv) > 1 else 0
if 1024 <= preferred <= 65535 and can_bind(preferred):
    print(preferred)
    sys.exit(0)

for _ in range(32):
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
        probe.bind(("127.0.0.1", 0))
        candidate = probe.getsockname()[1]
    if can_bind(candidate):
        print(candidate)
        sys.exit(0)

sys.exit(1)
`;

function storage() {
  if (typeof localStorage !== "undefined") return localStorage;
  return globalThis.localStorage ?? null;
}

function loadForwards() {
  try {
    const raw = storage()?.getItem(STORAGE_KEY);
    if (!raw) return {};
    const parsed = JSON.parse(raw);
    return parsed && typeof parsed === "object" ? parsed : {};
  } catch {
    return {};
  }
}

function saveForwards(map) {
  try {
    storage()?.setItem(STORAGE_KEY, JSON.stringify(map));
  } catch {
    // Ignore storage errors; tunnel still works without persistence.
  }
}

async function resolveMachineTarget(machineName) {
  const res = await hc(["machine", "ls", "--json"]);
  if (res.code !== 0) {
    throw new Error(res.stderr?.trim() || "Failed to list herdr-core machines.");
  }
  const data = JSON.parse(res.stdout || "{}");
  const entry = (data.machines ?? []).find((m) => m.name === machineName);
  if (!entry) {
    throw new Error(`Machine "${machineName}" was not found in hc machine ls.`);
  }
  if (entry.via) {
    throw new Error(`Machine "${machineName}" uses a custom --via command rather than SSH.`);
  }
  const parsed = parseSshTarget(entry.target);
  if (!parsed) {
    throw new Error(`Machine "${machineName}" has an unsupported SSH target: ${entry.target ?? "(empty)"}.`);
  }
  return parsed;
}

async function checkMaster(sock, sshArgs, host) {
  const res = await exec("ssh", ["-S", sock, "-O", "check", ...sshArgs, host], {
    timeout: SHORT_TIMEOUT_MS,
  }).catch(() => null);
  if (!res || res.code !== 0) return null;
  return parseMasterPid(`${res.stdout}\n${res.stderr}`);
}

async function ensureMaster(machineName, sshArgs, host) {
  const sock = controlSocketPath(machineName);
  const existingPid = await checkMaster(sock, sshArgs, host);
  if (existingPid) return { sock, pid: existingPid, started: false };

  const log = sock.replace(/\.sock$/, ".log");
  const start = await exec(
    "/bin/sh",
    ["-c", START_MASTER_SH, "sh", sock, log, ...sshArgs, host],
    { timeout: SSH_TIMEOUT_MS }
  );
  if (start.code !== 0) {
    const detail = (start.stderr || start.stdout || "").trim();
    throw new Error(detail || `Could not open SSH tunnel master to ${machineName}.`);
  }

  const pid = await checkMaster(sock, sshArgs, host);
  if (!pid) {
    throw new Error(`SSH tunnel master to ${machineName} exited unexpectedly.`);
  }
  return { sock, pid, started: true };
}

async function pickFreeLocalPort(preferred) {
  const res = await exec("python3", ["-c", PICK_FREE_PORT_PY, String(preferred)], {
    timeout: SHORT_TIMEOUT_MS,
  });
  if (res.code !== 0) return null;
  const port = Number((res.stdout || "").trim());
  return Number.isInteger(port) && port >= 1024 && port <= 65535 ? port : null;
}

async function requestForward(sock, sshArgs, host, localPort, remoteHost, remotePort) {
  const spec = forwardSpec(localPort, remoteHost, remotePort);
  const res = await exec(
    "ssh",
    ["-S", sock, "-O", "forward", "-L", spec, ...sshArgs, host],
    { timeout: SHORT_TIMEOUT_MS }
  );
  return res.code === 0;
}

async function openInBrowser(url) {
  const platform = win()?.platform ?? "macos";
  if (platform === "windows") {
    return exec("cmd", ["/c", "start", "", url], { timeout: SHORT_TIMEOUT_MS });
  }
  if (platform === "linux") {
    return exec("xdg-open", [url], { timeout: SHORT_TIMEOUT_MS });
  }
  return exec("open", [url], { timeout: SHORT_TIMEOUT_MS });
}

export async function handleLink({ link, source }) {
  if (link?.kind !== "url" || !source?.machine) return "pass";

  const parsed = parseLoopbackUrl(link.url);
  if (!parsed) return "pass";

  const machineName = source.machine;

  try {
    const { host, sshArgs } = await resolveMachineTarget(machineName);
    const { sock, pid } = await ensureMaster(machineName, sshArgs, host);

    const forwards = loadForwards();
    const key = `${machineName}|${parsed.remoteHost}|${parsed.remotePort}`;
    const cached = forwards[key];

    let localPort = null;
    let reused = false;

    // 1. Reuse the previously assigned local port if the same ControlMaster is still alive.
    if (cached && cached.pid === pid && Number.isInteger(cached.localPort)) {
      const ok = await requestForward(
        sock,
        sshArgs,
        host,
        cached.localPort,
        parsed.remoteHost,
        parsed.remotePort
      );
      if (ok) {
        localPort = cached.localPort;
        reused = true;
      }
    }

    // 2. Otherwise pick a free local port (preferring the same port) and forward it.
    if (!localPort) {
      const preferred = preferredLocalPort(parsed.remotePort);
      for (let attempt = 0; attempt < MAX_PORT_RETRIES; attempt++) {
        const candidate = await pickFreeLocalPort(attempt === 0 ? preferred : 0);
        if (!candidate) break;
        const ok = await requestForward(
          sock,
          sshArgs,
          host,
          candidate,
          parsed.remoteHost,
          parsed.remotePort
        );
        if (ok) {
          localPort = candidate;
          break;
        }
      }
    }

    if (!localPort) {
      throw new Error(
        `Could not bind a local port to forward ${machineName}:${parsed.remotePort}.`
      );
    }

    forwards[key] = { pid, localPort, at: Date.now() };
    saveForwards(forwards);

    const targetUrl = rewriteLocalUrl(parsed, localPort);
    const openRes = await openInBrowser(targetUrl);
    if (openRes.code !== 0) {
      throw new Error(openRes.stderr?.trim() || `Failed to open ${targetUrl}.`);
    }

    if (!reused || localPort !== parsed.remotePort) {
      const remapped = localPort !== parsed.remotePort ? ` (local :${localPort})` : "";
      notify({
        title: `Tunneled ${machineName}:${parsed.remotePort}${remapped}`,
        body: targetUrl,
        level: "info",
        timeout: 3500,
      });
    }

    return "handled";
  } catch (err) {
    notify({
      title: `Remote localhost forward failed (${machineName})`,
      body: err instanceof Error ? err.message : String(err),
      level: "warning",
      timeout: 6000,
    });
    return "handled";
  }
}
