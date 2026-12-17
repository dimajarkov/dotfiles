"""Finish: how much shading, movement and spectrum a video uses.

A film can match a reference's cuts, pace and loudness and still sit far below
it: flat cards against lit photography, holds against motion, a thin near-mono
track against a full mix. These readings put numbers beside that gap.
"""

import itertools
import statistics
import subprocess

import numpy as np

from core import ff, load, save_measure

LIMITS = (
    "These read texture, movement and spectrum, not taste: how much shading, motion and "
    "frequency range a video uses, never whether it looks or sounds good. Shaded share reads "
    "soft gradients on frames 320 px wide after a 5 x 5 median and a 3 x 3 mean, so grain is "
    "not read as shading; faint hard lines read as a little shading, and heavy compression and "
    "flat dark frames lower it. "
    "Band counts say how much of the spectrum is in use, not what is playing."
)
WIDTH = 320
# A second whose mean change inside shots (0-255, change.json) is under this is a hold.
STILL = 0.3
RATE = 48000
BANDS = {"sub": 0, "bass": 60, "mid": 250, "presence": 2000, "air": 6000}
# Third-octave centres from 25 Hz up to 20 kHz.
THIRDS = 25 * 2 ** (np.arange(30) / 3)
# A side under -80 dB against the mid is two copies of one channel.
SILENT_SIDE = 1e-8


def settle(y):
    """A 5 x 5 median, then a 3 x 3 mean: grain and coding noise go, hard edges stay steep.

    Without it grain on a flat card reads as shading: a plain card measured 0%
    shaded and 87% with grain of 8 levels on it. The median alone left a grainy
    flat drawing at 39% against 4% without grain; the mean after it takes what
    the median leaves, at 12% against 9%.
    """
    view = np.lib.stride_tricks.sliding_window_view
    y = np.median(view(np.pad(y, 2, mode="edge"), (5, 5)), axis=(2, 3))
    return view(np.pad(y, 1, mode="edge"), (3, 3)).mean((2, 3))


def texture(rgb):
    """One frame's tones, shading, flatness and colourfulness; None for a black frame."""
    a = rgb.astype("float32")
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    y = 0.2126 * r + 0.7152 * g + 0.0722 * b
    if y.max() < 16:
        return None
    y = settle(y)
    h = np.histogram(y, bins=64, range=(0, 256))[0] / y.size
    h = h[h > 0]
    box = np.lib.stride_tricks.sliding_window_view(y, (3, 3))
    step = np.maximum(abs(np.diff(y, axis=1))[:-1], abs(np.diff(y, axis=0))[:, :-1])
    rg, yb = r - g, (r + g) / 2 - b
    return {
        "tones_bits": max(0.0, float(-(h * np.log2(h)).sum())),
        # Over 0.75 is more than one channel's rounding step; under 8 is a gradient, not an edge.
        "shaded_share": float(((step > 0.75) & (step < 8)).mean()),
        "flat_share": float((box.max((2, 3)) - box.min((2, 3)) <= 1.5).mean()),
        # Hasler and Süsstrunk, 2003.
        "colourfulness": float(
            np.hypot(rg.std(), yb.std()) + 0.3 * np.hypot(rg.mean(), yb.mean())
        ),
    }


def picture(media, f):
    w, h = map(int, f["aspect"].split(":"))
    h = max(2, round(WIDTH * h / w / 2) * 2)
    size = WIDTH * h * 3
    rows, read = [], 0
    # fps=2 rounds a clip under a quarter second to no frame; then read its first.
    for rate, first in (("fps=2,", []), ("", ["-frames:v", "1"])):
        with subprocess.Popen(
            ff(
                media,
                "-map",
                f"0:{f['video_index']}",
                "-vf",
                f"{rate}scale={WIDTH}:{h}:flags=area",
                *first,
                "-pix_fmt",
                "rgb24",
                "-f",
                "rawvideo",
                "-",
            ),
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        ) as process:
            while len(raw := process.stdout.read(size)) == size:
                read += 1
                row = texture(np.frombuffer(raw, np.uint8).reshape(h, WIDTH, 3))
                if row:
                    rows.append(row)
            if process.wait():
                raise ValueError("Video decoding failed")
        if read:
            break

    def spread(key):
        values = [row[key] for row in rows]
        return [round(float(np.percentile(values, p)), 3) for p in (10, 50, 90)]

    return {"frames": len(rows)} | {
        key: spread(key) if rows else None
        for key in ("tones_bits", "shaded_share", "flat_share", "colourfulness")
    }


def sound(media):
    n, hop = 8192, 4096
    freq = np.fft.rfftfreq(n, 1 / RATE)
    spans = [
        *itertools.pairwise([*BANDS.values(), np.inf]),
        *((c / 2 ** (1 / 6), c * 2 ** (1 / 6)) for c in THIRDS),
    ]
    groups = np.array([(freq >= a) & (freq < z) for a, z in spans], float)
    window = np.hanning(n)
    # Band sums per frame stand in for whole spectra, so a long film stays small.
    rows, loud = [], []
    tail = np.zeros((0, 2), "float32")
    power, peak, count = np.zeros(2), 0.0, 0
    with subprocess.Popen(
        ff(
            media,
            "-map",
            "0:a:0",
            "-ac",
            "2",
            "-ar",
            str(RATE),
            "-f",
            "f32le",
            "-",
        ),
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    ) as process:
        while chunk := process.stdout.read(8 * hop * 64):
            x = np.frombuffer(chunk[: len(chunk) // 8 * 8], "<f4").reshape(-1, 2)
            mid, side = (x[:, 0] + x[:, 1]) / 2, (x[:, 0] - x[:, 1]) / 2
            power += [(v.astype(float) ** 2).sum() for v in (mid, side)]
            peak = max(peak, float(abs(x).max(initial=0)))
            count += len(x)
            tail = np.concatenate([tail, x])
            if len(tail) >= n:
                frames = np.lib.stride_tricks.sliding_window_view(tail, n, axis=0)[
                    ::hop
                ]
                # Both channels' power, not the mid's: a mix that cancels in mono still sounds.
                p = (abs(np.fft.rfft(frames * window, axis=2)) ** 2).mean(1)
                rows.append(p @ groups.T)
                loud.append(p.sum(1))
                tail = tail[len(p) * hop :]
        if process.wait():
            raise ValueError("Audio decoding failed")
    result = {
        "bands_db": None,
        "bands_within_20db": None,
        "side_to_mid_db": None,
        "crest_db": None,
    }
    if not power.any():
        return result
    if power[1] > power[0] * SILENT_SIDE:
        # Capped at 60 dB over: a mid of nothing is a mix that cancels in mono.
        ratio = power[1] / max(power[0], power[1] * 1e-6)
        result["side_to_mid_db"] = round(float(10 * np.log10(ratio)), 1)
    # Mid and side power sum to the mean power of the two channels.
    result["crest_db"] = round(
        float(20 * np.log10(peak / np.sqrt(power.sum() / count))), 1
    )
    loud = np.concatenate(loud) if loud else np.zeros(0)
    if loud.any():
        # Frames 40 dB under the loudest are silence between sounds, not the mix.
        heard = loud > loud.max() * 1e-4
        level, total = np.concatenate(rows)[heard].mean(0), loud[heard].mean()
        thirds = level[len(BANDS) :]
        result["bands_db"] = {
            k: round(float(10 * np.log10(v / total + 1e-12)), 1)
            for k, v in zip(BANDS, level)
        }
        result["bands_within_20db"] = int((thirds > thirds.max() / 100).sum())
    return result


def finish(out, f):
    media = out.parent / f["media"]
    change = load(out / "change.json") if (out / "change.json").exists() else []
    result = {
        "picture": picture(media, f),
        "motion": {
            "still_share": round(sum(c < STILL for c in change) / len(change), 3),
            "change_median": round(statistics.median(change), 2),
        }
        if change
        else None,
        "sound": sound(media) if f["audio"] else None,
        "limits": LIMITS,
    }
    save_measure(out / "finish.json", result)
    return result
