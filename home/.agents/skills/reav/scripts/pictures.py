import bisect
import io
import math
import re
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

from core import ff, register, run, save


def extract(
    root, f, start, end, step=None, frame=False, crop=None, overview=False, shots=None
):
    media = root / f["media"]
    stream = ["-map", f"0:{f['video_index']}"]
    name = "overview" if overview else f"{start}-{end}-{step or 'strip'}"
    if shots is not None:
        name = f"{start}-{end}-shots"
    if frame:
        name = (
            f"frames/{start}"
            + ("" if not crop else "-" + "-".join(map(str, crop)))
            + ".png"
        )
        raw = run(
            ff(
                media,
                *stream,
                "-frames:v",
                "1",
                "-f",
                "image2pipe",
                "-vcodec",
                "png",
                "-",
                start=start,
            )
        )
        if not raw:
            raise ValueError("No frame at or after this time")
        import io

        image = Image.open(io.BytesIO(raw))
        if crop:
            x, y, w, h = crop
            if (
                min(x, y) < 0
                or min(w, h) <= 0
                or x + w > image.width
                or y + h > image.height
            ):
                raise ValueError("Crop outside frame")
            image = image.crop((x, y, x + w, y + h))
        image.save(root / name)
        register(root, [name])
        return {"files": [name], "size": image.size}
    cw = 188
    w, h = map(int, f["aspect"].split(":"))
    ch = min(1500, max(1, round(cw * h / w)))
    pad = 4
    lab = 20
    cols = 8
    rows = min(7, 1564 // (ch + lab + pad))
    width = cols * (cw + pad) + pad
    per = rows * cols
    files = []
    times = []
    font = ImageFont.load_default(size=14)
    # Match scene scoring in integer microseconds; printed pts_time rounds short shots.
    select = f"gte(pts,{round(start * 1e6)})*lt(pts,{round(end * 1e6)})"
    if shots is not None:
        # Count crossings rather than sampling by interval, including one-frame shots.
        select += (
            "*(isnan(prev_selected_t)"
            + "".join(
                f"+gte(pts,{round(t * 1e6)})*lt(prev_selected_pts,{round(t * 1e6)})"
                for t in shots[1:]
            )
            + ")"
        )
    if step:
        select += f"*(isnan(prev_selected_t)+gt(floor((t-{start})/{step}),floor((prev_selected_t-{start})/{step})))"
    with tempfile.TemporaryDirectory() as temp:
        pattern = str(Path(temp) / "%09d.jpg")
        cmd = ff(
            media,
            *stream,
            "-v",
            "info",
            "-vf",
            f"settb=AVTB,select='{select}',scale={cw}:{ch},showinfo",
            "-fps_mode",
            "passthrough",
            "-q:v",
            "2",
            pattern,
            start=start,
            end=end,
        )
        log = subprocess.run(cmd, check=True, capture_output=True).stderr
        times = [
            int(t) / 1_000_000
            for t in re.findall(rb"Parsed_showinfo_[^\n]+?\bpts:\s*(-?\d+)", log)
        ]
        if shots is not None and (
            len(times) != len(shots)
            or not all(a <= t < b for a, t, b in zip(shots, times, [*shots[1:], end]))
        ):
            raise ValueError("No sample for one or more shots; expand the time range")
        if not times:
            raise ValueError("No frames in range")
        for offset in range(0, len(times), per):
            batch = times[offset : offset + per]
            height = pad + math.ceil(len(batch) / cols) * (ch + lab + pad)
            sheet = Image.new("RGB", (width, height), "#141414")
            draw = ImageDraw.Draw(sheet)
            for i, t in enumerate(batch):
                x = pad + i % cols * (cw + pad)
                y = pad + i // cols * (ch + lab + pad)
                with Image.open(pattern % (offset + i + 1)) as im:
                    sheet.paste(im, (x, y + lab))
                ms = round(t * 1000)
                draw.text(
                    (x + 2, y),
                    f"{ms // 60000}:{ms // 1000 % 60:02}.{ms % 1000:03}",
                    fill="white",
                    font=font,
                )
            file = f"sheets/{name}-{len(files) + 1:03}.jpg"
            sheet.save(root / file, quality=88)
            register(root, [file])
            files.append(file)
    result = {
        "files": files,
        "count": len(times),
        "times": times,
        "step": step,
        "cols": cols,
        "rows": rows,
        "cellw": cw,
        "cellh": ch,
        "width": width,
        "pad": pad,
        "lab": lab,
    }
    save(root / f"sheets/{name}.json", result)
    register(root, [f"sheets/{name}.json"])
    return result


def sample_times(shots, duration, max_tiles=96):
    """(shot, time) samples: one per shot, more for long shots, as vre 1.1.0 picks them.

    A shot gets one tile per interval of its length, at the middle of each
    part; the interval starts at max(5 s, duration / 64) and grows by half
    until the tiles fit. More shots than max_tiles still get one tile each.
    """
    interval = max(5.0, duration / 64.0)
    while True:
        out = []
        for s in shots:
            length = s["end_time"] - s["start_time"]
            n = max(1, math.ceil(length / interval))
            out += [
                (s["shot"], s["start_time"] + length * (k + 0.5) / n) for k in range(n)
            ]
        if len(out) <= max_tiles or interval > duration:
            if len(out) > max_tiles:
                out = [
                    (s["shot"], (s["start_time"] + s["end_time"]) / 2) for s in shots
                ]
            return out
        interval *= 1.5


def tile_box(aspect, box=320):
    w, h = map(int, aspect.split(":"))
    if w >= h:
        return box, max(2, round(box * h / w / 2) * 2)
    return max(2, round(box * w / h / 2) * 2), box


def shot_sheets(root, f, shots, frames, max_tiles=96):
    """Numbered shot sheets: 4 x 4 tiles of 320 px, each labelled '#shot m:ss.mmm'.

    frames are the decoded frame times (scores.json); each sample moves to the
    first frame at or after it inside its shot, so the label is the frame shown.
    """
    media = root / f["media"]
    by_shot = {s["shot"]: s for s in shots}
    samples = []
    for shot, t in sample_times(shots, f["duration"], max_tiles):
        s = by_shot[shot]
        i = bisect.bisect_left(frames, t - 1e-6)
        if i == len(frames) or frames[i] >= s["end_time"]:
            i = max(0, bisect.bisect_left(frames, s["start_time"] - 1e-6))
        samples.append((shot, frames[min(i, len(frames) - 1)]))
    cw, ch = tile_box(f["aspect"])
    quarter = 0.25 / (f["fps"] or 25)

    def grab(t):
        # Seeking a quarter frame early lands on the frame whose time is t,
        # even when its stored time rounds a microsecond below t.
        raw = run(
            ff(
                media,
                "-map",
                f"0:{f['video_index']}",
                "-frames:v",
                "1",
                "-vf",
                f"scale={cw}:{ch}",
                "-f",
                "image2pipe",
                "-vcodec",
                "png",
                "-",
                start=max(0, t - quarter),
            )
        )
        return raw or None

    with ThreadPoolExecutor(max_workers=4) as pool:
        raws = list(pool.map(grab, [t for _, t in samples]))

    pad, lab, cols, rows = 4, 22, 4, 4
    per = cols * rows
    width = cols * (cw + pad) + pad
    font = ImageFont.load_default(size=16)
    files, tiles = [], []
    for offset in range(0, len(samples), per):
        batch = samples[offset : offset + per]
        height = pad + math.ceil(len(batch) / cols) * (ch + lab + pad)
        sheet = Image.new("RGB", (width, height), "#141414")
        draw = ImageDraw.Draw(sheet)
        file = f"sheets/shots-{len(files) + 1:03}.jpg"
        for i, (shot, t) in enumerate(batch):
            x = pad + i % cols * (cw + pad)
            y = pad + i // cols * (ch + lab + pad)
            raw = raws[offset + i]
            if raw:
                with Image.open(io.BytesIO(raw)) as im:
                    sheet.paste(im.convert("RGB"), (x, y + lab))
            else:
                draw.rectangle(
                    (x, y + lab, x + cw - 1, y + lab + ch - 1), fill="#3c0000"
                )
                draw.text((x + 6, y + lab + 6), "no frame", fill="#ffb4b4", font=font)
            ms = round(t * 1000)
            draw.text(
                (x + 2, y + 2),
                f"#{shot}  {ms // 60000}:{ms // 1000 % 60:02}.{ms % 1000:03}",
                fill="#ffe678",
                font=font,
            )
            tiles.append(
                {
                    "sheet": file,
                    "tile": i + 1,
                    "row": i // cols + 1,
                    "col": i % cols + 1,
                    "shot": shot,
                    "time": t,
                }
            )
        sheet.save(root / file, quality=88)
        files.append(file)
    result = {
        "files": files,
        "count": len(samples),
        "shots": len(shots),
        "tiles": tiles,
        "cols": cols,
        "rows": rows,
        "cellw": cw,
        "cellh": ch,
        "width": width,
        "pad": pad,
        "lab": lab,
    }
    save(root / "sheets/shots.json", result)
    register(root, [*files, "sheets/shots.json"])
    return result


PAIR_ROWS = 6


def pair_sheets(a, fa, b, fb, pairs):
    """Sheets of frame pairs from two videos, written into b as compare-pairs-NNN.jpg.

    pairs are (seconds in a, seconds in b, name or None). Each row is a's frame
    beside b's, each fitted to 480 px and labelled with its side, the time asked
    for and the name; six rows a sheet.
    """
    box = 480
    sides = [(a / fa["media"], fa, "A"), (b / fb["media"], fb, "B")]
    sizes = [tile_box(f["aspect"], box) for _, f, _ in sides]

    def grab(job):
        (media, f, _), (cw, ch), t = job
        return run(
            ff(
                media,
                "-map",
                f"0:{f['video_index']}",
                "-frames:v",
                "1",
                "-vf",
                f"scale={cw}:{ch}",
                "-f",
                "image2pipe",
                "-vcodec",
                "png",
                "-",
                start=t,
            )
        )

    with ThreadPoolExecutor(max_workers=4) as pool:
        raws = list(
            pool.map(
                grab,
                [(sides[i], sizes[i], pair[i]) for pair in pairs for i in (0, 1)],
            )
        )
    pad, lab, per = 4, 22, PAIR_ROWS
    height = max(ch for _, ch in sizes)
    font = ImageFont.load_default(size=16)
    files = []
    for offset in range(0, len(pairs), per):
        batch = pairs[offset : offset + per]
        sheet = Image.new(
            "RGB",
            (2 * (box + pad) + pad, pad + len(batch) * (height + lab + pad)),
            "#141414",
        )
        draw = ImageDraw.Draw(sheet)
        for row, pair in enumerate(batch):
            y = pad + row * (height + lab + pad)
            for i in (0, 1):
                x = pad + i * (box + pad)
                raw = raws[2 * (offset + row) + i]
                if raw:
                    with Image.open(io.BytesIO(raw)) as im:
                        sheet.paste(im.convert("RGB"), (x, y + lab))
                else:
                    draw.text(
                        (x + 6, y + lab + 6), "no frame", fill="#ffb4b4", font=font
                    )
                ms = round(pair[i] * 1000)
                text = (
                    f"{sides[i][2]}  {ms // 60000}:{ms // 1000 % 60:02}.{ms % 1000:03}"
                )
                if pair[2]:
                    text += "  " + pair[2]
                    while draw.textlength(text, font=font) > box - 4:
                        text = text[:-2] + "…"
                draw.text((x + 2, y + 2), text, fill="#ffe678", font=font)
        files.append(f"compare-pairs-{len(files) + 1:03}.jpg")
        sheet.save(b / files[-1], quality=88)
    return files
