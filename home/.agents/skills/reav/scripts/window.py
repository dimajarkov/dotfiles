"""Every frame of a short window, with the timed evidence around it.

Ported from vre 1.1.0's window command. One decode at the native rate gives
frame sheets labelled with frame numbers and a frame-to-frame change value;
the measured words, onsets, beats and shot boundaries in the window sit
beside it in one JSON file.
"""

import bisect
import math
import re
import subprocess

import numpy as np
from PIL import Image, ImageDraw, ImageFont

from core import ff, load, register, save
from pictures import tile_box

LONGEST = 3.0
NOTE = (
    "diff_prev is the mean absolute change from the previous decoded frame (0-255) on 64x36 grey "
    "frames, the same scale as change.json: a lone spike is a cut or flash, a steady high run is "
    "fast motion or a camera move, near zero is a hold."
)
MOTION_NOTE = (
    "ratio well above 1: movement accents land on beats; well below 1: holds land on beats; "
    "near 1: no relation in this window. One window describes one window only."
)


def tc(t):
    ms = round(t * 1000)
    return f"{ms // 60000}:{ms // 1000 % 60:02}.{ms % 1000:03}"


def evidence(root, start, end, frames, fps):
    """Words, onsets, beats, boundaries and motion at beats inside [start, end)."""
    out = root / "measures"
    info = {}
    tr = load(out / "transcript.json")
    # Half a second either side catches a word that crosses the window's edge.
    info["words"] = [
        w for w in tr["words"] if w["start"] < end + 0.5 and w["end"] > start - 0.5
    ]
    if not info["words"]:
        info["segments"] = [
            s for s in tr["segments"] if s["start"] < end and s["end"] > start
        ]
    info["speech"] = {"method": tr["method"], "limits": tr.get("limits")}
    sound = load(out / "audio.json")
    info["onsets"] = [t for t in sound.get("onsets") or [] if start <= t < end]
    info["beats"] = [t for t in sound.get("beats") or [] if start <= t < end]
    info["tempo"] = sound.get("tempo")
    info["tempo_confidence"] = sound.get("tempo_confidence")
    shots = load(out / "shots.json")
    info["boundaries"] = [
        {
            "shot": s["shot"],
            "time": s["start_time"],
            "kind": s["transition_in"],
            "pass": s["pass"],
            "detector": s["detector"],
            "transition_s": s["transition_s"],
        }
        for s in shots
        if s["transition_in"] and start <= s["start_time"] < end
    ]
    info["cuts"] = [b["time"] for b in info["boundaries"] if b["kind"] == "cut"]
    inside = [s["shot"] for s in shots if s["start_time"] < end and s["end_time"] > start]
    info["shots"] = [inside[0], inside[-1]] if inside else []
    moved = [f for f in frames if f["diff_prev"] is not None]
    if info["beats"] and len(moved) > 4:
        beats = info["beats"]

        def near(t):
            i = bisect.bisect_left(beats, t)
            return min(abs(t - b) for b in beats[max(0, i - 1) : i + 1])

        # A beat frame is the decoded frame nearest the beat: within half a frame.
        on = [f["diff_prev"] for f in moved if near(f["t"]) <= 0.5 / fps + 1e-6]
        every = sum(f["diff_prev"] for f in moved) / len(moved)
        if on:
            mean_on = sum(on) / len(on)
            info["motion_at_beats"] = {
                "beat_frames": len(on),
                "mean_change_on_beat_frames": round(mean_on, 2),
                "mean_change_all_frames": round(every, 2),
                "ratio": round(mean_on / every, 2) if every else None,
                "note": MOTION_NOTE,
            }
    return info


def window(root, f, start, end):
    if end - start > LONGEST + 1e-9:
        raise ValueError(
            f"A window is at most {LONGEST:g} s; use strip or sheet for longer ranges"
        )
    fps = f["fps"] or 25
    tw, th = tile_box(f["aspect"], 240)
    cmd = ff(
        root / f["media"],
        "-map",
        f"0:{f['video_index']}",
        "-v",
        "info",
        "-vf",
        f"settb=AVTB,select='gte(pts,{round(start * 1e6)})*lt(pts,{round(end * 1e6)})',"
        f"scale={tw}:{th},showinfo",
        "-fps_mode",
        "passthrough",
        "-pix_fmt",
        "rgb24",
        "-f",
        "rawvideo",
        "-",
        start=start,
        end=end,
    )
    p = subprocess.run(cmd, check=True, capture_output=True)
    size = tw * th * 3
    times = [
        int(t) / 1_000_000
        for t in re.findall(rb"Parsed_showinfo_[^\n]+?\bpts:\s*(-?\d+)", p.stderr)
    ]
    n = min(len(p.stdout) // size, len(times))
    if not n:
        raise ValueError("No frames in this window")
    frames, pictures, prev = [], [], None
    for i in range(n):
        im = Image.frombytes("RGB", (tw, th), p.stdout[i * size : (i + 1) * size])
        grey = np.asarray(im.convert("L").resize((64, 36), Image.BILINEAR), float)
        d = None if prev is None else round(float(np.abs(grey - prev).mean()), 2)
        prev = grey
        t = times[i]
        frames.append(
            {"i": i, "t": round(t, 4), "tc": tc(t), "frame": round(t * fps), "diff_prev": d}
        )
        pictures.append(im)
    name = f"{start}-{end}-window"
    pad, lab, cols, rows = 4, 22, 6, 6
    per = cols * rows
    width = cols * (tw + pad) + pad
    font = ImageFont.load_default(size=15)
    files, sheets = [], []
    for offset in range(0, n, per):
        batch = range(offset, min(n, offset + per))
        height = pad + math.ceil(len(batch) / cols) * (th + lab + pad)
        sheet = Image.new("RGB", (width, height), "#141414")
        draw = ImageDraw.Draw(sheet)
        for k, i in enumerate(batch):
            x = pad + k % cols * (tw + pad)
            y = pad + k // cols * (th + lab + pad)
            sheet.paste(pictures[i], (x, y + lab))
            draw.text(
                (x + 2, y + 2),
                f"F{frames[i]['frame']}  {frames[i]['tc']}",
                fill="#9fe7ff",
                font=font,
            )
        file = f"sheets/{name}-{len(files) + 1:03}.jpg"
        sheet.save(root / file, quality=88)
        files.append(file)
        sheets.append(
            {"file": file, "first_frame": frames[batch[0]]["frame"], "last_frame": frames[batch[-1]]["frame"]}
        )
    info = {
        "start": start,
        "end": end,
        "fps": fps,
        "count": n,
        "cols": cols,
        "rows": rows,
        "cellw": tw,
        "cellh": th,
        "pad": pad,
        "lab": lab,
        "width": width,
        "sheets": sheets,
        "frames": frames,
        "note": NOTE,
        **evidence(root, start, end, frames, fps),
    }
    meta = f"sheets/{name}.json"
    save(root / meta, info)
    register(root, [*files, meta])
    top = sorted(
        (x for x in frames if x["diff_prev"] is not None), key=lambda x: -x["diff_prev"]
    )[:3]
    return {
        "files": files,
        "window": meta,
        "count": n,
        "fps": fps,
        "cuts": info["cuts"],
        "boundaries": info["boundaries"],
        "words": len(info["words"]),
        "onsets": len(info["onsets"]),
        "beats": len(info["beats"]),
        "motion_at_beats": info.get("motion_at_beats"),
        "largest_changes": [[x["tc"], x["frame"], x["diff_prev"]] for x in top],
    }
