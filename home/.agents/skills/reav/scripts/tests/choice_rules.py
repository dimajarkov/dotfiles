# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""The choice-rule check on its edges and on generated plans; it needs no media.

Rules name spans by a plan's own beats so a video of another length and shot
count can carry the reference's choices (the recipe spec's part 2). Its one
edge rule: spans are half-open and a hold is read strictly inside its span.
The cases come from Agent 327's measured cuts in agent-327-cuts.json, where
a beat sheet's edge (2:14.334) sits a millisecond after the cut it follows.

Two rules are checked on generated plans built from Agent 327's shot lengths
at the frame rates videos use, with a fixed seed:
- spans that tile a video count every change exactly once;
- multiplying every time in a plan by one factor of 1 or more, with the plan's
  cuts and edges on its frame grid and the result rendered at the same frame
  rate, keeps each ratio and count verdict.

Run with --cases N for a wider search than the committed 400 cases.
"""

import argparse
import json
import random
import sys
import tempfile
from pathlib import Path

here = Path(__file__).resolve()
# Importing the scripts must leave no cache folder in the skill.
sys.dont_write_bytecode = True
sys.path.insert(0, str(here.parents[1]))
from recipe import as_planned, choice_rules, load_recipe  # noqa: E402

fixture = json.loads(here.with_name("agent-327-cuts.json").read_text())
CUTS = fixture["reference"]["cuts"]
FPS = fixture["fps"]


def profile(cuts, fps=FPS, hard=None, onsets=(), silences=()):
    return {
        "fps": fps,
        "cuts": list(cuts),
        "hard_cut_times": list(cuts if hard is None else hard),
        "onsets": list(onsets),
        "silence_spans": [list(x) for x in silences],
    }


def one(rule, spans, got):
    return choice_rules([dict(rule, choice="C1")], spans, got)[0]


# The long take after the bluff: the cut at 26.208 opens it and the one at
# 46.583 closes it. Half-open, the opening cut is the span's one change; read as
# a hold, nothing is inside it.
take = {"take": (26.208, 46.583)}
got = profile(CUTS)
row = one({"kind": "count", "in": "take", "at_least": 1}, take, got)
assert row["pass"] and row["value"] == 1, row
row = one({"kind": "count", "in": "take", "at_most": 0}, take, got)
assert row["pass"] and row["value"] == 0 and "strictly inside" in row["detail"], row
# A cut added one frame after the opening cut is inside the hold and fails it.
row = one(
    {"kind": "count", "in": "take", "at_most": 0}, take, profile(sorted(CUTS + [26.25]))
)
assert row["pass"] is False and row["value"] == 1, row

# The beat sheet's edge 2:14.334 and the measured cut at 134.333 fall on the
# same frame: the cut opens the hush, not the end of the fight.
spans = {"fight": (95.0, 134.334), "hush": (134.334, 160.5)}
fight = one({"kind": "count", "in": "fight", "at_least": 0}, spans, got)["value"]
hush = one({"kind": "count", "in": "hush", "at_least": 0}, spans, got)["value"]
assert (fight, hush) == (19, 10), (fight, hush)

# The speeding cross-cut: 7 changes in 8.417 s against the hush's 10 in 26.167 s.
cross = {"cross": (121.625, 130.042), "hush": (134.333, 160.5)}
row = one({"kind": "ratio", "of": "cross", "to": "hush", "at_least": 1.5}, cross, got)
assert row["pass"] and abs(row["value"] - (7 / 8.417) / (10 / 26.167)) < 1e-3, row
row = one({"kind": "ratio", "of": "cross", "to": "hush", "at_least": 2.5}, cross, got)
assert row["pass"] is False, row
# A ratio over a span with no change passes when the other has changes.
row = one(
    {"kind": "ratio", "of": "cross", "to": "take", "at_least": 3},
    dict(cross, **take),
    profile([c for c in CUTS if not 26 < c < 47]),
)
assert row["pass"] and row["value"] is None and "none in take" in row["detail"], row

# The title lands 0.041 s after its cut: within 2 frames, not within 0.5.
title = {"title": (205.917, 231.521)}
sound = profile([205.917, 221.75], hard=[205.917], onsets=[204.875, 205.958, 206.417])
assert one({"kind": "sync", "in": "title", "frames": 2, "at_least": 1}, title, sound)[
    "pass"
]
assert not one(
    {"kind": "sync", "in": "title", "frames": 0.5, "at_least": 1}, title, sound
)["pass"]
# Silence is the longest unbroken stretch, clipped to the span.
quiet = profile([], silences=[[0.0, 0.679], [225.666, 231.503]])
row = one({"kind": "silence", "in": "title", "at_least_s": 5.8}, title, quiet)
assert row["pass"] and row["value"] == 5.837, row
assert not one({"kind": "silence", "in": "title", "at_least_s": 6}, title, quiet)[
    "pass"
]
# A look is listed to look at, never as a pass.
row = one({"kind": "look", "look": "Open a frame of the black beat."}, title, got)
assert row["pass"] is None and row["detail"].startswith("to look at"), row

# A recipe whose rule names a span that is not one of its beats is refused, and
# so is a rule with no time on the reference.
base = {
    "duration": 30,
    "shots": [{"start": 0, "label": "a"}, {"start": 10, "label": "b"}],
    "beat_sheet": [
        {"start": 0, "end": 10, "beat": "hold"},
        {"start": 10, "end": 30, "beat": "run"},
    ],
    "rules": [{"choice": "C1", "kind": "count", "in": "hold", "at_most": 0}],
    "reference_spans": {"hold": [26.208, 46.583]},
}


def refused(change, words):
    with tempfile.TemporaryDirectory() as temp:
        path = Path(temp) / "recipe.json"
        path.write_text(json.dumps(dict(base, **change)))
        try:
            load_recipe(path)
        except ValueError as e:
            assert words in str(e), e
        else:
            raise AssertionError(f"accepted {change}")


refused(
    {"rules": [{"choice": "C1", "kind": "count", "in": "hush", "at_most": 0}]},
    "one beat_sheet beat",
)
refused({"reference_spans": {}}, "reference_spans: no span hold")
refused(
    {"rules": [{"choice": "C1", "kind": "count", "in": "hold"}]},
    "at_least, at_most or both",
)
refused({"rules": [{"choice": "C1", "kind": "fade", "in": "hold"}]}, "kind: expected")

# A made video read against its plan: a title card's on and off edges inside
# the opening hold are not shot changes, and the hold's closing cut, measured a
# frame early, still closes it and still opens the tail on its audio hit.
plan = dict(
    base,
    fps=24,
    shots=[
        {"start": 0, "label": "a"},
        {"start": 10, "label": "b"},
        {"start": 13.5, "label": "c"},
    ],
    text_cards=[{"start": 2, "end": 4, "text": "TITLE"}],
    beat_sheet=[
        {"start": 0, "end": 10, "beat": "open"},
        {"start": 10, "end": 13.5, "beat": "hold"},
        {"start": 13.5, "end": 30, "beat": "tail"},
    ],
    rules=[
        {"choice": "C1", "kind": "count", "in": "open", "at_most": 0},
        {"choice": "C1", "kind": "count", "in": "hold", "at_most": 0},
        {"choice": "C1", "kind": "sync", "in": "tail", "frames": 2, "at_least": 1},
    ],
    reference_spans={
        "open": [0, 10.375],
        "hold": [26.208, 46.583],
        "tail": [205.917, 231.521],
    },
)
with tempfile.TemporaryDirectory() as temp:
    path = Path(temp) / "recipe.json"
    path.write_text(json.dumps(plan))
    r = load_recipe(path)
made = dict(profile([2.0, 4.0, 10.0, 13.458], 24, onsets=[13.458]), shots=5)
raw = choice_rules(r["_rules"], r["_plan_spans"], made)
assert [x["value"] for x in raw] == [2, 1, 0], raw
read = choice_rules(r["_rules"], r["_plan_spans"], as_planned(r, made))
assert [(x["pass"], x["value"]) for x in read] == [(True, 0), (True, 0), (True, 1)], (
    read
)


# Generated plans. Shot lengths are Agent 327's, in frames; frame rates are the
# ones videos come in. Every time is a frame of the plan, as the animatic
# renders it, and a measured time is kept to the millisecond, as shots.json is.
LENGTHS = [round((b - a) * FPS) for a, b in zip([0] + CUTS, CUTS)]
RATES = [23.976, 24, 25, 29.97, 30, 60]


def plan(rng):
    fps = rng.choice(RATES)
    frames, at = [], 0
    for _ in range(rng.randint(2, 40)):
        # Bursts of 1 to 3 frame shots, as in a flash of versions, among real lengths.
        at += (
            rng.choice([1, 2, 3])
            if rng.random() < 0.2
            else max(1, round(rng.choice(LENGTHS) * fps / FPS))
        )
        frames.append(at)
    end = at + rng.randint(1, 200)
    # Beat edges sit on a cut as often as between cuts.
    marks = sorted(
        {
            rng.choice(frames) if rng.random() < 0.6 else rng.randint(1, end - 1)
            for _ in range(rng.randint(1, 7))
        }
    )
    edges = [0, *marks, end]
    hard = [f for f in frames if rng.random() < 0.8]
    onsets = sorted(f + rng.choice([-3, -2, -1, 0, 1, 2, 3, 9]) for f in hard)
    return fps, frames, edges, hard, onsets


def render(fps, k, frames, edges, hard, onsets):
    """A plan with every time times k, rendered at fps and measured."""

    def shown(f):
        return round(round(f * k) / fps, 3)

    spans = {
        f"b{i}": (a * k / fps, z * k / fps)
        for i, (a, z) in enumerate(zip(edges, edges[1:]))
    }
    got = profile(
        [shown(f) for f in frames],
        fps,
        [shown(f) for f in hard],
        [shown(f) for f in onsets],
    )
    return spans, got


def rules_for(rng, spans, got):
    names = list(spans)
    rules = []
    for _ in range(8):
        a, b = rng.sample(names, 2) if len(names) > 1 else (names[0], None)
        n = rng.randint(0, 4)
        rules.append(
            rng.choice(
                [
                    {"kind": "count", "in": a, "at_least": n},
                    {"kind": "count", "in": a, "at_most": n},
                    {
                        "kind": "count",
                        "in": a,
                        "at_least": n,
                        "at_most": n + rng.randint(0, 2),
                    },
                ]
                + (
                    [
                        {
                            "kind": "ratio",
                            "of": a,
                            "to": b,
                            "at_least": rng.choice([0.5, 1, 1.5, 2, 3]),
                        }
                    ]
                    if b
                    else []
                )
            )
        )
    rules = [dict(r, choice=f"C{i}") for i, r in enumerate(rules)]
    # Half the ratio rules sit exactly on the plan's own ratio, the edge a
    # rescaled plan most easily falls off.
    for r, row in zip(rules, choice_rules(rules, spans, got)):
        if r["kind"] == "ratio" and row["value"] and rng.random() < 0.5:
            r["at_least"] = row["value"]
    return rules


p = argparse.ArgumentParser(allow_abbrev=False)
p.add_argument("--cases", type=int, default=400)
p.add_argument("--seed", type=int, default=327)
args = p.parse_args()
rng = random.Random(args.seed)
flipped = []
for case in range(args.cases):
    fps, frames, edges, hard, onsets = plan(rng)
    spans, got = render(fps, 1, frames, edges, hard, onsets)
    # Tiling spans count every change once: the expected total is the plan's cuts.
    counted = sum(
        one({"kind": "count", "in": n, "at_least": 0}, spans, got)["value"]
        for n in spans
    )
    assert counted == len(frames), (case, counted, len(frames))
    # A hold reads the same span less the cut on its opening edge, if one is there.
    for i, n in enumerate(spans):
        half = sum(edges[i] <= f < edges[i + 1] for f in frames)
        held = one({"kind": "count", "in": n, "at_most": 0}, spans, got)["value"]
        assert held == half - (edges[i] in frames), (case, n, held, half)
    rules = rules_for(rng, spans, got)
    before = [x["pass"] for x in choice_rules(rules, spans, got)]
    k = rng.choice([1, 2, 3]) if rng.random() < 0.3 else rng.uniform(1, 4)
    after = [
        x["pass"]
        for x in choice_rules(rules, *render(fps, k, frames, edges, hard, onsets))
    ]
    if before != after:
        flipped.append(
            (case, fps, k, [r for r, x, y in zip(rules, before, after) if x != y])
        )
assert not flipped, flipped[:3]
print(f"choice rules passed: {args.cases} generated plans, seed {args.seed}")
