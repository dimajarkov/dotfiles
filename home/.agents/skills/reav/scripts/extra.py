# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2", "pillow>=10.1"]
# ///
"""Keep consent ahead of dependency resolution: some wheels include weights."""

import json
import os
import subprocess
from pathlib import Path

from core import current, emit, load, main, open_folder, parser, save_measure
from cuts import join, write
from sound import cut_alignment
from summary import pack

PACKAGES = {
    "speech": "faster-whisper==1.2.1",
    "ocr": "rapidocr-onnxruntime==1.4.4",
    "motion": "opencv-python-headless>=4.9,<5",
    "transnet": "transnetv2-pytorch==1.0.5",
}


def extra():
    p = parser()
    p.add_argument("view", choices=PACKAGES)
    p.add_argument("--allow-download", action="store_true")
    a = p.parse_args()
    root, view = a.folder.absolute(), a.view
    facts = open_folder(a.folder)["facts"]
    out = root / "measures"
    path = out / (view + ".json")
    if view in ("motion", "transnet"):
        current(root)
    cached = path.exists()
    if cached and view == "motion":
        # Motion is per shot; a later TransNetV2 join changes the shots.
        cached = load(path).get("detectors") == load(out / "edits.json")["detectors"]
    if cached:
        result = load(path)
    else:
        if view == "speech":
            if load(out / "captions.json"):
                return emit(
                    {"skipped": "Use the captions view; platform captions exist."}
                )
            if not facts["audio"]:
                return emit({"skipped": "No audio stream."})
        elif not (out / "edits.json").exists():
            p.error("Run measure.py first.")
        if not (root / facts["media"]).is_file():
            p.error("The managed media is missing.")
        if view != "motion" and not a.allow_download:
            p.error(
                f"Ask before downloading the {view} model and dependencies. Only after consent, add --allow-download."
            )
        cmd = [
            "uv",
            "run",
            "--quiet",
            "--no-project",
            "--python",
            "3.12",
            "--with",
            PACKAGES[view],
            "python",
            str(Path(__file__).absolute().with_name("perception.py")),
            str(root),
            view,
            "--approved",
        ]
        proc = subprocess.run(
            cmd,
            capture_output=True,
            check=False,
            env={
                **os.environ,
                "HF_HUB_DISABLE_IMPLICIT_TOKEN": "1",
                "HF_HUB_DISABLE_TELEMETRY": "1",
            },
        )
        if proc.returncode:
            raise ValueError(
                f"{view} failed; check package/model availability, memory and media."
            )
        result = json.loads(proc.stdout)
        save_measure(path, result)
    joined = view == "transnet" and merge(
        out, facts, [r["transnet"] for r in result["rows"] if "transnet" in r]
    )
    if joined:
        # The shot sheets and summary.md follow the joined shot list.
        pack(root, load(root / "manifest.json"))
    emit(
        {
            **{k: v for k, v in result.items() if k != "rows"},
            "count": len(result["rows"]),
            **({"shots": len(load(out / "shots.json"))} if view == "transnet" else {}),
            "cached": cached,
            "path": f"measures/{path.name}",
            "first": result["rows"][:3],
        }
    )


def merge(out, facts, cuts):
    """Join TransNetV2 cuts into the shot list and the measures that read it."""
    edits = load(out / "edits.json")
    if "TransNetV2" in edits["detectors"]:
        return False
    scores = load(out / "scores.json")
    rows = join(
        edits["boundaries"],
        cuts,
        [t for t, _ in scores],
        facts["fps"],
        facts["duration"],
    )
    joined = write(out, facts, scores, rows, ["reav", "TransNetV2"])
    sound = load(out / "audio.json")
    if sound.get("cut_alignment"):
        sound["cut_alignment"] = cut_alignment(
            sound["beats"],
            [r["time"] for r in joined["boundaries"] if r["kind"] == "cut"],
            facts["duration"],
        )
    if sound.get("onset_alignment"):
        sound["onset_alignment"] = cut_alignment(
            sound["onsets"],
            [r["time"] for r in joined["boundaries"] if r["kind"] == "cut"],
            facts["duration"],
            0.0625,
        )
    save_measure(out / "audio.json", sound)
    save_measure(out / "edits.json", joined)
    return True


main(extra)
