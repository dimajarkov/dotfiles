// The keys of this mod's text fields: the section `mod:<name> > Input` of keys.json, plus any
// global `tab ...` leader chords that `ShellRoot` (`tab`) and `Input` (`tab -> input::Indent`)
// would otherwise intercept before they can bubble up to `global`.
//
// A text field (and the editor's text) binds keys of its own, Up, Down, Tab, Cmd+F, and passes
// nothing on: a binding has to sit as deep as the field to win. Up to Herdr 0.1.16 the section's
// name did that, read as the key context `mod == <name> > Input`. Since 0.1.17 a section's name
// is one literal mod name, so that section binds nothing by itself and Herdr says nothing about
// it (no keys.error).
//
// So the mod installs those keys itself (`cx.bind_keys`), under that context and with the same
// actions: Herdr runs a script's action as it runs one of keys.json, and the command arrives at
// `nextCommand()` (or Herdr's built-in command runner) as before. keys.json stays the one place
// to change them.
//
// Herdr drops every binding when keys.json changes, and puts back only its own. So the keys are
// installed again whenever `keys()` says anything else, in any section. A save of keys.json that
// changes nothing `keys()` shows (a space) drops them until the mod is loaded again.
import { keys } from "herdr";

// What was last installed, for every copy of this mod: the keymap is the app's, not a copy's.
let bound = null;

const sign = () => JSON.stringify(keys() ?? []);

// Pure helper: builds the GPUI bindings for a mod's `mod:<name> > Input` section and any global
// `tab ...` chords that would otherwise be swallowed by `ShellRoot` or `Input`.
export function buildBindings(name, entries, rootContext = null) {
  const rows = (entries ?? []).filter((k) => k && k.keys && typeof k.action === "string" && k.action);
  const inputSection = `mod:${name} > Input`;
  const modSection = `mod:${name}`;
  const modInput = rows.filter((k) => k.section === inputSection);
  const shadowed = new Set(
    rows
      .filter((k) => k.section === inputSection || k.section === modSection)
      .map((k) => k.keys.trim().toLowerCase()),
  );
  const globalTabChords = rows.filter(
    (k) => k.section === "global" && /^tab\s+/i.test(k.keys.trim()) && !shadowed.has(k.keys.trim().toLowerCase()),
  );

  const list = [];
  if (rootContext) {
    for (const k of globalTabChords) {
      list.push({ keystroke: k.keys, action: k.action, context: rootContext });
      list.push({ keystroke: k.keys, action: k.action, context: `${rootContext} > Input` });
    }
  } else {
    for (const k of globalTabChords) {
      list.push({ keystroke: k.keys, action: k.action, context: `mod == ${name} > Input` });
    }
  }
  for (const k of modInput) {
    list.push({ keystroke: k.keys, action: k.action, context: `mod == ${name} > Input` });
  }
  return list;
}

// Installs the keys unless they are in already. Not from render(): see watch().
export function bind(name, cx, rootContext = null) {
  const all = sign();
  if (all === bound) return;
  const list = buildBindings(name, keys(), rootContext);
  try {
    if (list.length) cx.bind_keys(list);
    bound = all;
  } catch (e) {
    console.log(`${name}: the keys of mod:${name} > Input were not installed: ${e}`);
    bound = all; // not tried again until keys.json changes: the same list would fail the same way
  }
}

// From render(), which may not bind: installs them again a step later when keys.json changed.
// The step is a sleep, not `await null`: that continuation waits in the job queue every mod
// shares and can run under another mod, whose bindings these would then be, dropped when it
// reloads. A sleep resumes as this mod.
export function watch(name, cx, rootContext = null) {
  if (sign() === bound) return;
  cx.spawn(async (cx) => { await cx.sleep(0); bind(name, cx, rootContext); });
}
