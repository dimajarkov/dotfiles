import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { registerHooks } from "node:module";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (specifier === "herdr") {
      return { url: "data:text/javascript,export function keys(){return [];}", shortCircuit: true };
    }
    return nextResolve(specifier, context);
  },
});

const root = resolve(import.meta.dirname, "..");
const { buildBindings } = await import(pathToFileURL(resolve(root, "home/.config/herdr-app/mods/file-editor/fieldkeys.js")).href);
const { insertTab } = await import(pathToFileURL(resolve(root, "home/.config/herdr-app/mods/file-editor/edit.js")).href);

function flattenKeysJson(raw) {
  const out = [];
  for (const [section, map] of Object.entries(raw)) {
    for (const [keys, action] of Object.entries(map)) {
      if (typeof action === "string") out.push({ section, keys, action });
    }
  }
  return out;
}

test("file-editor forwards global tab navigation and zoom chords into FileEditor and FileEditor > Input", () => {
  const keysJson = JSON.parse(readFileSync(resolve(root, "home/.config/herdr-app/keys.json"), "utf8"));
  const entries = flattenKeysJson(keysJson);
  const bindings = buildBindings("file-editor", entries, "FileEditor");

  const expected = [
    ["tab f", "pane.zoom"],
    ["tab l", "pane.go:left"],
    ["tab j", "pane.go:down"],
    ["tab k", "pane.go:up"],
    ["tab ;", "pane.go:right"],
    ["tab left", "pane.go:left"],
    ["tab down", "pane.go:down"],
    ["tab up", "pane.go:up"],
    ["tab right", "pane.go:right"],
    ["tab h", "pane.split:right"],
    ["tab v", "pane.split:down"],
    ["tab x", "pane.close"],
  ];

  for (const [keystroke, action] of expected) {
    assert.ok(
      bindings.some((b) => b.keystroke === keystroke && b.action === action && b.context === "FileEditor"),
      `missing FileEditor binding for ${keystroke} -> ${action}`,
    );
    assert.ok(
      bindings.some((b) => b.keystroke === keystroke && b.action === action && b.context === "FileEditor > Input"),
      `missing FileEditor > Input binding for ${keystroke} -> ${action}`,
    );
  }

  assert.ok(
    bindings.some((b) => b.keystroke === "tab tab" && b.action === "file-editor.tab" && b.context === "mod == file-editor > Input"),
    "missing tab tab -> file-editor.tab binding",
  );

  // Global non-tab bindings (like cmd-d / cmd-b) must not be copied into Input context where they'd shadow mod:file-editor.
  assert.equal(
    bindings.some((b) => b.keystroke === "cmd-d" && b.action === "pane.split:right"),
    false,
  );
});

test("mod-specific tab overrides shadow global tab chords", () => {
  const entries = [
    { section: "global", keys: "tab f", action: "pane.zoom" },
    { section: "mod:file-editor > Input", keys: "tab f", action: "file-editor.custom" },
  ];
  const bindings = buildBindings("file-editor", entries, "FileEditor");
  assert.deepEqual(bindings, [
    { keystroke: "tab f", action: "file-editor.custom", context: "mod == file-editor > Input" },
  ]);
});

test("insertTab inserts spaces or hard tabs and indents multiline selections", () => {
  assert.deepEqual(
    insertTab("hello", { start: 0, end: 0 }, { size: 2, hard: false }),
    { range: { start: 0, end: 0 }, insert: "  ", select: { start: 2, end: 2 } },
  );
  assert.deepEqual(
    insertTab("hello", { start: 0, end: 0 }, { size: 4, hard: true }),
    { range: { start: 0, end: 0 }, insert: "\t", select: { start: 1, end: 1 } },
  );
  assert.deepEqual(
    insertTab("one\ntwo\nthree", { start: 1, end: 6 }, { size: 2, hard: false }),
    { range: { start: 0, end: 7 }, insert: "  one\n  two", select: { start: 0, end: 11 } },
  );
});
