// Splits Markdown into native TextView blocks interspersed with:
//   - standalone relative raster images (`type: "image"`)
//   - GitHub-style alert callouts (`type: "alert"`, kinds: NOTE, TIP, IMPORTANT, WARNING, CAUTION)
//   - Mermaid fenced code blocks (`type: "mermaid"`)
// Keeps exact UTF-16 offsets and copies simple reference link definitions to text/alert blocks.

const RASTER = /\.(png|jpe?g|gif|webp|bmp|ico|icns|tiff?|hei[cf]|avif)$/i;
const SCHEME = /^[a-z][a-z\d+.-]*:/i;
const BLANK = /^[ \t]*$/;
const FENCE = /^ {0,3}(`{3,}|~{3,}|\${2,})/;
const HTML = /^ {0,3}(<!--|<!\[CDATA\[|<\?|<![a-z]|<(?:script|pre|style|textarea)(?=[ \t>]|$))/i;
const HTML_END = { "<!--": /-->/, "<![CDATA[": /\]\]>/, "<?": /\?>/ };
const RAW_HTML_END = /<\/(?:script|pre|style|textarea)>/i;
const PATH = String.raw`(?:<([^<>\\]+)>|((?:[^\s()<>\\]|\([^\s()<>\\]*\))+))`;
const TITLE = String.raw`(?:[ \t]+(?:"[^"\\]*"|'[^'\\]*'|\([^()\\]*\)))?`;
const IMAGE = new RegExp(String.raw`^!\[([^\[\]\\]*)\]\([ \t]*` + PATH + TITLE + String.raw`[ \t]*\)[ \t]*$`);
const DEFINITION = new RegExp(String.raw`^\[([A-Za-z0-9_.: -]{1,999})\]:[ \t]*` + PATH + TITLE + String.raw`[ \t]*$`);
const ALERT_START = /^ {0,3}>[ \t]*\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\][ \t]*(.*)$/i;
const QUOTE_LINE = /^ {0,3}> ?(.*)$/;
const MAX_IMAGES = 32;
const MAX_MERMAID = 24;
const SCAN_BUDGET_MS = 250;

function relativeRaster(destination) {
  if (SCHEME.test(destination) || /&(?:#\w+|[a-z][a-z0-9]+);/i.test(destination)) return null;
  let path = destination.split(/[?#]/, 1)[0];
  try { path = decodeURIComponent(path); } catch { /* leave literal % */ }
  if (SCHEME.test(path) || /^(?:\/|~\/)|[\\\u0000-\u001f\u007f]/.test(path) || !RASTER.test(path)) return null;
  return path;
}

export function scanMarkdownBlocks(display, { allowImages = true } = {}) {
  const hasImage = allowImages && display.includes("![");
  const hasAlert = display.includes("[!");
  const hasMermaid = /mermaid/i.test(display);
  if (!hasImage && !hasAlert && !hasMermaid) return null;

  // Split into line records with exact UTF-16 offsets.
  const lines = [];
  const breaks = /\r\n|\r|\n/g;
  let pos = 0;
  while (pos <= display.length) {
    const start = pos === 0 && display.charCodeAt(0) === 0xfeff ? 1 : pos;
    const m = breaks.exec(display);
    const end = m ? m.index : display.length;
    const next = m ? breaks.lastIndex : display.length;
    lines.push({ start, end, next, text: display.slice(start, end) });
    if (!m) break;
    pos = next;
  }

  const special = [];
  const definitions = [];
  const deadline = performance.now() + SCAN_BUDGET_MS;
  let fence = null;
  let htmlEnd = null;
  let imageCount = 0;
  let mermaidCount = 0;

  for (let i = 0; i < lines.length; i++) {
    if ((i & 511) === 0 && performance.now() >= deadline) return null;
    const line = lines[i];
    const text = line.text;

    if (htmlEnd) {
      if (htmlEnd.test(text)) htmlEnd = null;
      continue;
    }

    const fenceLine = FENCE.exec(text);
    if (fenceLine) {
      const marker = fenceLine[1];
      const rest = text.slice(fenceLine[0].length);
      if (fence) {
        if (marker[0] === fence[0] && marker.length >= fence.length && BLANK.test(rest)) {
          fence = null;
        }
        continue;
      }
      // Opening fence.
      if (marker[0] === "~" || !rest.includes(marker[0])) {
        const info = rest.trim().split(/\s+/)[0]?.toLowerCase() ?? "";
        if ((marker[0] === "`" || marker[0] === "~") && info === "mermaid" && mermaidCount < MAX_MERMAID) {
          // Find closing fence.
          let closeIdx = -1;
          for (let j = i + 1; j < lines.length; j++) {
            const cm = FENCE.exec(lines[j].text);
            if (cm && cm[1][0] === marker[0] && cm[1].length >= marker.length && BLANK.test(lines[j].text.slice(cm[0].length))) {
              closeIdx = j;
              break;
            }
          }
          if (closeIdx > i) {
            const code = lines.slice(i + 1, closeIdx).map((l) => l.text).join("\n");
            if (code.trim()) {
              special.push({ type: "mermaid", start: line.start, end: lines[closeIdx].end, code });
              mermaidCount++;
            }
            i = closeIdx;
            continue;
          }
        }
        fence = marker;
        continue;
      }
    }
    if (fence) continue;

    if (BLANK.test(text)) continue;

    const html = HTML.exec(text);
    if (html) {
      const close = HTML_END[html[1].toUpperCase()] ?? (html[1].startsWith("<!") ? />/ : RAW_HTML_END);
      if (!close.test(text.slice(html[0].length))) htmlEnd = close;
      continue;
    }

    if (text.includes("[") && text.length <= 4096) {
      const def = DEFINITION.exec(text);
      if (def?.[1]?.trim()) {
        definitions.push(text);
        continue;
      }
    }

    // GitHub-style alert blockquote: > [!IMPORTANT]
    const prevBlank = i === 0 || BLANK.test(lines[i - 1].text);
    if (prevBlank && hasAlert) {
      const alertMatch = ALERT_START.exec(text);
      if (alertMatch) {
        const kind = alertMatch[1].toUpperCase();
        const bodyLines = [];
        if (alertMatch[2].trim()) bodyLines.push(alertMatch[2]);
        let endIdx = i;
        for (let j = i + 1; j < lines.length; j++) {
          const qm = QUOTE_LINE.exec(lines[j].text);
          if (!qm) break;
          bodyLines.push(qm[1]);
          endIdx = j;
        }
        const body = bodyLines.join("\n").trim();
        if (body) {
          special.push({ type: "alert", kind, start: line.start, end: lines[endIdx].end, body });
          i = endIdx;
          continue;
        }
      }
    }

    // Standalone relative raster image paragraph.
    if (hasImage && imageCount < MAX_IMAGES && prevBlank && text.startsWith("![")) {
      const nextBlank = i + 1 >= lines.length || BLANK.test(lines[i + 1].text);
      if (nextBlank) {
        const image = IMAGE.exec(text);
        if (image) {
          const path = relativeRaster(image[2] ?? image[3]);
          if (path) {
            special.push({ type: "image", start: line.start, end: line.end, path, alt: image[1].trim() });
            imageCount++;
          }
        }
      }
    }
  }

  if (!special.length || performance.now() >= deadline) return null;

  const prefix = definitions.length ? definitions.join("\n") + "\n\n" : "";
  const safePrefix = prefix.length * (special.length + 1) <= Math.max(display.length, 16384) ? prefix : "";

  const blocks = [];
  function appendText(start, end) {
    if (start >= end) return;
    const bom = start === 0 && display.charCodeAt(0) === 0xfeff ? 1 : 0;
    const slice = display.slice(start + bom, end);
    if (!slice.trim()) return;
    const text = display.slice(start, start + bom) + safePrefix + slice;
    blocks.push({ type: "text", start, end, text, prefixLength: safePrefix.length });
  }

  let cursor = 0;
  for (const item of special) {
    appendText(cursor, item.start);
    if (item.type === "alert") {
      blocks.push({ ...item, bodyText: safePrefix + item.body });
    } else {
      blocks.push(item);
    }
    cursor = item.end;
  }
  appendText(cursor, display.length);
  return blocks;
}
