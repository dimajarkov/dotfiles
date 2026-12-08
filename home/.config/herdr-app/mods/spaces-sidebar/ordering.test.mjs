import test from "node:test";
import assert from "node:assert/strict";
import { functionsFrom, view } from "../../../../docs/tests/mod-view.mjs";

function setup({ root, projects = {}, live, panes: paneList = () => [] }) {
  const source = name => new URL(name, import.meta.url);
  const sharedState = { "space.folders": { root, projects } };
  let now = 10_000;
  const model = functionsFrom(
    source("./model.js"),
    { Date: { now: () => now }, shared: k => sharedState[k], setShared: (k, v) => { sharedState[k] = v; } },
    ["load", "save", "has", "admit", "moveSpace", "file", "folder", "folders", "folderOf", "removeFolder", "prune", "machineOf"],
  );
  const moves = [];
  let onMove = (cmd, args) => {
    moves.push([cmd, args]);
    if (cmd === "space.move") {
      const from = live.findIndex(w => w.id === args.id);
      if (from !== -1) live.splice(args.index - 1, 0, live.splice(from, 1)[0]);
    }
  };
  const panel = view(source("./main.js"), {
    Date: { now: () => now },
    model,
    spaces: () => live,
    panes: paneList,
    machines: () => [{ name: null, layout: "ready" }, { name: "box", layout: "ready" }],
    home: () => "/home/test",
    run: (cmd, args) => onMove(cmd, args),
  });
  const syncGit = (extra = {}, livePanes = paneList()) => {
    const spaceByTab = new Map();
    for (const s of live) for (const tab of s.tabs ?? []) spaceByTab.set(tab.id, s.id);
    const cwdBySpace = new Map();
    for (const p of livePanes) {
      const id = spaceByTab.get(p.tab);
      if (id !== undefined && p.cwd && !cwdBySpace.has(id)) cwdBySpace.set(id, p.cwd);
    }
    panel.git = Object.fromEntries(live.map(s => [
      JSON.stringify([s.machine ?? null, cwdBySpace.get(s.id) || s.folder]),
      extra[s.id] ?? null,
    ]));
    panel.shown = new Set(live.map(s => s.id));
  };
  syncGit();
  panel.born = {};
  panel.lastKey = {};
  panel.readySince = {};
  panel.stacksOf = () => [];
  return {
    panel,
    model,
    moves,
    syncGit,
    advance: ms => { now += ms; },
    setMoveHandler: fn => { onMove = fn; },
  };
}

const repo = JSON.stringify(["box", "/srv/app/.git"]);
const mainRepo = { name: "app", branch: "main", ahead: 0, behind: 0, repo, top: "/srv/app", linked: false };
const linked = (branch, top) => ({ name: "app", branch, ahead: 0, behind: 0, repo, top, linked: true });

test("start syncs both local and connected machines once git is known, and never reacts to external reorders", () => {
  const live = [
    { id: "s1", name: "one", folder: "/work/one" },
    { id: "s2", name: "two", folder: "/work/two" },
    { id: "box/api", machine: "box", name: "api", folder: "/srv/api" },
    { id: "box/worker", machine: "box", name: "worker", folder: "/srv/worker" },
  ];
  const { panel, moves, advance } = setup({
    root: ["s2", "s1", "box/worker", "box/api"],
    live,
  });

  // Before git is known for box/worker, box does not move prematurely.
  delete panel.git[JSON.stringify(["box", "/srv/worker"])];
  panel.arrange();
  assert.deepEqual(JSON.parse(JSON.stringify(moves)), [["space.move", { id: "s2", index: 1 }]]);
  assert.deepEqual(live.map(w => w.id), ["s2", "s1", "box/api", "box/worker"]);

  // Once git answers, box syncs once.
  panel.git[JSON.stringify(["box", "/srv/worker"])] = null;
  panel.arrange();
  assert.deepEqual(JSON.parse(JSON.stringify(moves)), [
    ["space.move", { id: "s2", index: 1 }],
    ["space.move", { id: "box/worker", index: 3 }],
  ]);
  assert.deepEqual(live.map(w => w.id), ["s2", "s1", "box/worker", "box/api"]);
  // Next render sees the move landed and clears pending retry.
  panel.arrange();

  // Another screen reorders box afterwards: nothing moves back.
  [live[2], live[3]] = [live[3], live[2]];
  panel.arrange();
  advance(2000);
  panel.arrange();
  assert.equal(moves.length, 2);
});

test("reordering a connected machine by drag or menu updates its real order without extra flags", () => {
  const live = [
    { id: "s1", name: "one", folder: "/work/one" },
    { id: "box/api", machine: "box", name: "api", folder: "/srv/api" },
    { id: "box/web", machine: "box", name: "web", folder: "/srv/web" },
    { id: "box/worker", machine: "box", name: "worker", folder: "/srv/worker" },
  ];
  const { panel, model, moves } = setup({
    root: ["s1", "box/api", "box/web", "box/worker"],
    live,
  });

  panel.arrange();
  assert.equal(moves.length, 0);

  // Drag-and-drop on this screen.
  panel.drop(
    { kind: "space", id: "box/worker", kids: [], on: "box" },
    { on: "space", id: "box/api", folder: null, pos: "before" },
  );
  panel.arrange();
  assert.deepEqual(JSON.parse(JSON.stringify(moves)), [["space.move", { id: "box/worker", index: 2 }]]);
  assert.deepEqual(live.map(w => w.id), ["s1", "box/worker", "box/api", "box/web"]);

  // Menu/naming action mutating space.folders directly.
  moves.length = 0;
  panel.change(m => model.file(m, "box/web", { folder: null, before: "box/worker" }));
  panel.arrange();
  assert.deepEqual(JSON.parse(JSON.stringify(moves)), [["space.move", { id: "box/web", index: 2 }]]);
  assert.deepEqual(live.map(w => w.id), ["s1", "box/web", "box/worker", "box/api"]);
});

test("a new worktree and a cd into a worktree or filed folder on a connected machine sync to the real order", () => {
  const livePanes = [
    { tab: "t-loose", cwd: "/srv/home" },
    { tab: "t-tail", cwd: "/srv/tail" },
  ];
  const live = [
    { id: "s1", name: "one", folder: "/work/one" },
    { id: "box/repo", machine: "box", name: "app", folder: "/srv/app" },
    { id: "box/other", machine: "box", name: "other", folder: "/srv/other" },
    { id: "box/loose", machine: "box", name: "loose", folder: "/srv/home", tabs: [{ id: "t-loose" }] },
    { id: "box/tail", machine: "box", name: "tail", folder: "/srv/tail", tabs: [{ id: "t-tail" }] },
  ];
  const projKey = `dir:${JSON.stringify(["box", "/srv/filed"])}`;
  const { panel, moves, syncGit } = setup({
    root: [
      "s1",
      { id: "f1", name: "Work", folded: false, on: "box", spaces: ["box/repo"] },
      "box/other",
      "box/loose",
      "box/tail",
    ],
    projects: { [projKey]: "f1" },
    live,
    panes: () => livePanes,
  });
  syncGit({ "box/repo": mainRepo });
  panel.arrange();
  assert.equal(moves.length, 0);

  // 1. A new worktree appears last on box; once its git is known, it moves under box/repo.
  live.push({ id: "box/wt", machine: "box", name: "feat", folder: "/srv/app-wt" });
  panel.arrange(); // git not known yet
  assert.equal(moves.length, 0);
  syncGit({ "box/repo": mainRepo, "box/wt": linked("feat", "/srv/app-wt") });
  panel.arrange();
  assert.deepEqual(live.map(w => w.id), ["s1", "box/repo", "box/wt", "box/other", "box/loose", "box/tail"]);

  // 2. A loose space cds into a worktree: it nests under box/repo and moves in real order.
  moves.length = 0;
  livePanes[0].cwd = "/srv/app-wt2";
  syncGit({
    "box/repo": mainRepo,
    "box/wt": linked("feat", "/srv/app-wt"),
    "box/loose": linked("fix", "/srv/app-wt2"),
  });
  panel.arrange();
  assert.deepEqual(live.map(w => w.id), ["s1", "box/repo", "box/wt", "box/loose", "box/other", "box/tail"]);
  assert.equal(moves.length, 1);

  // 3. Another loose space cds into a filed project: it joins f1 (before box/other) and moves in real order.
  moves.length = 0;
  livePanes[1].cwd = "/srv/filed";
  syncGit({
    "box/repo": mainRepo,
    "box/wt": linked("feat", "/srv/app-wt"),
    "box/loose": linked("fix", "/srv/app-wt2"),
  });
  panel.arrange();
  assert.deepEqual(live.map(w => w.id), ["s1", "box/repo", "box/wt", "box/loose", "box/tail", "box/other"]);
  assert.equal(moves.length, 1);
});

test("two screens with differing orders converge without looping on start, open, close and drag", () => {
  const live = [
    { id: "box/api", machine: "box", name: "api", folder: "/srv/api" },
    { id: "box/web", machine: "box", name: "web", folder: "/srv/web" },
    { id: "box/worker", machine: "box", name: "worker", folder: "/srv/worker" },
  ];
  const a = setup({ root: ["box/worker", "box/api", "box/web"], live });
  const b = setup({ root: ["box/api", "box/web", "box/worker"], live });

  // Both screens start: A writes once, B already matches or writes once; subsequent renders stay quiet.
  a.panel.arrange();
  a.panel.arrange(); // A's move landed
  b.panel.arrange(); // B writes its order once (winning as last writer)
  b.panel.arrange(); // B's move landed
  const afterStartA = a.moves.length;
  const afterStartB = b.moves.length;
  for (let i = 0; i < 5; i++) {
    a.advance(1500);
    b.advance(1500);
    a.panel.arrange();
    b.panel.arrange();
  }
  assert.equal(a.moves.length, afterStartA);
  assert.equal(b.moves.length, afterStartB);

  // Passive change (a space opens): each screen writes at most once, then both go quiet.
  a.moves.length = 0;
  b.moves.length = 0;
  live.push({ id: "box/docs", machine: "box", name: "docs", folder: "/srv/docs" });
  a.syncGit();
  b.syncGit();
  a.panel.arrange();
  a.panel.arrange();
  b.panel.arrange();
  b.panel.arrange();
  // It opened last, where both sidebars put it: no screen moves anything.
  assert.equal(a.moves.length + b.moves.length, 0);
  const afterOpenA = a.moves.length;
  const afterOpenB = b.moves.length;
  for (let i = 0; i < 5; i++) {
    a.advance(1500);
    b.advance(1500);
    a.panel.arrange();
    b.panel.arrange();
  }
  assert.equal(a.moves.length, afterOpenA);
  assert.equal(b.moves.length, afterOpenB);

  // Passive change (a space closes): closing leaves nothing to move on either screen.
  a.moves.length = 0;
  b.moves.length = 0;
  live.splice(live.findIndex(w => w.id === "box/docs"), 1);
  a.panel.arrange();
  a.panel.arrange();
  b.panel.arrange();
  b.panel.arrange();
  assert.equal(a.moves.length + b.moves.length, 0);
  const afterCloseA = a.moves.length;
  const afterCloseB = b.moves.length;
  for (let i = 0; i < 5; i++) {
    a.advance(1500);
    b.advance(1500);
    a.panel.arrange();
    b.panel.arrange();
  }
  assert.equal(a.moves.length, afterCloseA);
  assert.equal(b.moves.length, afterCloseB);

  // Drag on A: A moves only the dragged space, B stays completely silent, and the rest keeps the
  // order it had.
  a.moves.length = 0;
  b.moves.length = 0;
  const beforeDrag = live.map(w => w.id);
  a.panel.drop(
    { kind: "space", id: "box/web", kids: [], on: "box" },
    { on: "space", id: "box/worker", folder: null, pos: "before" },
  );
  a.panel.arrange();
  a.panel.arrange();
  b.panel.arrange();
  b.advance(1500);
  b.panel.arrange();
  assert.deepEqual(a.moves.map(([, args]) => args.id), ["box/web"]);
  assert.equal(b.moves.length, 0);
  assert.deepEqual(live.map(w => w.id), ["box/web", ...beforeDrag.filter(id => id !== "box/web")]);
});

test("with two screens, a space opening later moves alone and keeps a drag made on the other screen", () => {
  const live = [
    { id: "box/api", machine: "box", name: "api", folder: "/srv/api" },
    { id: "box/web", machine: "box", name: "web", folder: "/srv/web" },
    { id: "box/worker", machine: "box", name: "worker", folder: "/srv/worker" },
  ];
  // Both screens start already matching the real order, with different sidebars from then on.
  const a = setup({ root: ["box/api", "box/web", "box/worker"], live });
  const b = setup({ root: ["box/api", "box/web", "box/worker"], live });
  a.panel.arrange();
  b.panel.arrange();
  assert.equal(a.moves.length + b.moves.length, 0);

  // A drags worker to the top: one move.
  a.panel.drop(
    { kind: "space", id: "box/worker", kids: [], on: "box" },
    { on: "space", id: "box/api", folder: null, pos: "before" },
  );
  a.panel.arrange();
  b.panel.arrange();
  assert.deepEqual(live.map(w => w.id), ["box/worker", "box/api", "box/web"]);
  assert.equal(a.moves.length, 1);
  assert.equal(b.moves.length, 0);

  // A space opens (last, as Herdr puts it); B's sidebar files it right after api. B moves only it,
  // so A's drag stays.
  b.model.save({ ...b.model.load(), root: ["box/api", "box/docs", "box/web", "box/worker"] });
  live.push({ id: "box/docs", machine: "box", name: "docs", folder: "/srv/docs" });
  a.syncGit();
  b.syncGit();
  for (let i = 0; i < 3; i++) {
    a.panel.arrange();
    b.panel.arrange();
    a.advance(1500);
    b.advance(1500);
  }
  assert.deepEqual(b.moves.map(([, args]) => args.id), ["box/docs"]);
  assert.equal(a.moves.length, 1);
  assert.deepEqual(live.map(w => w.id), ["box/worker", "box/api", "box/docs", "box/web"]);
});

test("two spaces opened together are moved when the sidebar draws the later one first", () => {
  const live = [
    { id: "box/other", machine: "box", name: "other", folder: "/srv/other" },
    { id: "box/repo", machine: "box", name: "app", folder: "/srv/app" },
  ];
  const { panel, moves, syncGit } = setup({ root: ["box/other", "box/repo"], live });
  syncGit({ "box/repo": mainRepo });
  panel.arrange();
  assert.equal(moves.length, 0);

  // A plain space, then a worktree of the last repo, before either one's git is known.
  live.push({ id: "box/plain", machine: "box", name: "plain", folder: "/srv/plain" });
  live.push({ id: "box/wt", machine: "box", name: "feat", folder: "/srv/app-wt" });
  panel.arrange();
  assert.equal(moves.length, 0);

  // Both are new and both end the sidebar, the worktree first: it moves under its repo's space.
  syncGit({ "box/repo": mainRepo, "box/wt": linked("feat", "/srv/app-wt") });
  panel.arrange();
  assert.deepEqual(moves.map(([, args]) => args.id), ["box/wt"]);
  assert.deepEqual(live.map(w => w.id), ["box/other", "box/repo", "box/wt", "box/plain"]);

  // The other way round, the worktree alone moves: the plain space ends both orders and stays.
  moves.length = 0;
  live.push({ id: "box/wt2", machine: "box", name: "fix", folder: "/srv/app-wt2" });
  live.push({ id: "box/plain2", machine: "box", name: "plain2", folder: "/srv/plain2" });
  panel.arrange();
  syncGit({ "box/repo": mainRepo, "box/wt": linked("feat", "/srv/app-wt"), "box/wt2": linked("fix", "/srv/app-wt2") });
  panel.arrange();
  assert.deepEqual(live.map(w => w.id), ["box/other", "box/repo", "box/wt", "box/wt2", "box/plain", "box/plain2"]);
  assert.deepEqual(moves.map(([, args]) => args.id), ["box/wt2"]);
});

test("a refused move retries once after 1 s and then stops instead of looping", () => {
  const live = [
    { id: "s1", name: "one", folder: "/work/one" },
    { id: "s2", name: "two", folder: "/work/two" },
  ];
  const { panel, moves, advance, setMoveHandler } = setup({
    root: ["s2", "s1"],
    live,
  });
  // Simulate `space.move` refused before applying to the local model so `live` stays ["s1", "s2"].
  setMoveHandler((cmd, args) => moves.push([cmd, args]));

  panel.arrange();
  assert.equal(moves.length, 1);
  assert.equal(panel.orderingDue(10_500), false);

  // Before 1 s, does not retry yet.
  advance(500);
  panel.arrange();
  assert.equal(moves.length, 1);

  // At 1 s, retries once and stops.
  advance(600);
  assert.equal(panel.orderingDue(11_100), true);
  panel.arrange();
  assert.equal(moves.length, 2);
  assert.equal(panel.orderingDue(15_000), false);

  advance(5000);
  panel.arrange();
  assert.equal(moves.length, 2);
});
