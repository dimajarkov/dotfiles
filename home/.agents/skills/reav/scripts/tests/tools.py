# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""tools.py reports what a computer has for making a video, and never a key's value.

A recipe's toolbox starts from this report, so a program it misses or invents
sends the agent down the wrong route, and a key value in its output would land
in the agent's transcript. Stand-in programs on a scratch PATH play the real
ones; nothing here needs Blender, a model or the network.
"""

import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

script = Path(__file__).resolve().parents[1] / "tools.py"
SECRET = "sk-test-0123456789abcdef"


def stand_in(folder, name, line):
    path = folder / name
    path.write_text(f"#!/bin/sh\necho '{line}'\n")
    path.chmod(0o755)
    return path


def report(path, **env):
    return report_in(path, path, **env)


def report_in(path, folder, **env):
    result = subprocess.run(
        [sys.executable, script, "--folder", folder],
        env={"PATH": str(path), "HOME": os.environ.get("HOME", "/"), **env},
        capture_output=True,
        text=True,
        check=True,
    )
    assert SECRET not in result.stdout + result.stderr
    return json.loads(result.stdout)


with tempfile.TemporaryDirectory() as temp:
    bin_ = Path(temp) / "bin"
    bin_.mkdir()
    stand_in(bin_, "ffmpeg", "ffmpeg version 7.1 stand-in")
    stand_in(bin_, "say", "")
    stand_in(bin_, "ollama", "")

    got = report(bin_, OPENAI_API_KEY=SECRET, ACME_VIDEO_API_KEY=SECRET)
    assert got["programs"]["ffmpeg"] == {
        "path": str(bin_ / "ffmpeg"),
        "version": "ffmpeg version 7.1 stand-in",
    }, got["programs"]["ffmpeg"]
    assert got["programs"]["ffprobe"] is None and got["programs"]["sox"] is None
    assert got["roles"]["voice"] == ["say"] and got["roles"]["music"] == ["ffmpeg"]
    assert got["roles"]["edit"] == ["ffmpeg"] and got["runners"] == ["ollama"]
    assert got["keys"]["OPENAI_API_KEY"] is True
    assert got["keys"]["GEMINI_API_KEY"] is False
    assert got["other_keys"] == ["ACME_VIDEO_API_KEY"]
    assert got["disk_free_gb"] >= 0
    # Found on a Mac in the making trial: a plain ffmpeg build has no drawtext,
    # so it cannot set type and the type role must not name it.
    assert got["roles"]["type"] == [] and got["ffmpeg_filters"] == {"drawtext": False}

    # From the ask to stop a plan falling back to flat drawings unremarked: with
    # no Blender, the report says what Blender would add and what adding it
    # takes, and a system voice carries its licence caution.
    added = {row["program"]: row for row in got["add"]}
    assert added["blender"]["roles"] == ["scene", "motion"], got["add"]
    assert "REAV_BLENDER" in added["blender"]["takes"], added["blender"]
    assert added["piper"]["roles"] == ["voice"], got["add"]
    assert [row["program"] for row in got["cautions"]] == ["say"], got["cautions"]
    assert "licen" in got["cautions"][0]["caution"], got["cautions"]

    with_type = Path(temp) / "bin-type"
    with_type.mkdir()
    stand_in(with_type, "ffmpeg", " T.C drawtext          V->V       Draw text on top of video frames using libfreetype library.")
    got = report(with_type)
    assert got["roles"]["type"] == ["ffmpeg"] and got["ffmpeg_filters"] == {"drawtext": True}

    # The working folder is often made after this report; its disk is still read.
    assert report_in(bin_, Path(temp) / "not-made-yet" / "W")["disk_free_gb"] >= 0

    # Blender kept outside PATH, such as unpacked into a scratch folder, is found
    # through REAV_BLENDER and fills both 3D roles.
    apart = Path(temp) / "blender-4"
    apart.mkdir()
    blender = stand_in(apart, "blender", "Blender 4.2.0 stand-in")
    got = report(bin_, REAV_BLENDER=str(blender), OPENAI_API_KEY="")
    assert got["programs"]["blender"] == {
        "path": str(blender),
        "version": "Blender 4.2.0 stand-in",
    }, got["programs"]["blender"]
    assert got["roles"]["scene"] == ["blender"] and "blender" in got["roles"]["motion"]
    assert [row["program"] for row in got["add"]] == ["piper"], got["add"]
    assert got["keys"]["OPENAI_API_KEY"] is False

print("tools report passed")
