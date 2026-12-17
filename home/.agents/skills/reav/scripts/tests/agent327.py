# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Cut-driven regression: Blender Studio's Agent 327: Operation Barbershop.

Pass the link in agent-327-cuts.json or an authorized local copy. The shot
list must hold the cuts the film has: at least 60 of the 71 TransNetV2 cuts in
agent-327-cuts.json within two frames, with at most 9 other boundaries. A
boundary at a time checked by eye as a real cut is not an extra. The cuts the
scored-jump pass alone recovers, the motion-blur cut at 104.708 s among them,
must be found.

With --allow-download (after consent for the TransNetV2 package and weights),
also run that check and its join: every reference cut then sits in shots.json,
fades, dissolves and wipes stay, each boundary names its detector, and the cuts
on the beat and motion per shot follow the joined list.

The window look, asked for as the drill-down a reading ends on, must show
every frame of a short window at the native rate and tell a cut from motion:
in the second holding the three eye-checked cuts at 3:18.5 to 3:19.3, which
the shot list may miss, those cuts are the window's three largest frame
changes, and the window's beats and boundaries are the measured ones.

The measure step also hands over the shot pack: shot sheets with a tile for
every shot in shots.json, a summary.md whose shot count is the length of
shots.json, and speech taken without asking. Agent 327's automatic captions
have no punctuation, so the wording comes from the uploader's captions.
"""

import argparse
import json
import subprocess
import tempfile
from pathlib import Path

scripts = Path(__file__).resolve().parents[1]
fixture = json.loads(Path(__file__).with_name("agent-327-cuts.json").read_text())
reference = fixture["reference"]["cuts"]
frame = 1 / fixture["fps"]
real = [
    float(t) for t, note in fixture["checked_by_eye"].items() if note.startswith("cut")
]


def call(script, root, *args):
    raw = subprocess.check_output(
        ["uv", "run", scripts / (script + ".py"), root, *args]
    )
    assert len(raw) <= 32768
    return json.loads(raw)


def pair(times):
    """One-to-one matches within two frames, nearest first."""
    used, missed = set(), []
    for t in reference:
        near = [
            (abs(t - x), i)
            for i, x in enumerate(times)
            if i not in used and abs(t - x) <= 2 * frame + 1e-6
        ]
        if near:
            used.add(min(near)[1])
        else:
            missed.append(t)
    extra = [x for i, x in enumerate(times) if i not in used]
    return missed, extra


def shot_pack(root, result):
    """The sheets and summary describe the shot list as it stands."""
    shots = json.loads((root / "measures/shots.json").read_text())
    summary = (root / "summary.md").read_text()
    assert f"\n- {len(shots)} shots: average " in summary, summary[:600]
    sheets = json.loads((root / "sheets/shots.json").read_text())
    tiles = sheets["tiles"]
    assert result.get("shot_sheets", sheets["files"]) == sheets["files"]
    assert len(sheets["files"]) == -(-len(tiles) // 16) and sheets["cellw"] == 320
    assert sorted({t["shot"] for t in tiles}) == [s["shot"] for s in shots]
    for t in tiles:
        s = shots[t["shot"] - 1]
        assert s["start_time"] <= t["time"] < s["end_time"], (t, s)
    return len(shots)


def window_look(root):
    eye = sorted(t for t in real if 198 < t < 200)
    start, end = 198.4, 199.4
    out = call("look", root, "window", str(start), str(end))
    w = json.loads((root / out["window"]).read_text())
    frames = w["frames"]
    assert [x["frame"] for x in frames] == list(range(4762, 4786)), frames
    assert all((root / s["file"]).is_file() for s in w["sheets"])
    top = sorted(frames[1:], key=lambda x: -x["diff_prev"])[:3]
    found = sorted(x["t"] for x in top)
    assert len(eye) == 3 and all(abs(a - b) <= frame / 2 for a, b in zip(found, eye)), (
        top,
        eye,
    )
    audio = json.loads((root / "measures/audio.json").read_text())
    assert w["beats"] == [t for t in audio["beats"] if start <= t < end]
    shots = json.loads((root / "measures/shots.json").read_text())
    assert w["cuts"] == [
        s["start_time"]
        for s in shots
        if s["transition_in"] == "cut" and start <= s["start_time"] < end
    ]
    refused = subprocess.run(
        ["uv", "run", scripts / "look.py", root, "window", "10", "13.5"],
        capture_output=True,
    )
    assert refused.returncode != 0 and not (root / "sheets/10.0-13.5-window.json").exists()


def boundaries(root):
    shots = call("query", root, "shots", "0", str(fixture["duration_s"]))["data"][
        "shots"
    ]
    return shots[1:]


p = argparse.ArgumentParser(allow_abbrev=False)
p.add_argument("source")
p.add_argument("--allow-download", action="store_true")
args = p.parse_args()
with tempfile.TemporaryDirectory() as temp:
    root = Path(temp) / "film"
    call("fetch", root, args.source)
    result = call("measure", root)
    shots = boundaries(root)
    missed, extra = pair([s["start_time"] for s in shots])
    extra = [t for t in extra if not any(abs(t - x) <= 2 * frame for x in real)]
    print(
        "reav:",
        len(reference) - len(missed),
        "of",
        len(reference),
        "found;",
        len(extra),
        "extra",
    )
    print("missed:", missed)
    print(
        "extra:",
        [(s["start_time"], s["pass"]) for s in shots if s["start_time"] in extra],
    )
    assert len(reference) - len(missed) >= 60, missed
    assert len(extra) <= 9, extra
    assert not result["long_shots"], result["long_shots"]
    lost = [
        t
        for t in fixture["scored_jump_cuts"]["times"]
        if not any(abs(t - s["start_time"]) <= 2 * frame + 1e-6 for s in shots)
    ]
    assert not lost, lost
    # Every boundary names its pass, and that pass's limits come with the result.
    assert all(s["pass"] in result["passes"] and s["detector"] == "reav" for s in shots)
    shot_pack(root, result)
    window_look(root)
    tr = json.loads((root / "measures/transcript.json").read_text())
    assert tr["method"] == "captions" and tr["wording_kind"] == "uploader", tr
    assert tr["words"] and (root / "measures/sentences.json").is_file()
    # Field-test agents asked for sentences with no range and for an end past
    # the last frame; both mean the whole video.
    whole = call("query", root, "sentences")
    past = call("query", root, "sentences", "0", str(fixture["duration_s"] + 60))
    assert whole["range"][0] == 0 and whole["range"][1] < fixture["duration_s"] + 1, whole["range"]
    assert past["range"] == whole["range"] and past["data"] == whole["data"]
    assert len(whole["data"]) == len(json.loads((root / "measures/sentences.json").read_text()))
    alignment = result["audio"]["cut_alignment"]
    assert alignment["total"] == sum(
        s["transition_in"] == "cut" for s in shots
    ), alignment
    if args.allow_download:
        call("extra", root, "motion")
        joined = call("extra", root, "transnet", "--allow-download")
        after = boundaries(root)
        assert joined["shots"] == len(after) + 1
        assert shot_pack(root, {}) == len(after) + 1
        missed, _ = pair([s["start_time"] for s in after])
        assert not missed, missed
        soft = [s for s in shots if s["transition_in"] != "cut"]
        assert soft and all(
            any(s["start_time"] == x["start_time"] for x in after) for s in soft
        )
        assert {s["detector"] for s in after} == {
            "reav",
            "TransNetV2",
            "reav + TransNetV2",
        }
        audio = call("query", root, "audio", "0", "1")["data"]["whole_video"]
        assert audio["cut_alignment"]["total"] == sum(
            s["transition_in"] == "cut" for s in after
        )
        motion = call("query", root, "motion", "0", str(fixture["duration_s"]))["data"]
        assert "stale" in motion
        call("extra", root, "motion")
        motion = call("query", root, "motion", "0", str(fixture["duration_s"]))["data"]
        assert "stale" not in motion and len(motion["rows"]) == len(after) + 1
        print(
            "joined:", len(after) + 1, "shots;", alignment, "->", audio["cut_alignment"]
        )
    print("Agent 327 passed")
