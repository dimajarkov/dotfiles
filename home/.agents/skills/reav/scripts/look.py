# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2", "pillow>=10.1"]
# ///
import math

from core import current, emit, interval, load, main, open_folder, parser
from pictures import extract
from window import LONGEST, window


def look():
    p = parser()
    p.add_argument("mode", choices=["frame", "strip", "sheet", "shots", "window"])
    p.add_argument("start", type=float)
    p.add_argument("end", type=float, nargs="?")
    p.add_argument("--step", type=float, default=0.25)
    p.add_argument("--crop", nargs=4, type=int)
    a = p.parse_args()
    f = open_folder(a.folder)["facts"]
    d = f["duration"]
    frame = a.mode == "frame"
    if frame != (a.end is None) or (a.crop and not frame):
        p.error("Supply end for sheet, shots, strip or window only; crop for frame only")
    # An end past the last frame means "to the end"; the reply names the range used.
    end = d if frame else min(a.end, d)
    interval(a.start, end, d)
    if not 0 < a.step < math.inf:
        p.error("Expected a positive step")
    if a.mode == "strip" and end - a.start > 30:
        p.error("Split strips into ranges of at most 30 seconds")
    if a.mode == "window":
        if end - a.start > LONGEST + 1e-9:
            p.error(f"Keep a window to at most {LONGEST:g} seconds; use strip for longer")
        current(a.folder)
        emit(window(a.folder, f, a.start, end))
        return
    if a.mode == "sheet" and (end - a.start) / a.step > 2400:
        p.error("Split sheets into ranges of at most 2400 samples")
    shots = rows = None
    if a.mode == "shots":
        rows = [
            s
            for s in load(a.folder / "measures/shots.json")
            if s["end_time"] > a.start and s["start_time"] < end
        ]
        shots = [max(a.start, s["start_time"]) for s in rows]
        if len(shots) > 240:
            p.error("Split shot sheets into ranges of at most 240 shots")
    r = extract(
        a.folder,
        f,
        a.start,
        end,
        a.step if a.mode == "sheet" else None,
        frame,
        a.crop,
        shots=shots,
    )
    r.pop("times", None)
    if rows:
        # Tiles follow this order, one per shot.
        r["shots"] = [
            [s.get("shot"), s["start_time"], s.get("transition_in")] for s in rows
        ]
    emit(r)


main(look)
