# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2"]
# ///
"""Joining TransNetV2 cuts into the shot list, checked on every small case.

Rule: after the join, the shots cover the whole runtime in order with no gap,
overlap or empty shot; every frame-based boundary more than one frame from
either end is still a boundary with its kind and pass; and every TransNetV2
cut more than one frame from either end lies within two frames of a boundary,
or inside a soft transition's span. Each boundary names the detector that
found it: TransNetV2 alone only for a TransNetV2 cut, reav for a frame-based
boundary, and reav + TransNetV2 only for a frame-based boundary with a
TransNetV2 cut in reach.

Bound: a 9-frame film at 4 fps, every assignment of none, a cut or a dissolve
(two frames long) to frames 1 to 7, and every set of TransNetV2 cuts on those
frames.
"""

import itertools
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from cuts import build_shots, join  # noqa: E402

FPS = 4
N = 9
times = [i / FPS for i in range(N)]
duration = N / FPS
inner = range(1, N - 1)
kept_inner = [i for i in inner if 1 / FPS < times[i] < duration - 1 / FPS]
cases = 0
for kinds in itertools.product((None, "cut", "dissolve"), repeat=len(inner)):
    rows = [
        {
            "time": times[i],
            "kind": k,
            "pass": "scene score" if k == "cut" else "blend test",
            "detector": "reav",
            "transition_s": 0 if k == "cut" else 2 / FPS,
            "score": None,
        }
        for i, k in zip(inner, kinds)
        if k
    ]
    for mask in range(1 << len(inner)):
        cuts = [times[i] for b, i in enumerate(inner) if mask >> b & 1]
        kept, shots = build_shots(join(rows, cuts, times, FPS, duration), duration, FPS)
        cases += 1
        edges = [s["start_time"] for s in shots] + [shots[-1]["end_time"]]
        assert edges[0] == 0 and edges[-1] == duration, (rows, cuts, shots)
        assert all(s["end_time"] == t for s, t in zip(shots, edges[1:])), (
            rows,
            cuts,
            shots,
        )
        assert all(a < b for a, b in zip(edges, edges[1:])), (rows, cuts, shots)
        at = {r["time"]: r for r in kept}
        for r in rows:
            if r["time"] in map(times.__getitem__, kept_inner):
                assert (at[r["time"]]["kind"], at[r["time"]]["pass"]) == (
                    r["kind"],
                    r["pass"],
                ), (rows, cuts, kept)
        for t in cuts:
            if t in map(times.__getitem__, kept_inner):
                assert any(
                    abs(t - r["time"]) <= 2 / FPS + 1e-9
                    or (
                        r["kind"] != "cut"
                        and abs(t - r["time"]) <= r["transition_s"] / 2 + 2 / FPS
                    )
                    for r in kept
                ), (rows, cuts, kept)
        frame_based = {(r["time"], r["kind"], r["pass"]) for r in rows}
        for r in kept:
            near = [
                c
                for c in cuts
                if abs(c - r["time"]) <= 2 / FPS + 1e-9
                or (
                    r["kind"] != "cut"
                    and abs(c - r["time"]) <= r["transition_s"] / 2 + 2 / FPS
                )
            ]
            if r["pass"] == "TransNetV2":
                assert r["detector"] == "TransNetV2" and r["time"] in cuts, (
                    rows,
                    cuts,
                    kept,
                )
                continue
            assert (r["time"], r["kind"], r["pass"]) in frame_based, (rows, cuts, kept)
            if r["detector"] == "reav + TransNetV2":
                assert near, (rows, cuts, kept)
            else:
                assert r["detector"] == "reav", (rows, cuts, kept)
                assert r["time"] not in cuts, (rows, cuts, kept)
print("Join rule held on", cases, "cases")
