import { View, div, svg } from "gpui-kit";
import { h_flex } from "gpui-base";
import {
  spaces,
  panes,
  focused,
  agents,
  theme,
  run,
  window,
  keys,
  shared,
  setShared,
  layout,
  layoutOptions,
} from "herdr";

const DEFAULT_COLOR = "ansi6";
const MARK = {
  ansi6: "#22a99a",
  ansi3: "#e3814f",
  ansi4: "#5b8def",
  ansi5: "#8b7cf6",
  ansi2: "#3fae6a",
  ansi1: "#d9649a",
};
const EMOJI = /^\p{Extended_Pictographic}(?:\uFE0F|\u200D\p{Extended_Pictographic})*/u;

const SIDEBAR = { id: "sidebar" };
const MARGIN = { id: "sheet-left-margin" };
const DEFAULT_SIDEBAR_WIDTH = 268;
const expanded = (width) => typeof width === "number" && width >= 160;
const railWidth = () => (window()?.platform === "macos" ? 76 : 44);
const sidebarMode = () => (layoutOptions().sidebar_button === "hide" ? "hide" : "rail");
const sidebarWidthKey = (name = shared("layout")) => JSON.stringify(["sidebar.width", name]);

function findNode(node, id) {
  if (node?.id === id) return node;
  for (const child of node?.children ?? []) {
    const found = findNode(child, id);
    if (found) return found;
  }
  return null;
}

function toggleSidebar() {
  const root = layout();
  const sidebar = findNode(root, SIDEBAR.id);
  if (!sidebar) return;
  const width = sidebar.size?.px ?? DEFAULT_SIDEBAR_WIDTH;
  if (sidebar.hidden || !expanded(width)) {
    const remembered = shared(sidebarWidthKey());
    run("layout.resize", {
      ...SIDEBAR,
      px: expanded(width) ? width : expanded(remembered) ? remembered : DEFAULT_SIDEBAR_WIDTH,
    });
    if (sidebar.hidden) {
      run("layout.show", SIDEBAR);
      run("layout.hide", MARGIN);
    }
    return;
  }
  setShared(sidebarWidthKey(), width);
  if (sidebarMode() === "hide") {
    run("layout.hide", SIDEBAR);
    run("layout.show", MARGIN);
  } else {
    run("layout.resize", { ...SIDEBAR, px: railWidth() });
  }
}

function markFill(t, color, letters) {
  const c = color ?? DEFAULT_COLOR;
  if (/^#[0-9a-f]{6}$/i.test(c)) return c;
  return letters ? (MARK[c] ?? t[c] ?? MARK[DEFAULT_COLOR]) : (t[c] ?? t[DEFAULT_COLOR]);
}

function folderForSpace(spaceId) {
  if (!spaceId) return null;
  const raw = shared("space.folders");
  if (!Array.isArray(raw?.root)) return null;
  for (const entry of raw.root) {
    if (
      entry &&
      typeof entry === "object" &&
      Array.isArray(entry.spaces) &&
      entry.spaces.includes(spaceId)
    ) {
      const name = String(entry.name ?? "").replace(/\s+/g, " ").trim();
      if (name) return name;
    }
  }
  return null;
}

function formatShortcut(shortcut, mac) {
  const labels = mac
    ? { control: "⌃", alt: "⌥", shift: "⇧", platform: "⌘", function: "Fn" }
    : { control: "Ctrl", alt: "Alt", shift: "⇧", platform: "Super", function: "Fn" };
  const modifier = new Map([
    ["ctrl", "control"],
    ["alt", "alt"],
    ["shift", "shift"],
    ["fn", "function"],
    ["cmd", "platform"],
    ["super", "platform"],
    ["win", "platform"],
    ["secondary", mac ? "platform" : "control"],
  ]);
  const keyLabels = new Map([
    ...Object.entries(labels),
    ["escape", "Esc"],
    ["pageup", "Page Up"],
    ["pagedown", "Page Down"],
  ]);
  const lowerAscii = (text) => text.replace(/[A-Z]/g, (letter) => letter.toLowerCase());

  return (shortcut ?? "")
    .split(/\p{White_Space}+/u)
    .filter(Boolean)
    .map((stroke) => {
      const parts = stroke.split("-");
      const held = new Set();
      let key;
      for (let i = 0; i < parts.length; i++) {
        const part = parts[i];
        const lower = lowerAscii(part);
        const mod = modifier.get(lower);
        if (mod) {
          held.add(mod);
        } else if (i === parts.length - 1) {
          if (/^[A-Z]$/.test(part)) held.add("shift");
          key = lower;
        } else if (parts[i + 1] === "" && stroke.endsWith("-")) {
          key = "-";
          break;
        } else if (parts[i + 1].length > 1 && parts[i + 1].startsWith(">")) {
          key = part;
          i++;
        } else {
          return stroke;
        }
      }
      if (key === undefined) {
        key = ["shift", "control", "alt", "platform", "function"].find((mod) => held.has(mod));
        if (key === undefined) return stroke;
        held.delete(key);
      }
      const first = [...key][0] ?? "";
      const label = keyLabels.get(key) ?? first.toUpperCase() + key.slice(first.length);
      return [
        ...Object.keys(labels)
          .filter((mod) => held.has(mod))
          .map((mod) => labels[mod]),
        label,
      ].join(mac ? "" : " ");
    })
    .join(", ");
}

function spaceAvatar(name) {
  const trimmed = String(name ?? "").trim();
  const emoji = EMOJI.exec(trimmed)?.[0];
  if (emoji) return emoji;
  const first = [...trimmed][0];
  return first ? first.toUpperCase() : "?";
}

function focusedPath(space) {
  const focus = focused();
  const focusedPane =
    (focus?.pane ? panes().find((p) => p.pane === focus.pane) : null) ??
    panes().find((p) => p.focused);
  if (focusedPane?.mod === "file-editor") {
    const shown = (shared("file-editor.shown") ?? {})[focusedPane.tab];
    if (shown?.path) return { path: shown.path, isFile: true };
  }
  const dir = focus?.cwd || focusedPane?.cwd || space?.folder || null;
  return dir ? { path: dir, isFile: false } : null;
}

export default class SpaceStatus extends View {
  hint() {
    const b = keys().find((k) => k.section === "global" && k.action === "app.palette");
    const key = formatShortcut(b?.keys, window()?.platform === "macos");
    return key ? `${key}  commands` : "commands";
  }

  render() {
    const t = theme();
    const space = spaces().find((s) => s.active);
    const folder = folderForSpace(space?.id);
    const letters = layoutOptions().space_marks !== "color";
    const fill = markFill(t, (shared("space.colors") ?? {})[space?.id], letters);
    const rawName = space?.name ?? "No space";
    const emoji = !letters ? EMOJI.exec(rawName)?.[0] : null;
    const spaceName = emoji ? rawName.slice(emoji.length).trimStart() : rawName;

    const allAgents = agents();
    const spaceAgents = space ? allAgents.filter((a) => a.space === space.id) : [];
    const blocked = allAgents.filter((a) => a.status === "blocked").length;
    const target = focusedPath(space);

    const mark = letters
      ? h_flex()
          .size(15)
          .flex_none()
          .rounded(4)
          .bg(fill)
          .items_center()
          .justify_center()
          .text_size(9.5)
          .font_bold()
          .text_color("#ffffff")
          .child(spaceAvatar(rawName))
      : emoji
        ? div().flex_none().text_size(12).child(emoji)
        : div().size(8).flex_none().rounded(4).bg(fill);

    return h_flex()
      .id("space-status-bar")
      .size_full()
      .px(12)
      .gap(12)
      .items_center()
      .bg(t.chrome)
      .text_size(11.8)
      .text_color(t.muted)
      .child(
        h_flex()
          .id("space-status-context")
          .h(20)
          .px(6)
          .gap(6)
          .min_w(0)
          .flex_initial()
          .items_center()
          .rounded(5)
          .hover((s) => s.bg(t.hover).text_color(t.foreground))
          .tooltip("Toggle sidebar")
          .on_click(toggleSidebar)
          .when(Boolean(space?.machine), (el) =>
            el
              .child(
                h_flex()
                  .gap(4)
                  .flex_none()
                  .items_center()
                  .text_color(t.dim)
                  .child(svg("mods/workspace-chrome/server.svg").size(12))
                  .child(space.machine),
              )
              .child(div().flex_none().text_color(t.dim).child("/")),
          )
          .when(Boolean(folder), (el) =>
            el
              .child(div().min_w(0).truncate().text_color(t.muted).child(folder))
              .child(div().flex_none().text_color(t.dim).child("/")),
          )
          .child(mark)
          .child(div().min_w(0).truncate().font_medium().text_color(t.foreground).child(spaceName)),
      )
      .when(Boolean(space?.branch), (el) =>
        el.child(
          h_flex()
            .gap(5)
            .flex_none()
            .items_center()
            .text_color(t.dim)
            .child(svg("mods/workspace-chrome/branch.svg").size(12))
            .child(space.branch),
        ),
      )
      .when(Boolean(target), (el) =>
        el.child(
          h_flex()
            .id("space-status-path")
            .gap(5)
            .flex_1()
            .min_w(0)
            .items_center()
            .text_color(t.dim)
            .tooltip(target.path)
            .when(target.isFile, (row) => row.child(svg("mods/files/file.svg").size(12).flex_none()))
            .child(div().flex_1().min_w(0).truncate().child(target.path)),
        ),
      )
      .when(!target, (el) => el.child(div().flex_1()))
      .when(spaceAgents.length > 0 || blocked > 0, (el) =>
        el.child(
          h_flex()
            .gap(6)
            .flex_none()
            .items_center()
            .child(div().size(6).rounded(3).bg(blocked > 0 ? t.blocked : t.dim))
            .child(`${spaceAgents.length} ${spaceAgents.length === 1 ? "agent" : "agents"}`)
            .when(blocked > 0, (row) =>
              row.child(div().text_color(t.blocked).child(`· ${blocked} ${blocked === 1 ? "needs" : "need"} you`)),
            ),
        ),
      )
      .child(
        div()
          .id("space-status-palette")
          .flex_none()
          .px(4)
          .rounded(4)
          .text_color(t.dim)
          .hover((s) => s.bg(t.hover).text_color(t.muted))
          .on_click(() => run("app.palette"))
          .child(this.hint()),
      );
  }
}
