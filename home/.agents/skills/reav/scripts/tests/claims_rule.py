# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Property test of the recipe check's rule, on generated plans with a fixed seed.

The rule, from the recipe-check plan: a measured shot list whose every cut lies
within the declared tolerance of one planned cut, with no other cut, passes the
cut-time, shot-count, average-shot-length and hook-window claims; the same plan
with one cut moved by half a second fails the cut-time claim. The hook-window
case covers a first planned cut exactly on the window's edge that the detector
finds up to two frames early, which the runbook's trial miscounted.

A second rule, from the field test, where 4 of 12 animatics failed because a
text card popping on or off a flat colour read as two cuts: a boundary within
the tolerance of a declared card's start or end is set aside and named, so the
plan still passes; a boundary away from every planned cut and card edge still
fails the cut-time claim.
"""

import json
import random
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from recipe import check, load_recipe

SEED = "reav-recipe-claims-1"
CASES = 2000
rng = random.Random(SEED)


def plan(folder, fps, starts, duration, hook, cards=()):
    path = folder / "r.json"
    path.write_text(
        json.dumps(
            {
                "fps": fps,
                "duration": duration,
                "shots": [{"start": s} for s in starts],
                "text_cards": [{"start": a, "end": z, "text": "Go"} for a, z in cards],
                "claims": {"hook_window_s": hook},
            }
        )
    )
    return load_recipe(path)


def measured(cuts, n, duration):
    return {
        "cuts": sorted(cuts),
        "shots": n,
        "asl_s": round(duration / n, 3),
        "duration_s": duration,
    }


def failed(results):
    return [r["claim"] for r in results if not r["pass"]]


with tempfile.TemporaryDirectory() as temp:
    folder = Path(temp)
    edge_cases = 0
    for case in range(CASES):
        fps = rng.choice([24, 25, 30, 60])
        # Shots at least 0.25 s apart on the frame grid: closer than a real edit holds.
        gap = max(5, round(0.25 * fps))
        frames, t = [0], 0
        for _ in range(rng.randint(1, 80)):
            t += rng.randint(gap, 12 * fps)
            frames.append(t)
        end = t + rng.randint(gap, 6 * fps)
        starts = [f / fps for f in frames]
        duration = end / fps
        cuts = starts[1:]
        # Half the cases put the hook window's edge exactly on a planned cut.
        on_edge = rng.random() < 0.5
        hook = rng.choice(cuts) if on_edge else rng.uniform(0.5, duration)
        r = plan(folder, fps, starts, duration, hook)
        tol = 2 / fps
        found = [c + rng.choice([-tol, -1 / fps, 0, 1 / fps, tol]) for c in cuts]
        if on_edge:
            i = cuts.index(hook)
            found[i] = hook - rng.choice([1, 2]) / fps
            edge_cases += 1
        results = check(r, measured(found, len(starts), duration))
        assert not failed(results), (case, SEED, failed(results), results)
        moved = list(starts)
        k = rng.randrange(1, len(moved))
        moved[k] += 0.5
        if moved[k] < (moved[k + 1] if k + 1 < len(moved) else duration) - 1 / fps:
            results = check(
                plan(folder, fps, moved, duration, hook),
                measured(found, len(starts), duration),
            )
            assert "cut times within 2 frames" in failed(results), (case, SEED, results)
    card_cases = 0
    for case in range(CASES):
        fps = rng.choice([24, 25, 30, 60])
        gap = max(5, round(0.25 * fps))
        frames, t = [0], 0
        for _ in range(rng.randint(1, 40)):
            t += rng.randint(4 * gap, 12 * fps)
            frames.append(t)
        end = t + rng.randint(4 * gap, 6 * fps)
        starts = [f / fps for f in frames]
        duration = end / fps
        far = 3 / fps
        # Cards inside shots, each edge at least 6 frames from every cut, so a
        # jitter of two frames on both sides cannot swap a card edge with a cut.
        cards = []
        for a, z in zip(frames, frames[1:] + [end]):
            if z - a > 12 + gap and rng.random() < 0.6:
                x = rng.randint(a + 6, z - 6 - gap // 2)
                y = rng.randint(x + gap // 2, z - 6)
                cards.append((x / fps, y / fps))
        if not cards:
            continue
        card_cases += 1
        hook = rng.uniform(0.5, duration)
        r = plan(folder, fps, starts, duration, hook, cards)
        tol = 2 / fps
        jitter = [-tol, -1 / fps, 0, 1 / fps, tol]
        found = [c + rng.choice(jitter) for c in starts[1:]]
        edges = [e + rng.choice(jitter) for a, z in cards for e in (a, z)]
        got = measured(found + edges, len(starts) + len(edges), duration)
        results = check(r, got)
        assert not failed(results), (case, SEED, failed(results), results)
        assert "set aside at text-card edges" in results[0]["detail"], results
        # One stray boundary in the longest gap between every planned cut and card edge.
        marks = sorted([0, *starts[1:], *[e for c in cards for e in c], duration])
        a, z = max(zip(marks, marks[1:]), key=lambda p: p[1] - p[0])
        if z - a > 2 * far:
            stray = (a + z) / 2
            results = check(
                r, measured(found + edges + [stray], len(starts) + len(edges) + 1, duration)
            )
            assert "cut times within 2 frames" in failed(results), (case, SEED, results)
    print(
        f"{CASES} plans passed, {edge_cases} with a planned cut on the hook edge; "
        f"{card_cases} with text cards whose edges read as boundaries; seed {SEED}"
    )
