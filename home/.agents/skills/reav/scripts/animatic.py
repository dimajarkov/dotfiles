# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2", "pillow>=10.1"]
# ///
"""Render a recipe as a timing animatic and write its edit decision list.

A flat colour per shot, a click on each planned beat over a low tone, the text
cards at their times, true silence where the recipe plans it, scaled to the
loudness target. Measure the result with fetch.py and measure.py in a new
evidence folder, then run verify.py.
"""

import bisect
import csv
import re
import subprocess
import tempfile
import wave
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

from core import Arguments, emit, main
from recipe import MIN_GREY_STEP, load_recipe, luma, tc

PALETTE = [
    (230, 57, 70),
    (29, 53, 87),
    (241, 196, 15),
    (42, 157, 143),
    (244, 162, 97),
    (69, 123, 157),
    (131, 56, 236),
    (255, 255, 255),
    (20, 20, 20),
    (88, 204, 2),
]
RATE = 48000


def fills(shots):
    """Each shot's flat colour: its own, or a palette colour the detector can tell from both neighbours.

    The detector reads grey, so two palette colours of equal brightness, such as
    a purple after a mid grey, would hide a planned cut.
    """
    out = []
    for i, shot in enumerate(shots):
        own = shot.get("_color")
        if own is not None:
            out.append(own)
            continue
        near = [out[-1]] if out else []
        if i + 1 < len(shots) and shots[i + 1].get("_color") is not None:
            near.append(shots[i + 1]["_color"])
        order = PALETTE[i % len(PALETTE) :] + PALETTE[: i % len(PALETTE)]
        out.append(
            next(
                (c for c in order if all(abs(luma(c) - luma(n)) >= 3 * MIN_GREY_STEP for n in near)),
                max(order, key=lambda c: min((abs(luma(c) - luma(n)) for n in near), default=0)),
            )
        )
    return out


def painter(r):
    W, H = r.get("width", 640), r.get("height", 360)
    font = ImageFont.load_default(size=max(12, H // 18))
    big = ImageFont.load_default(size=max(14, H // 12))
    cache = {}
    colours = fills(r["shots"])

    def frame(si, card):
        key = (si, card)
        if key in cache:
            return cache[key]
        shot = r["shots"][si]
        # A shot that sets its own colour is that flat colour with no label, so a
        # planned black is black. load_recipe keeps own-colour neighbours apart in
        # brightness and fills() does the same for palette shots.
        own = shot.get("_color")
        fill = colours[si]
        image = Image.new("RGB", (W, H), fill)
        draw = ImageDraw.Draw(image)
        if own is None:
            ink = (0, 0, 0) if luma(fill) > 140 else (255, 255, 255)
            draw.text(
                (12, 10),
                f"SHOT {si + 1} {shot.get('label', '')}"[:60],
                fill=ink,
                font=font,
            )
        if card is not None:
            text = r["_cards"][card][2]["text"][:60]
            box = draw.textbbox((0, 0), text, font=big)
            w, h = box[2] - box[0], box[3] - box[1]
            x, y = (W - w) // 2, H - h - 30
            draw.rectangle((x - 12, y - 10, x + w + 12, y + h + 14), fill=(0, 0, 0))
            draw.text((x - box[0], y - box[1]), text, fill=(255, 255, 255), font=big)
        cache[key] = image.tobytes()
        return cache[key]

    return W, H, frame


def lufs(path):
    log = subprocess.run(
        [
            "ffmpeg",
            "-nostdin",
            "-hide_banner",
            "-v",
            "info",
            "-i",
            str(path),
            "-af",
            "ebur128",
            "-f",
            "null",
            "-",
        ],
        capture_output=True,
        check=True,
    ).stderr.decode(errors="replace")
    found = re.findall(r"I:\s+(-?[\d.]+) LUFS", log)
    return float(found[-1]) if found else None


def sound(r, path):
    dur = r["_dur"]
    n = int(round(dur * RATE))
    t = np.arange(n) / RATE
    audio = 0.25 * np.sin(2 * np.pi * float(r.get("bed_hz", 110)) * t)
    k = np.arange(int(0.03 * RATE))
    click = 0.7 * np.exp(-k / (0.006 * RATE)) * np.sin(2 * np.pi * 1500 * k / RATE)
    for b in r["_beats"]:
        s = int(round(b * RATE))
        m = min(len(click), n - s)
        audio[s : s + m] += click[:m]
    for a, z, _ in r["_silences"]:
        audio[int(round(a * RATE)) : int(round(z * RATE))] = 0

    def write(gain):
        pcm = (np.clip(audio * gain, -1, 1) * 32767).astype("<i2")
        with wave.open(str(path), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(pcm.tobytes())

    gain = 0.5
    write(gain)
    target = r.get("loudness_lufs")
    if target is not None:
        for _ in range(4):
            got = lufs(path)
            if got is None or abs(got - target) < 0.2:
                break
            gain *= 10 ** ((target - got) / 20)
            write(gain)
        if gain > 1.9:
            raise ValueError(
                "loudness_lufs: too loud for the animatic's tone without clipping"
            )


def animatic():
    p = Arguments(allow_abbrev=False)
    p.add_argument("recipe", type=Path)
    p.add_argument("out", type=Path, help="the animatic to write, ending in .mp4")
    a = p.parse_args()
    r = load_recipe(a.recipe)
    out = a.out.absolute()
    if out.suffix != ".mp4" or out.exists():
        raise ValueError("out: expected a new .mp4 path")
    out.parent.mkdir(parents=True, exist_ok=True)
    fps, starts = r["_fps"], r["_starts"]
    W, H, frame = painter(r)
    with tempfile.TemporaryDirectory() as temp:
        video, wav = Path(temp) / "v.mp4", Path(temp) / "a.wav"
        enc = subprocess.Popen(
            [
                "ffmpeg",
                "-nostdin",
                "-v",
                "error",
                "-y",
                "-f",
                "rawvideo",
                "-pix_fmt",
                "rgb24",
                "-s",
                f"{W}x{H}",
                "-r",
                f"{fps:g}",
                "-i",
                "-",
                "-c:v",
                "libx264",
                "-preset",
                "veryfast",
                "-crf",
                "20",
                "-g",
                str(int(fps * 2)),
                "-pix_fmt",
                "yuv420p",
                str(video),
            ],
            stdin=subprocess.PIPE,
        )
        cards = r["_cards"]
        for i in range(int(round(r["_dur"] * fps))):
            # Sample each frame at its middle so a cut on a frame boundary starts on that frame.
            t = (i + 0.5) / fps
            si = bisect.bisect_right(starts, t) - 1
            card = next(
                (k for k, (a0, z0, _) in enumerate(cards) if a0 <= t < z0), None
            )
            enc.stdin.write(frame(si, card))
        enc.stdin.close()
        if enc.wait():
            raise ValueError("Video encoding failed")
        sound(r, wav)
        subprocess.run(
            [
                "ffmpeg",
                "-nostdin",
                "-v",
                "error",
                "-y",
                "-i",
                str(video),
                "-i",
                str(wav),
                "-map",
                "0:v",
                "-map",
                "1:a",
                "-c:v",
                "copy",
                "-c:a",
                "aac",
                "-b:a",
                "192k",
                "-shortest",
                str(out),
            ],
            check=True,
        )
    edl = out.with_suffix(".edl.csv")
    bounds = starts + [r["_dur"]]
    with edl.open("w", newline="", encoding="utf8") as file:
        w = csv.writer(file)
        w.writerow(
            ["shot", "label", "record_in", "record_out", "length_s", "start_frame"]
        )
        for i, s in enumerate(r["shots"]):
            w.writerow(
                [
                    i + 1,
                    s.get("label", ""),
                    tc(bounds[i]),
                    tc(bounds[i + 1]),
                    round(bounds[i + 1] - bounds[i], 3),
                    round(bounds[i] * fps),
                ]
            )
    emit(
        {
            "animatic": str(out),
            "edl": str(edl),
            "shots": len(starts),
            "beats": len(r["_beats"]),
            "text_cards": len(cards),
            "silences": len(r["_silences"]),
            "plan": r["_notes"],
            "next": "fetch.py NEW_FOLDER -- ANIMATIC, measure.py NEW_FOLDER, then verify.py EVIDENCE NEW_FOLDER",
        }
    )


if __name__ == "__main__":
    main(animatic)
