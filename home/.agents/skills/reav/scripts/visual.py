import itertools

import numpy as np
from PIL import Image

from core import ff, register, run, save_measure
from cuts import detect, write


def scenes(root, f):
    scores, rows, change = detect(root.parent / f["media"], f)
    save_measure(root / "scores.json", scores)
    save_measure(root / "change.json", change)
    return write(root, f, scores, rows, ["reav"])


def repeats(images, duration):
    x = images[::4].reshape(-1, 1344).astype("float32")
    x -= x.mean(1, keepdims=True)
    x /= np.linalg.norm(x, axis=1, keepdims=True) + 1e-6
    n = len(x)
    if n < 10:
        return []
    # Sum correlation across pixels in blocks instead of keeping an n by n matrix.
    power = np.zeros(n + 1)
    for i in range(0, x.shape[1], 32):
        power += (np.abs(np.fft.rfft(x[:, i : i + 32], n=2 * n, axis=0)) ** 2).sum(1)
    means = np.fft.irfft(power)[:n] / np.arange(n, 0, -1)
    result = []
    for lag in sorted(range(5, n - min(20, n // 3)), key=lambda k: -means[k])[:6]:
        matched = (x[:-lag] * x[lag:]).sum(1) > 0.85
        edges = np.flatnonzero(np.diff(np.r_[False, matched, False])).tolist()
        stretches = [
            [a, min(b, duration - lag)]
            for a, b in zip(edges[::2], edges[1::2])
            if b - a >= 3
        ]
        result.append(
            {
                "lag": lag,
                "similarity": round(float(means[lag]), 4),
                "stretches": stretches,
            }
        )
    return result


def colours(root, f):
    raw = run(
        ff(
            root.parent / f["media"],
            "-map",
            f"0:{f['video_index']}",
            "-vf",
            "fps=4:round=up,scale=32:14:flags=area",
            "-pix_fmt",
            "rgb24",
            "-f",
            "rawvideo",
            "-",
        )
    )
    a = np.frombuffer(raw, dtype=np.uint8).reshape(-1, 14, 32, 3)
    if not len(a):
        raise ValueError("No thumbnails")
    bar = a.mean(2).astype("uint8").transpose(1, 0, 2)
    Image.fromarray(bar).resize((min(len(a) * 2, 3000), 120)).save(root / "barcode.png")
    register(root.parent, ["measures/barcode.png"])
    hist = []
    for frame in a:
        hsv = np.asarray(Image.fromarray(frame).convert("HSV"), dtype=int)
        bins = hsv[:, :, 0] * 12 // 256 * 4 + hsv[:, :, 1] // 64
        hist.append(np.bincount(bins.ravel(), minlength=48) / 448)
    h = np.array(hist)
    scores = np.zeros(len(a))
    for i in range(4, len(a) - 3):
        scores[i] = 0.5 * np.abs(h[i - 4 : i].mean(0) - h[i : i + 4].mean(0)).sum()
    peaks = [
        [i / 4, round(float(s), 4)]
        for i, s in enumerate(scores)
        if s > 0.28
        and np.argmax(scores[max(0, i - 6) : i + 7]) + max(0, i - 6) == i
        and i / 4 < f["duration"]
    ]
    bounds = [0, *[t for t, _ in peaks], f["duration"]]
    palettes = []
    for start, end in itertools.pairwise(bounds):
        chunk = a[int(4 * start) : max(int(4 * start) + 1, round(4 * end))]
        image = Image.fromarray(chunk.reshape(-1, 32, 3)).quantize(5)
        rgb = image.getpalette()
        colors = [
            "#{:02x}{:02x}{:02x}".format(*tuple(rgb[j * 3 : j * 3 + 3]))
            for _, j in sorted(image.getcolors(), reverse=True)
        ]
        palettes.append({"start": start, "end": end, "colors": colors})
    result = {
        "palette_boundaries": peaks,
        "palettes": palettes,
        "repeats": repeats(a, f["duration"]),
    }
    save_measure(root / "visual.json", result)
    return result
