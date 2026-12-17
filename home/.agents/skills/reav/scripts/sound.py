import re
import subprocess

import numpy as np

from core import ff


def rhythm(onsets):
    # 120 envelopes/s; score a dominant pulse, not a claim of metre or downbeat.
    if len(onsets) < 480 or not np.any(onsets):
        return None, [], None
    x = np.array(onsets)
    x = np.minimum(x, x.mean() * 6)
    x -= x.mean()
    corr = np.fft.irfft(abs(np.fft.rfft(x, n=2 * len(x))) ** 2)[:900]
    if corr[0] <= 0:
        return None, [], None
    corr /= corr[0]
    lag = max(range(36, 104), key=lambda k: corr[k] + 0.5 * corr[2 * k])
    if corr[lag] < 0.08:
        return None, [], round(float(corr[lag]), 3)
    # Refine spacing over eight cycles to reduce cumulative grid drift.
    period = max(range(8 * lag - 12, 8 * lag + 13), key=lambda k: corr[k]) / 8
    grid = np.arange(0, len(x), period)
    phase = max(
        range(round(period)),
        key=lambda i: x[(grid[grid + i < len(x)] + i).astype(int)].mean(),
    )
    return (
        round(7200 / period, 2),
        [round(i / 120, 4) for i in np.arange(phase, len(x), period)],
        round(float(corr[lag]), 3),
    )


def pick_onsets(flux):
    """Onset times from the 120/s spectral flux: local peaks over mean + 1.5 sd in a 1 s window, 70 ms apart."""
    x = np.asarray(flux, float)
    if len(x) < 3 or not np.any(x):
        return []
    k = np.ones(121) / 121
    # numpy's "same" mode returns as many values as the longer input: 121 for
    # under a second of sound. The centre of "full" keeps len(x).
    mean = np.convolve(x, k)[60 : 60 + len(x)]
    sd = np.sqrt(np.maximum(0, np.convolve(x * x, k)[60 : 60 + len(x)] - mean**2))
    # The floor keeps near-silent hiss from counting; 5% of the 99th percentile.
    floor = 0.05 * np.percentile(x, 99)
    peaks = (
        np.flatnonzero(
            (x[1:-1] > mean[1:-1] + 1.5 * sd[1:-1])
            & (x[1:-1] >= x[:-2])
            & (x[1:-1] >= x[2:])
            & (x[1:-1] > floor)
        )
        + 1
    )
    out, last = [], -100
    for i in peaks.tolist():
        if i - last >= 9:
            out.append(round(i / 120, 3))
            last = i
    return out


def audio(media, f, cuts):
    if not f["audio"]:
        return {
            "tempo": None,
            "beats": [],
            "energy_db_per_s": [],
            "brightness_hz": [],
            "silence": [],
            "status": "no audio",
        }
    cmd = ff(
        media,
        "-map",
        "0:a:0",
        "-v",
        "info",
        "-af",
        "silencedetect=n=-45dB:d=0.3,ebur128=peak=true:framelog=verbose",
        "-f",
        "null",
        "-",
    )
    log = subprocess.run(cmd, capture_output=True, check=True).stderr.decode(
        errors="replace"
    )

    def reading(key):
        match = re.findall(key + r":\s+(-?[\d.]+)", log)
        return float(match[-1]) if match else None

    silence = [
        [float(a), float(b)]
        for a, b in re.findall(
            r"silence_start: (\S+).*?silence_end: (\S+)", log, re.DOTALL
        )
    ]
    energy = []
    brightness = []
    onsets = []
    prev = np.zeros(257)
    tail = np.zeros(380)
    heard = 0
    with subprocess.Popen(
        ff(
            media,
            "-map",
            "0:a:0",
            "-af",
            "aresample=12000:async=1:first_pts=0",
            "-ac",
            "1",
            "-f",
            "f32le",
            "-",
        ),
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    ) as process:
        while chunk := process.stdout.read(48000):
            y = np.frombuffer(chunk, dtype="<f4")
            heard += len(y)
            energy.append(round(float(10 * np.log10(max(1e-12, (y * y).mean()))), 2))
            samples = np.r_[tail, y, np.zeros(-len(y) % 100)]
            tail = samples[-380:]
            windows = np.lib.stride_tricks.sliding_window_view(samples, 480)[
                ::100
            ] * np.hanning(480)
            spectra = abs(np.fft.rfft(windows, 512))
            mean = spectra.mean(0)
            brightness.append(
                round(float(mean @ np.linspace(0, 6000, 257) / (mean.sum() + 1e-10)), 1)
            )
            mag = np.log1p(10 * spectra)
            onsets.extend(
                np.maximum(0, np.diff(mag, axis=0, prepend=prev[None, :])).sum(1)
            )
            prev = mag[-1]
        if process.wait():
            raise ValueError("Audio decoding failed")
    tempo, beats, confidence = rhythm(onsets)
    beats = [t for t in beats if t < f["duration"]]
    picked = [t for t in pick_onsets(onsets) if t < f["duration"]]
    result = {
        "tempo": tempo,
        "tempo_confidence": confidence,
        "beats": beats,
        "onsets": picked,
        "energy_db_per_s": energy,
        "brightness_hz": brightness,
        "silence": silence,
        # ebur128 gates 400 ms blocks; with none complete it prints its -70 LUFS floor.
        "lufs": reading("I") if heard >= 0.4 * 12000 else None,
        "range_lu": reading("LRA"),
        "true_peak_dbfs": reading("Peak"),
    }
    if beats:
        result["beat_support"] = round(
            sum(near(picked, t, 0.07) for t in beats) / len(beats), 3
        )
        result["cut_alignment"] = cut_alignment(beats, cuts, f["duration"])
    if picked:
        result["onset_alignment"] = cut_alignment(picked, cuts, f["duration"], 0.0625)
    return result


def near(times, t, radius):
    i = np.searchsorted(times, t)
    return any(abs(t - x) <= radius for x in times[max(0, i - 1) : i + 1])


def cut_alignment(beats, cuts, duration, radius=0.125):
    """Hard cuts within radius seconds of the beat grid (or onsets), against chance.

    Soft transitions are left out: their time is the middle of a blend, not an edit point.
    Chance is the share of the timeline within radius of a mark, overlaps counted once.
    """
    covered, reach = 0.0, 0.0
    for t in beats:
        a, b = max(0.0, t - radius, reach), min(t + radius, duration)
        covered += max(0.0, b - a)
        reach = max(reach, b)
    hits = sum(near(beats, t, radius) for t in cuts)
    return {
        "hits": int(hits),
        "total": len(cuts),
        "radius_s": radius,
        "chance": round(covered / duration, 4),
        "counts": "hard cuts only",
    }
