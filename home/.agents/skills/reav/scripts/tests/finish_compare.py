# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Compare end to end on two measured films, with their finish.

A film can pass every timing check and still fall far short of its
reference; reav measures finish so it can name that gap (references/finish.md).

Run with two evidence folders reav measured, media still inside: first the
177 s reference, then the 40 s film made from its recipe (the pair whose
readings finish-readings.json keeps). Neither film is in the repository. Both
folders are copied and only the copies are written to. The reference's folder
must hold no recipe.json, so the pairs go by position.

Measuring each copy again adds finish to a folder measured before finish
existed. Compare must then write, into the made film's folder, a Finish table
of eight rows with both films' readings (shaded share 0.336 against 0.093,
still share 0.247 against 0.675, 27 bands against 12, side -8.6 dB against
-22.5 dB), the five gaps in order, and 12 pairs at 6 a sheet: 2 sheets, each
registered so the folder can still be removed.
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

scripts = Path(__file__).resolve().parents[1]
# measure, A's reading, B's reading, how far a build of ffmpeg may move either
READINGS = [
    ("shaded share of the frame", 0.336, 0.093, 0.02),
    ("still share of seconds", 0.247, 0.675, 0.02),
    ("sound bands in use, of 30", 27, 12, 1),
    ("side against mid dB", -8.6, -22.5, 0.5),
]
GAPS = [
    "B's pictures are flatter",
    "B holds still more",
    "B's sound uses less of the spectrum",
    "B is nearer mono",
    "A has a voice",
]


def call(script, *args):
    raw = subprocess.check_output(
        ["uv", "run", scripts / (script + ".py"), *args],
        env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"},
    )
    assert len(raw) <= 32768
    return json.loads(raw)


with tempfile.TemporaryDirectory() as temp:
    a, b = Path(temp) / "reference", Path(temp) / "made"
    shutil.copytree(sys.argv[1], a)
    shutil.copytree(sys.argv[2], b)
    assert not (a / "recipe.json").exists(), "expected a reference without a recipe"
    for root in (a, b):
        call("measure", root)
        text = (root / "summary.md").read_text()
        assert "## Finish (measured)" in text and "Not measured" not in text, root
    result = call("compare", a, b)

    page = (b / "compare.md").read_text()
    section = page[page.index("## Finish") : page.index("## Pairs")]
    table = {}
    for line in section.splitlines():
        cells = [c.strip() for c in line.strip("|").split("|")]
        if line.startswith("|") and cells[0] not in ("measure", "---"):
            table[cells[0]] = (float(cells[1]), float(cells[2]))
    assert len(table) == 8 and len(result["finish"]) == 8, table
    for measure, want_a, want_b, tolerance in READINGS:
        got_a, got_b = table[measure]
        assert abs(got_a - want_a) <= tolerance, (measure, got_a)
        assert abs(got_b - want_b) <= tolerance, (measure, got_b)
    named = [line[2:] for line in section.splitlines() if line.startswith("- ")]
    assert named == result["gaps"] and len(named) == len(GAPS), named
    assert all(line.startswith(lead) for line, lead in zip(named, GAPS)), named

    sheets = ["compare-pairs-001.jpg", "compare-pairs-002.jpg"]
    assert result["pairs"] == sheets, result["pairs"]
    for name in sheets:
        # Every JPEG starts with these two bytes.
        assert (b / name).read_bytes()[:2] == b"\xff\xd8", name
        assert f"`{name}`" in page, name
    # Folder removal refuses a folder holding a file reav did not register.
    assert call("clean", b, "--folder-preview")["files"]
print("Finish compare passed:", len(named), "gaps,", len(sheets), "pair sheets")
