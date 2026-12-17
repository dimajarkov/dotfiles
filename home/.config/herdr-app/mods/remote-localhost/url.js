// Pure URL, SSH target, and tunnel path helpers for the `remote-localhost` link handler mod.
// Kept free of `herdr` imports and WHATWG `URL` globals so it works identically in Herdr's
// QuickJS runtime and in Node unit tests.

const LOOPBACK_URL_RE =
  /^(https?):\/\/([^/?#@]*@)?(localhost|127\.0\.0\.1|0\.0\.0\.0|\[::1\]|\[::\])(?::(\d+))?([/?#].*)?$/i;

/**
 * Parse a clicked HTTP(S) loopback URL.
 * Returns null if the URL is not HTTP(S) or does not target a loopback/wildcard host.
 */
export function parseLoopbackUrl(rawUrl) {
  if (typeof rawUrl !== "string") return null;
  const trimmed = rawUrl.trim();
  const match = LOOPBACK_URL_RE.exec(trimmed);
  if (!match) return null;

  const protocol = `${match[1].toLowerCase()}:`;
  const userinfo = match[2] ?? "";
  const hostLower = match[3].toLowerCase();
  const portStr = match[4];
  const tail = match[5] ?? "";

  const remotePort = portStr ? Number(portStr) : protocol === "https:" ? 443 : 80;
  if (!Number.isInteger(remotePort) || remotePort < 1 || remotePort > 65535) return null;

  const remoteHost =
    hostLower === "127.0.0.1"
      ? "127.0.0.1"
      : hostLower === "[::1]"
        ? "[::1]"
        : "localhost";

  const displayHost =
    hostLower === "127.0.0.1"
      ? "127.0.0.1"
      : hostLower === "[::1]"
        ? "[::1]"
        : "localhost";

  return {
    raw: trimmed,
    protocol,
    userinfo,
    hostLower,
    remoteHost,
    remotePort,
    displayHost,
    tail,
  };
}

/**
 * Rewrite a parsed loopback URL to point to the forwarded local port while preserving
 * scheme, credentials, path, query string, and hash fragment.
 */
export function rewriteLocalUrl(parsed, localPort) {
  const isDefault =
    (parsed.protocol === "http:" && localPort === 80) ||
    (parsed.protocol === "https:" && localPort === 443);
  const portPart = isDefault ? "" : `:${localPort}`;
  return `${parsed.protocol}//${parsed.userinfo}${parsed.displayHost}${portPart}${parsed.tail}`;
}

/**
 * Choose the preferred local port for a remote port.
 * Non-root users on macOS/Linux cannot bind privileged ports (< 1024), so those map to +8000.
 */
export function preferredLocalPort(remotePort) {
  return remotePort >= 1024 ? remotePort : remotePort + 8000;
}

/**
 * Parse a `herdr-core` machine SSH target (such as `yuri-herdr`, `user@10.0.0.7`,
 * `user@10.0.0.7:2222`, or `user@[2001:db8::1]:2222`) into ssh arguments and host.
 */
export function parseSshTarget(target) {
  if (typeof target !== "string") return null;
  const trimmed = target.trim();
  if (!trimmed || /\s/.test(trimmed) || trimmed.startsWith("-")) return null;

  // Bracketed IPv6 with optional user@ and optional :port
  const ipv6Match = /^(?:([^@]+)@)?\[([^\]]+)\](?::(\d+))?$/.exec(trimmed);
  if (ipv6Match) {
    const [, user, addr, port] = ipv6Match;
    if (!addr || addr.startsWith("-")) return null;
    if (port && (Number(port) < 1 || Number(port) > 65535)) return null;
    const host = user ? `${user}@${addr}` : addr;
    return { host, sshArgs: port ? ["-p", port] : [] };
  }

  // Standard host or user@host with optional :port (only if a single colon is present)
  const colonIdx = trimmed.lastIndexOf(":");
  if (colonIdx !== -1 && trimmed.indexOf(":") === colonIdx) {
    const hostPart = trimmed.slice(0, colonIdx);
    const portPart = trimmed.slice(colonIdx + 1);
    if (!hostPart || hostPart.startsWith("-") || !/^\d+$/.test(portPart)) return null;
    const portNum = Number(portPart);
    if (portNum < 1 || portNum > 65535) return null;
    return { host: hostPart, sshArgs: ["-p", portPart] };
  }

  return { host: trimmed, sshArgs: [] };
}

/**
 * Deterministic short Unix socket path under /tmp for an SSH ControlMaster.
 * Kept compact to stay comfortably under macOS's 104-byte sockaddr_un.sun_path limit.
 */
export function controlSocketPath(machineName) {
  const name = String(machineName ?? "remote");
  let hash = 2166136261;
  for (let i = 0; i < name.length; i++) {
    hash ^= name.charCodeAt(i);
    hash = Math.imul(hash, 16777619);
  }
  const hex = (hash >>> 0).toString(16).padStart(8, "0");
  const slug = name.replace(/[^a-zA-Z0-9_-]/g, "_").slice(0, 20) || "remote";
  return `/tmp/hc-fwd-${slug}-${hex}.sock`;
}

/**
 * Extract the master PID from OpenSSH `ssh -O check` output (e.g. `Master running (pid=19849)`).
 */
export function parseMasterPid(output) {
  const match = /\bpid=(\d+)\b/.exec(String(output ?? ""));
  return match ? Number(match[1]) : null;
}

/**
 * Format the SSH `-L` forward specification targeting a remote loopback endpoint.
 */
export function forwardSpec(localPort, remoteHost, remotePort) {
  return `localhost:${localPort}:${remoteHost}:${remotePort}`;
}
