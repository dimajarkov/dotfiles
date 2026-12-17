# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2", "pillow>=10.1"]
# ///
import math

from core import (
    brief,
    current,
    emit,
    load,
    main,
    open_folder,
    parser,
    save_measure,
)
from finish import finish
from pictures import extract
from sound import audio
from summary import pack, speech_files, write_summary
from transcript import transcript
from visual import colours, scenes


def measure():
    root = parser().parse_args().folder
    m = open_folder(root)
    f = m["facts"]
    out = root / "measures"
    if "sheets" not in m:
        edits = scenes(out, f)
        save_measure(out / "edits.json", edits)
        visual = colours(out, f)
        sound = audio(
            root / f["media"],
            f,
            [r["time"] for r in edits["boundaries"] if r["kind"] == "cut"],
        )
        save_measure(out / "audio.json", sound)
        finish(out, f)
        speech_files(
            root,
            f,
            transcript(root, f, load(out / "captions.json")),
            load(out / "shots.json"),
        )
        m["barcode"] = "measures/barcode.png"
        m["sheets"] = extract(
            root,
            f,
            0,
            f["duration"],
            max(1, math.ceil(f["duration"] / 600)),
            overview=True,
        )
        pack(root, m)
    else:
        current(root)
        edits, visual, sound = [
            load(out / (key + ".json")) for key in ("edits", "visual", "audio")
        ]
        late = not (out / "finish.json").exists() and (root / f["media"]).exists()
        if late:
            # Measured before finish existed: add it while the media is still here.
            finish(out, f)
        if "shot_sheets" not in m:
            # Measured before shot sheets existed: add them, speech and the summary.
            pack(root, m)
        elif late:
            write_summary(root, m)
    tr = load(out / "transcript.json")
    emit(
        {
            "summary": "summary.md",
            "facts": brief(f),
            "frames": edits["frames"],
            "shots": len(edits["boundaries"]) + 1,
            "boundaries": edits["kinds"],
            "detectors": edits["detectors"],
            "passes": {p: v["limits"] for p, v in edits["passes"].items()},
            "long_shots": edits["long_shots"][:10],
            "long_count": len(edits["long_shots"]),
            "palette_changes": len(visual["palette_boundaries"]),
            "repeats": [
                {**r, "stretches": r["stretches"][:5]} for r in visual["repeats"]
            ],
            "audio": {k: v for k, v in sound.items() if not isinstance(v, list)},
            "captions": len(load(out / "captions.json")),
            "speech": {
                "method": tr["method"],
                "words": len(tr["words"]),
                "tried": tr["tried"],
            },
            "shot_sheets": m["shot_sheets"]["files"],
            "overview": m["sheets"]["files"],
            "barcode": m["barcode"],
            "samples": m["sheets"]["count"],
            "step": m["sheets"]["step"],
            "limits": "Read summary.md first, then the shot sheets in order; the overview is for long takes and motion. First 10 long shots and 5 stretches per lag; see measures/ for all. Boundaries, tempo and speech are estimates with their limits in summary.md; check them in strips.",
        }
    )


main(measure)
