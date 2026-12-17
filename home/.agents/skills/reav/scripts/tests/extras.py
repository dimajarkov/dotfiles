# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Local perception contract: opt in before downloads, then reuse timed evidence.

Use the two CC excerpts described in references/perception.md. The acceptance
examples check observed title, dialogue, shot and edit details, not model scores.
"""

import argparse
import json
import subprocess
import tempfile
from pathlib import Path

scripts = Path(__file__).resolve().parents[1]


def call(script, root, *args, reject=None, claim=None):
    proc = subprocess.run(
        ["uv", "run", scripts / (script + ".py"), root, *args],
        input=json.dumps(claim).encode() if claim else None,
        capture_output=True,
        check=False,
    )
    assert len(proc.stdout) <= 32768
    if reject:
        assert proc.returncode and reject in proc.stderr, proc
        return
    assert not proc.returncode, proc.stderr
    return json.loads(proc.stdout)


def check(root, source, views):
    call("fetch", root, source)
    call("measure", root)
    for view in views:
        if view != "motion":
            call("extra", root, view, reject=b"Ask before downloading")
        result = call("extra", root, view, "--allow-download")
        assert not result["cached"]
        assert call("extra", root, view) == {**result, "cached": True}
    call("clean", root, "--confirm")
    call("clean", root, "--folder-preview")


def rows(root, view, start, end):
    return call("query", root, view, str(start), str(end))["data"]["rows"]


p = argparse.ArgumentParser(allow_abbrev=False)
p.add_argument("coffee_title", type=Path)
p.add_argument("sintel_dialogue", type=Path)
p.add_argument("--allow-download", action="store_true", required=True)
args = p.parse_args()
with tempfile.TemporaryDirectory() as temp:
    title, dialogue = Path(temp) / "title", Path(temp) / "dialogue"
    check(title, args.coffee_title, ["ocr"])
    credit = next(
        r for r in rows(title, "ocr", 1, 1.1) if r["text"] == "Blender Animation Studio"
    )
    x, y, w, h = credit["box"]
    assert x < 640 < x + w and y < 255 < y + h
    assert int(credit["ink"][1:3], 16) < int(credit["surround"][1:3], 16)
    # TransNetV2 first: its cuts join the shot list that motion reads.
    check(dialogue, args.sintel_dialogue, ["transnet", "speech", "motion"])
    words = rows(dialogue, "speech", 19, 20.3)
    assert any(
        r["text"].lower() == "thank" and 19 <= r["start"] < r["end"] <= 20.3
        for r in words
    )
    moves = rows(dialogue, "motion", 0, 40)
    shots = call("query", dialogue, "shots", "0", "40")["data"]["shots"]
    assert [(r["start"], r["end"], r["kind"]) for r in moves] == [
        (s["start_time"], s["end_time"], "inferred") for s in shots
    ]
    assert rows(dialogue, "motion", 29, 31)[0]["motion"] == "static"
    cuts = rows(dialogue, "transnet", 0, 40)
    assert any(r["status"] == "both" and abs(r["reav"] * 24 - 674) <= 2 for r in cuts)
    # Both visually checked edits are in the joined shot list, each naming its detector.
    for frame in (292, 674):
        assert any(
            abs(s["start_time"] * 24 - frame) <= 2 and "TransNetV2" in s["detector"]
            for s in shots
        ), shots
    claim = {
        "id": "C1",
        "kind": "measured",
        "confidence": "low",
        "title": "Still framing",
        "why": "Hold attention on the reflection",
        "evidence": "Little global motion across the bowl shot",
        "lens": "camera",
        "spans": [[29, 31]],
        "frames": [],
        "paths": ["measures/motion.json"],
    }
    call("claims", dialogue, "add", claim=claim, reject=b"inferred")
    call("claims", dialogue, "add", claim={**claim, "kind": "inferred"})
    print(
        "Local perception passed:", len(cuts), "cut rows,", len(moves), "inferred shots"
    )
