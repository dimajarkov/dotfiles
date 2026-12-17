# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Run with a local copy of Blender Studio's Coffee Run (2020, CC BY 4.0).

The film is one seamless loop: few hard cuts, joined by wipes and blends. The
shot list must hold the scene transitions the frame-based passes find, and the
repeat, tempo and colour checks must hold as before.
"""

import json
import subprocess
import sys
import tempfile
from pathlib import Path

scripts = Path(__file__).resolve().parents[1]


def call(script, root, *args):
    raw = subprocess.check_output(
        ["uv", "run", scripts / (script + ".py"), root, *args]
    )
    assert len(raw) <= 32768
    return json.loads(raw)


with tempfile.TemporaryDirectory() as temp:
    root = Path(temp) / "film"
    call("fetch", root, sys.argv[1])
    result = call("measure", root)
    shots = call("query", root, "shots", "0", "184")["data"]["shots"]
    # The same roof sweeps in across the frame once per loop (checked by eye).
    for t in (7.7, 57.9, 108.1):
        assert any(
            abs(s["start_time"] - t) <= 0.1 and s["transition_in"] != "cut"
            for s in shots
        ), (t, shots)
    assert not result["long_shots"], result["long_shots"]
    assert abs(result["repeats"][0]["lag"] - 50) <= 1
    # The reference measurement (22050 Hz, 512-sample hops) rounds to 18
    # hops per beat, i.e. 143.55 BPM.
    tempo = result["audio"]["tempo"]
    assert round(60 * 22050 / (512 * tempo)) == 18, tempo
    grid = call("query", root, "audio", "10", "20")["data"]["beats"]
    assert abs(tempo - 480 / (grid[8] - grid[0])) < 0.02, tempo
    assert 0 < result["audio"]["cut_alignment"]["chance"] < 1
    body = call("query", root, "colour", "7", "154")["data"]["changes"]
    # Three runs of ten changes each, allowing for compression at the threshold.
    assert 28 <= len(body) <= 32, len(body)
    assert call("look", root, "strip", "55.5", "57")["count"] == 36
    print(
        "Coffee Run passed:",
        result["audio"]["tempo"],
        "BPM,",
        len(body),
        "body changes",
    )
