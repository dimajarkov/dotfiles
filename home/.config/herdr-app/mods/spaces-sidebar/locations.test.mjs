import test from "node:test";
import assert from "node:assert/strict";
import { functionsFrom } from "../../../../docs/tests/mod-view.mjs";

const { spaceLocations } = functionsFrom(new URL("./main.js", import.meta.url), { model: {}, View: class {} }, ["spaceLocations"]);

// The rule spaceLocations() replaces, one space at a time: its first terminal's live folder, else
// where it was made.
function place(s, ps) {
  const tabs = new Set((s.tabs ?? []).map((c) => c.id));
  return ps.find((p) => tabs.has(p.tab) && p.cwd)?.cwd || s.folder;
}

test("one pass over the panes places every space as the per-space rule did", () => {
  const sp = [
    { id: "a", folder: "/made/a", tabs: [{ id: "a1" }, { id: "a2" }] },
    { id: "host/b", machine: "host", folder: "/made/b", tabs: [{ id: "host/b1" }] },
    { id: "c", folder: "/made/c", tabs: [{ id: "c1" }] },
    { id: "d", tabs: [] },
    { id: "e", folder: "/made/e" },
  ];
  const ps = [
    { tab: "a2", cwd: "/live/a2" }, // a's second tab comes first in pane order: it wins
    { tab: "a1", cwd: "/live/a1" },
    { tab: "host/b1", cwd: "" },
    { tab: "host/b1", cwd: "/live/b" },
    { tab: "c1" }, // no live folder: c stays where it was made
    { tab: "gone", cwd: "/elsewhere" },
  ];
  const { spaceByTab, locations } = spaceLocations(sp, ps);
  for (const s of sp) {
    const cwd = place(s, ps);
    assert.equal(locations.get(s.id).cwd, cwd, s.id);
    assert.equal(locations.get(s.id).key, JSON.stringify([s.machine ?? null, cwd]), s.id);
  }
  assert.equal(spaceByTab.get("host/b1"), "host/b");
  assert.equal(spaceByTab.has("gone"), false);
});
