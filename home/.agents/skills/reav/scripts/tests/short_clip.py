# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Measure finishes on a clip a few frames long; it needs ffmpeg.

Someone measuring a sting, a logo or a single cut saw measure.py stop on a
numpy shape error and write no summary: every clip with under a second of
sound did. It must finish, and its readings must not call the clip's lit
picture black or its sound silent.

sting-3-frames.mp4 is 0:30.000 to 0:30.125 of reav's own launch film, three
frames of a lit card with the score under them, at 640 x 360 and 24 fps.
Sampling at 2 a second takes no frame from it, so the picture reads its first
frame. Its sound is shorter than one 400 ms ebur128 block, so integrated
loudness is not measured; the -70 LUFS ebur128 prints then is its floor, not
a level. sting-12-frames.mp4 is 0:30.000 to 0:30.500 of the same film; one
whole block, so its loudness is read and sits above that floor.
"""

import json
import os
import subprocess
import tempfile
from pathlib import Path

here = Path(__file__).resolve()
scripts = here.parents[1]


def call(script, *args):
    # Running the scripts must leave no cache folder in the skill.
    raw = subprocess.check_output(
        ["uv", "run", "-q", scripts / (script + ".py"), *args],
        env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"},
    )
    return json.loads(raw)


with tempfile.TemporaryDirectory() as temp:
    folders = {}
    for name in ("sting-3-frames", "sting-12-frames"):
        root = folders[name] = Path(temp) / name
        call("fetch", root, "--", here.with_name(name + ".mp4"))
        result = call("measure", root)
        assert result["shots"] == 1, (name, result)
        assert (root / "summary.md").exists(), name

    short = folders["sting-3-frames"]
    picture = json.loads((short / "measures/finish.json").read_text())["picture"]
    assert picture["frames"] == 1 and picture["shaded_share"], picture
    lufs = json.loads((short / "measures/audio.json").read_text())["lufs"]
    assert lufs is None, lufs
    summary = (short / "summary.md").read_text()
    assert "Integrated loudness not measured" in summary, summary

    audio = folders["sting-12-frames"] / "measures/audio.json"
    lufs = json.loads(audio.read_text())["lufs"]
    assert lufs is not None and lufs > -70, lufs
print("Short clip passed:", len(folders), "clips")
