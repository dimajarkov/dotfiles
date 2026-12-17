"""Private CPU worker for extra.py. Only the parent writes evidence."""

import contextlib
import json
import subprocess
import sys

from core import ff, load, open_folder, parser, run


def speech(media, facts, out):
    import numpy as np
    from faster_whisper import WhisperModel

    pcm = run(
        ff(
            media,
            "-map",
            "0:a:0",
            "-af",
            "aresample=async=1:first_pts=0",
            "-ar",
            "16000",
            "-ac",
            "1",
            "-f",
            "f32le",
            "-",
        )
    )
    model = WhisperModel("tiny", device="cpu", compute_type="int8", cpu_threads=3)
    segments, info = model.transcribe(
        np.frombuffer(pcm, "<f4"), word_timestamps=True, vad_filter=True
    )
    rows = [
        {
            "start": w.start,
            "end": min(w.end, facts["duration"]),
            "text": w.word.strip(),
            "probability": w.probability,
        }
        for segment in segments
        for w in segment.words
        if w.start < facts["duration"] and w.word.strip()
    ]
    return {
        "model": "Whisper tiny",
        "language": info.language,
        "audio_seconds": len(pcm) / 64000,
        "rows": rows,
        "limits": "First audio stream; estimated words and times. Music, silence and overlapping speech can fool recognition.",
    }


def frames(media, facts, out, size, stride, fmt="bgr24"):
    import numpy as np

    width, height = size
    count = width * height * 3
    # Use the same decoded frame numbers as the scene pass, including on VFR input.
    times = load(out / "scores.json")
    filters = f"select='not(mod(n,{stride}))',scale={width}:{height}:flags=area"
    cmd = ff(
        media,
        "-map",
        f"0:{facts['video_index']}",
        "-vf",
        filters,
        "-fps_mode",
        "passthrough",
        "-pix_fmt",
        fmt,
        "-f",
        "rawvideo",
        "-",
    )
    with subprocess.Popen(cmd, stdout=subprocess.PIPE) as proc:
        for t, _ in times[::stride]:
            raw = proc.stdout.read(count)
            if len(raw) != count:
                raise ValueError("Fewer frames than the scene pass")
            yield t, np.frombuffer(raw, np.uint8).reshape(height, width, 3)
        if proc.stdout.read(1) or proc.wait():
            raise ValueError("Decode differs from the scene pass")


def colours(crop):
    import numpy as np

    # Estimate the surround from the box edge and ink from the contrasting tail.
    edge = np.concatenate((crop[0], crop[-1], crop[:, 0], crop[:, -1]))
    bg = np.median(edge, axis=0)
    contrast = np.linalg.norm(crop - bg, axis=2)
    ink = np.median(crop[contrast >= np.percentile(contrast, 90)], axis=0)
    return [
        "#{:02x}{:02x}{:02x}".format(*tuple(c[::-1].astype(int))) for c in (ink, bg)
    ]


def ocr(media, facts, out):
    import numpy as np
    from rapidocr_onnxruntime import RapidOCR

    engine = RapidOCR(intra_op_num_threads=2, inter_op_num_threads=1)
    stride = max(1, round(facts["fps"] / 2))
    w, h = facts["width"], facts["height"]
    scale = min(1, 1280 / max(w, h))
    size = max(1, round(w * scale)), max(1, round(h * scale))
    rows = []
    pending = []
    samples = 0
    for t, image in frames(media, facts, out, size, stride):
        for row in pending:
            row["end"] = t
        pending = []
        samples += 1
        detections, _ = engine(image)
        for points, text, score in detections or []:
            x, y = np.maximum(0, np.floor(np.min(points, axis=0))).astype(int)
            r, b = np.minimum(size, np.ceil(np.max(points, axis=0))).astype(int)
            if r <= x or b <= y:
                continue
            ink, bg = colours(image[y:b, x:r])
            box = [
                round(float(i) * ratio)
                for i, ratio in zip(
                    (x, y, r - x, b - y), (w / size[0], h / size[1]) * 2
                )
            ]
            pending.append(
                {
                    "start": t,
                    "end": facts["duration"],
                    "text": text,
                    "confidence": float(score),
                    "box": box,
                    "ink": ink,
                    "surround": bg,
                }
            )
        rows.extend(pending)
    return {
        "model": "RapidOCR",
        "stride_frames": stride,
        "samples": samples,
        "rows": rows,
        "limits": "One row per sampled line, not continuous visibility. Native xywh; approximate colours, not font metrics. Brief or stylized text may be missed.",
    }


def transform(a, b):
    import cv2
    import numpy as np

    pts = cv2.goodFeaturesToTrack(a, 240, 0.01, 6)
    if pts is None or len(pts) < 8:
        return None
    next_pts, status, _ = cv2.calcOpticalFlowPyrLK(a, b, pts, None)
    ok = status.ravel() == 1
    if ok.sum() < 8:
        return None
    matrix, inliers = cv2.estimateAffinePartial2D(
        pts[ok], next_pts[ok], ransacReprojThreshold=1.5
    )
    if matrix is None or inliers.sum() < max(8, ok.sum() * 0.5):
        return None
    h, w = a.shape
    center = np.array([w / 2, h / 2])
    shift = matrix @ np.r_[center, 1] - center
    return [*shift / max(h, w), np.linalg.norm(matrix[:, 0]) - 1]


def classify(steps):
    import numpy as np

    good = [s for s in steps if s is not None]
    if not good or len(good) < len(steps) / 2:
        return "unknown"
    x, y, z = np.mean(good, axis=0)
    travel = np.mean(np.linalg.norm(np.array(good)[:, :2], axis=1))
    if abs(z) > 0.003 and abs(z) > max(abs(x), abs(y)):
        return "zoom"
    if travel < 0.002:
        return "static"
    if np.hypot(x, y) < 0.55 * travel:
        return "handheld"
    return "pan" if abs(x) > abs(y) else "tilt"


def motion(media, facts, out):
    import cv2

    shots = load(out / "shots.json")
    steps = [[] for _ in shots]
    # Pairs inside a fade, dissolve or wipe compare two pictures, not one camera.
    blend = [
        (
            s["start_time"] - s["transition_s"] / 2,
            s["start_time"] + s["transition_s"] / 2,
        )
        for s in shots
        if s["transition_s"]
    ]
    stride = max(1, round(facts["fps"] / 6))
    w, h = facts["width"], facts["height"]
    size = tuple(max(1, round(s * 400 / max(w, h))) for s in (w, h))
    i = 0
    prev = None
    for t, image in frames(media, facts, out, size, stride):
        while i + 1 < len(shots) and t >= shots[i]["end_time"]:
            i += 1
            prev = None
        gray = cv2.cvtColor(image, cv2.COLOR_BGR2GRAY)
        if any(a <= t <= b for a, b in blend):
            prev = None
            continue
        if prev is not None:
            steps[i].append(transform(prev, gray))
        prev = gray
    rows = [
        {
            "start": s["start_time"],
            "end": s["end_time"],
            "kind": "inferred",
            "motion": classify(seq),
            "pairs": len(seq),
            "usable": sum(x is not None for x in seq),
        }
        for s, seq in zip(shots, steps)
    ]
    return {
        "kind": "inferred",
        "detectors": load(out / "edits.json")["detectors"],
        "stride_frames": stride,
        "rows": rows,
        "limits": "Dominant apparent motion only, skipping frames inside fades, dissolves and wipes. Subjects, parallax, animation, reframing and missed cuts can mimic camera moves.",
    }


def transnet(media, facts, out):
    import numpy as np
    import torch
    from transnetv2_pytorch import TransNetV2

    torch.set_num_threads(3)
    model = TransNetV2(device="cpu").eval()
    times = []
    probs = []
    window = []

    # TransNet keeps the middle 50 predictions of each 100-frame window.
    # Carry 25 context frames on either side without buffering the entire film.
    def predict():
        with torch.inference_mode():
            single, _ = model.predict_raw(torch.from_numpy(np.stack(window))[None])
        probs.extend(single[0, 25:75, 0].tolist())
        del window[:50]

    for t, image in frames(media, facts, out, (48, 27), 1, "rgb24"):
        if not times:
            window.extend([image] * 25)
        times.append(t)
        window.append(image)
        if len(window) == 100:
            predict()
    while len(probs) < len(times):
        window.extend([window[-1]] * (100 - len(window)))
        predict()
    # The first frame after a positive run opens the next scene.
    learned = [
        i
        for i in range(1, len(times))
        if probs[i - 1] > 0.5 and probs[i] <= 0.5 and times[i] < facts["duration"]
    ]
    # Compare with the frame-based passes only, even after an earlier join.
    cuts = {
        r["time"]
        for r in load(out / "edits.json")["boundaries"]
        if r["pass"] != "TransNetV2"
    }
    scene = [i for i, t in enumerate(times) if t in cuts]
    rows = []
    i = j = 0
    while i < len(scene) or j < len(learned):
        a = scene[i] if i < len(scene) else len(times) + 3
        b = learned[j] if j < len(learned) else len(times) + 3
        match = abs(a - b) <= 2
        row = {
            "start": times[min(a, b)],
            "status": "both" if match else "reav_only" if a < b else "transnet_only",
        }
        if match or a < b:
            row["reav"] = times[a]
            i += 1
        if match or b < a:
            row["transnet"] = times[b]
            j += 1
        rows.append(row)
    return {
        "model": "TransNetV2",
        "frames": len(times),
        "rows": rows,
        "counts": {
            key: sum(r["status"] == key for r in rows)
            for key in ("both", "reav_only", "transnet_only")
        },
        "limits": "One-to-one matches within two decoded frames against the frame-based boundaries, soft transitions included; check disagreements visually. TransNetV2 cuts join shots.json.",
    }


if __name__ == "__main__":
    functions = {"speech": speech, "motion": motion, "ocr": ocr, "transnet": transnet}
    p = parser()
    p.add_argument("view", choices=functions)
    p.add_argument("--approved", action="store_true", required=True)
    args = p.parse_args()
    facts = open_folder(args.folder)["facts"]
    with contextlib.redirect_stdout(sys.stderr):
        data = functions[args.view](
            args.folder / facts["media"], facts, args.folder / "measures"
        )
    print(json.dumps(data, allow_nan=False))
