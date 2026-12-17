"""Shot boundaries: hard cuts plus fades, dissolves and wipes.

Ported from the vre 1.1.0 helper (detect_cuts_ffmpeg, video_pass, tiny_gray,
find_transitions, build_shots), which was tuned on six kinds of video. The
pixel arithmetic is vectorised; every threshold and test order is the helper's,
plus one added pass, the scored jump.
"""

import re
import subprocess
from collections import Counter
import tempfile
from pathlib import Path

import numpy as np

from core import ff, save_measure

SCENE = 0.3
JUMP = 0.15
W, H = 64, 36

PASSES = {
    "scene score": {
        "detector": "reav",
        "finds": "cut",
        "limits": "ffmpeg scene score above 0.3 at 256 px wide. Misses cuts between dark or similar shots; flashes and very fast motion can score as cuts.",
    },
    "change spike": {
        "detector": "reav",
        "finds": "cut",
        "limits": "An isolated jump in mean frame change on 64x36 grey frames (at least 8/255, 3x the three frames before, 1.5x the three after). Finds cuts the scene score under-rates; a sudden move, flash or something covering the lens can also trigger it.",
    },
    "scored jump": {
        "detector": "reav",
        "finds": "cut",
        "limits": "A scene score from 0.15 to 0.3 where frame change is at least 1.5x the three frames either side. Finds cuts inside fast action; an abrupt move or flash inside one shot can also pass.",
    },
    "flat run": {
        "detector": "reav",
        "finds": "fade-black, fade-white or fade-flat",
        "limits": "A run of one-colour frames shorter than 1.5 s between pictures, placed mid-run. Longer holds stay shots of their own; a cut to a card and straight away is not a fade.",
    },
    "blend test": {
        "detector": "reav",
        "finds": "dissolve",
        "limits": "A frame that matches the average of the frames 0.25, 0.5 or 1 s either side, with no single jump explaining the change. Dark ends are skipped; time is the middle of the blend.",
    },
    "held-to-held change": {
        "detector": "reav",
        "finds": "wipe-or-move",
        "limits": "A different picture between two still stretches that is not a blend: a wipe, slide or eased move, common in animation. A quick move between two holds inside one shot also passes.",
    },
    "TransNetV2": {
        "detector": "TransNetV2",
        "finds": "cut",
        "limits": "Learned detector on 48x27 frames; the first frame after a run above 0.5. Joined one-to-one within two frames of the other boundaries; finds few soft transitions.",
    },
}

SOFT = {"dissolve", "fade-black", "fade-white", "fade-flat", "wipe-or-move"}


def video_pass(media, f):
    """One decode for the scene scores and the small grey frames; decoding is the slow part."""
    with tempfile.TemporaryDirectory() as temp:
        meta = Path(temp) / "scene.txt"
        graph = (
            f"[0:{f['video_index']}]settb=AVTB,split=2[a][b];"
            f"[a]scale=256:-2,select='gte(scene,0)',"
            f"metadata=print:key=lavfi.scene_score:file=scene.txt[ao];"
            f"[b]scale={W}:{H}:flags=area,format=gray[bo]"
        )
        cmd = ff(
            media,
            "-filter_complex",
            graph,
            "-map",
            "[ao]",
            "-fps_mode",
            "passthrough",
            "-f",
            "null",
            "-",
            "-map",
            "[bo]",
            "-fps_mode",
            "passthrough",
            "-f",
            "rawvideo",
            "-",
        )
        size = W * H
        chunks = []
        # metadata=print resolves its file against the working directory; a
        # relative name avoids escaping colons and quotes in the temp path.
        with subprocess.Popen(cmd, cwd=temp, stdout=subprocess.PIPE) as proc:
            while raw := proc.stdout.read(size * 512):
                # Every test reads every other pixel, as the helper does.
                chunks.append(
                    np.frombuffer(raw[: len(raw) // size * size], np.uint8)
                    .reshape(-1, size)[:, ::2]
                    .copy()
                )
                if len(raw) % size:
                    raise ValueError("Partial frame from the grey pass")
            if proc.wait():
                raise ValueError("Video decoding failed")
        scores = [
            [int(t) / 1_000_000, float(s)]
            for t, s in re.findall(
                rb"pts:\s*(-?\d+)\s+pts_time:\S+\s+lavfi.scene_score=(\S+)",
                meta.read_bytes(),
            )
        ]
    grey = np.concatenate(chunks) if chunks else np.zeros((0, size // 2), np.uint8)
    if not scores:
        raise ValueError("No ffmpeg scene scores")
    if len(grey) != len(scores):
        raise ValueError("The grey pass and the scene scores disagree on frames")
    return scores, grey


def per_frame(fn, *arrays):
    """fn over row blocks, so a feature-length film never needs a full-size float copy."""
    n = len(arrays[0])
    return np.concatenate(
        [fn(*(a[i : i + 4096] for a in arrays)) for i in range(0, n, 4096)] or [[]]
    ).astype(float)


def mad(A, B):
    return per_frame(lambda a, b: np.abs(a.astype(np.int16) - b).mean(1), A, B)


def find_transitions(G, times, fps, scores, jump=JUMP):
    """Boundaries as {frame: (score, kind, transition seconds, pass)}.

    G holds every other pixel of each 64x36 grey frame; scores holds each
    frame's scene score. jump=None leaves out the scored-jump pass, which
    gives exactly the helper's boundaries.
    """
    n = len(G)
    hard_frames = {i: s for i, s in enumerate(scores) if s > SCENE}
    if n < 3:
        return {i: (s, "cut", 0, "scene score") for i, s in hard_frames.items()}
    cons = np.r_[0.0, mad(G[1:], G[:-1])]
    means = per_frame(lambda g: g.mean(1), G)
    flat = per_frame(lambda g: g.std(1), G) < 2.5
    c = cons.tolist()
    hard = {}
    for i in range(1, n):
        before = max(c[max(1, i - 3) : i] + [0.5])
        after = max(c[i + 1 : i + 4] + [0.5])
        # A jump far above the frames before it; motion may follow a cut, so the frames after count less.
        if c[i] >= 8 and c[i] >= 3 * before and c[i] >= 1.5 * after:
            hard[i] = None
    for i, s in hard_frames.items():
        if 0 < i < n:
            j = next((j for j in (i, i - 1, i + 1) if j in hard), i)
            hard[j] = s
    if jump is not None:
        # Inside fast action the frames around a cut already change a lot, so
        # the spike test's 3x bar misses it; a middling scene score with a
        # 1.5x local jump finds it. 0.15, not lower: at 0.12 a flash inside
        # one shot of Tears of Steel passed.
        for i in range(1, n):
            if (
                jump <= scores[i] <= SCENE
                and c[i] >= 8
                and not any(j in hard for j in (i - 1, i, i + 1))
            ):
                before = max(c[max(1, i - 3) : i] + [0.5])
                after = max(c[i + 1 : i + 4] + [0.5])
                if c[i] >= 1.5 * before and c[i] >= 1.5 * after:
                    hard[i] = scores[i]
    runs = []
    i = 0
    while i < n:
        if flat[i]:
            j = i
            while j + 1 < n and flat[j + 1]:
                j += 1
            runs.append((i, j))
            i = j + 1
        else:
            i += 1
    pictures = np.flatnonzero(~flat)
    first = int(pictures[0]) if len(pictures) else 0
    last = int(pictures[-1]) if len(pictures) else n - 1
    bounds = {}
    near_flat = np.zeros(n, bool)
    pad = int(fps * 1.5)
    for a, b in runs:
        if a <= first or b >= last or times[b] - times[a] > 1.5:
            continue  # leading, trailing, or long enough to be a shot of its own
        cut_in = any(a - 1 <= h <= a + 1 for h in hard)
        cut_out = any(b <= h <= b + 2 for h in hard)
        if cut_in and cut_out:
            continue  # cut to a flat frame and away again: a black beat or colour card
        near_flat[max(0, a - pad) : min(n, b + pad + 1)] = True
        m = means[(a + b) // 2]
        kind = "fade-black" if m < 20 else ("fade-white" if m > 200 else "fade-flat")
        bounds[(a + b) // 2] = (None, kind, times[b] - times[a] + 1 / fps, "flat run")
        for h in list(hard):
            if a - 1 <= h <= b + 1:
                del hard[h]
    for h, s in hard.items():
        if not any(abs(h - j) <= 1 for j in bounds):
            name = (
                "change spike"
                if s is None
                else "scene score" if s > SCENE else "scored jump"
            )
            bounds[h] = (s, "cut", 0, name)

    def z(i):
        g = G[i].astype(float)
        sd = g.std() or 1.0
        return (g - g.mean()) / sd

    taken = np.zeros(n + 1, int)
    taken[1:] = np.cumsum([i in bounds for i in range(n)])
    cand = []
    for k in sorted(
        {max(2, round(fps * 0.25)), max(3, round(fps * 0.5)), max(4, round(fps * 1.0))}
    ):
        if n - k <= k:
            continue
        idx = np.arange(k, n - k)
        dab = mad(G[2 * k :], G[: n - 2 * k])
        widest = np.lib.stride_tricks.sliding_window_view(cons[1:], 2 * k).max(1)[
            : len(idx)
        ]
        keep = (
            ~near_flat[idx]
            & ~flat[idx - k]
            & ~flat[idx + k]
            & (means[idx - k] >= 30)
            & (means[idx + k] >= 30)
            & (dab >= 20)
            & (taken[idx + k + 1] - taken[idx - k] == 0)
            & ~(widest > 0.5 * dab)
        )
        for i, d in zip(idx[keep].tolist(), dab[keep].tolist()):
            A, B, M = (G[j].astype(np.int16) for j in (i - k, i + k, i))
            err = float(np.abs(M - (A + B) / 2).mean())
            zd = float(np.abs(z(i - k) - z(i + k)).mean())
            if err < 0.25 * d:
                if zd < 0.45:
                    continue  # same picture at another brightness: a fade within the shot
                cand.append((i, k, d, err, "dissolve"))
            elif d >= 30 and zd >= 0.6 and i - 2 * k >= 0 and i + 2 * k < n:
                # Still before, still after, a different picture, but not a blend.
                if (
                    max(c[i - 2 * k + 1 : i - k + 1]) < 3
                    and max(c[i + k + 1 : i + 2 * k + 1]) < 3
                ):
                    cand.append((i, k, d, 0.0, "wipe-or-move"))
    cand.sort()
    groups = []
    for x in cand:
        if groups and x[0] - groups[-1][-1][0] <= max(2, round(fps * 0.25)):
            groups[-1].append(x)
        else:
            groups.append([x])
    for g in groups:
        # Off-centre windows of one dissolve can also look like a held-to-held change.
        diss = [x for x in g if x[4] == "dissolve"]
        g = diss or g
        best = max(g, key=lambda x: x[2] - 2 * x[3])
        if any(abs(best[0] - j) <= best[1] for j in bounds):
            continue
        span = times[g[-1][0]] - times[g[0][0]] + 2 * best[1] / fps
        kind = best[4]
        bounds[best[0]] = (
            None,
            kind,
            span,
            "blend test" if kind == "dissolve" else "held-to-held change",
        )
    return bounds


def change_per_second(grey, times, skip):
    """Mean frame-to-frame change (0-255 on 64x36 grey) per whole second, frames in skip left out.

    This is motion, camera moves and flicker inside shots: the frames that
    start a boundary would otherwise dominate it.
    """
    if len(grey) < 2:
        return []
    cons = mad(grey[1:], grey[:-1])
    sec = np.floor(np.asarray(times[1:])).astype(int)
    keep = np.array([i + 1 not in skip for i in range(len(cons))], bool)
    n = max(1, int(np.ceil(times[-1] + 1e-9)))
    total = np.bincount(sec[keep], cons[keep], minlength=n)[:n]
    count = np.bincount(sec[keep], minlength=n)[:n]
    return [round(float(t / c), 2) if c else 0.0 for t, c in zip(total, count)]


def detect(media, f):
    """Scene scores, boundary rows and change per second for one video, from one decode."""
    scores, grey = video_pass(media, f)
    fps = f["fps"] or 25
    times = [t for t, _ in scores]
    found = find_transitions(grey, times, fps, [s for _, s in scores])
    change = change_per_second(grey, times, set(found))
    rows = [
        {
            "time": times[i],
            "kind": kind,
            "pass": name,
            "detector": PASSES[name]["detector"],
            "transition_s": round(span, 3),
            "score": None if s is None else round(s, 4),
        }
        for i, (s, kind, span, name) in sorted(found.items())
    ]
    return scores, rows, change


def join(rows, cuts, times, fps, duration):
    """Add TransNetV2 cut times to the boundary rows, one-to-one within two frames.

    A cut inside a soft transition's span belongs to that transition. Only
    boundaries the shot list keeps can take a cut; pairing one with a boundary
    on the first or last frame would lose it.
    """
    index = {t: i for i, t in enumerate(times)}
    out = [dict(r) for r in keep(rows, duration, fps) if r["pass"] != "TransNetV2"]
    for r in out:
        r["detector"] = "reav"
    used = set()
    for t in cuts:
        i = index[t]
        best = None
        for k, r in enumerate(out):
            if k in used or r["detector"] != "reav":
                continue
            j = index[r["time"]]
            reach = 2 + (round(r["transition_s"] * fps / 2) if r["kind"] in SOFT else 0)
            if abs(i - j) <= reach and (best is None or abs(i - j) < best[0]):
                best = (abs(i - j), k)
        if best:
            used.add(best[1])
            out[best[1]]["detector"] = "reav + TransNetV2"
        else:
            out.append(
                {
                    "time": t,
                    "kind": "cut",
                    "pass": "TransNetV2",
                    "detector": "TransNetV2",
                    "transition_s": 0,
                    "score": None,
                }
            )
    return sorted(out, key=lambda r: r["time"])


LONG = 60


def keep(rows, duration, fps):
    """Boundaries in time order, dropping any within one frame of an edge or of the one before."""
    gap = 1 / fps if fps else 0.03
    kept = []
    for r in sorted(rows, key=lambda r: r["time"]):
        t = r["time"]
        if t <= gap or t >= duration - gap:
            continue
        if kept and t - kept[-1]["time"] < gap * 0.999:
            continue
        kept.append(r)
    return kept


def build_shots(rows, duration, fps):
    """Shots between the kept boundaries."""
    kept = keep(rows, duration, fps)
    edges = [0, *[r["time"] for r in kept], duration]
    shots = []
    for n, (a, b) in enumerate(zip(edges, edges[1:])):
        r = kept[n - 1] if n else {}
        shots.append(
            {
                "shot": n + 1,
                "start_time": a,
                "end_time": b,
                "transition_in": r.get("kind"),
                "transition_s": r.get("transition_s"),
                "pass": r.get("pass"),
                "detector": r.get("detector"),
                "score": r.get("score"),
                "flag": (
                    "no boundary for over 60 s: a long take, or transitions every pass missed"
                    if b - a > LONG
                    else None
                ),
            }
        )
    return kept, shots


def write(out, f, scores, rows, detectors):
    """Save shots.json for one boundary list and return the edits summary."""
    kept, shots = build_shots(rows, f["duration"], f["fps"])
    save_measure(out / "shots.json", shots)
    index = {t: i for i, (t, _) in enumerate(scores)}
    near = {index[r["time"]] + d for r in kept for d in (-1, 0, 1)}
    return {
        "frames": len(scores),
        "detectors": detectors,
        "boundaries": kept,
        "kinds": dict(Counter(r["kind"] for r in kept)),
        "passes": {
            p: PASSES[p]
            for p in sorted({r["pass"] for r in kept}, key=list(PASSES).index)
        },
        "candidates": [
            t for i, (t, s) in enumerate(scores) if s >= 0.2 and i not in near
        ],
        "long_shots": [s for s in shots if s["flag"]],
    }
