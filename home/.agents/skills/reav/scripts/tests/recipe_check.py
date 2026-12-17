# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""The recipe check end to end on Agent 327: Operation Barbershop.

Pass the link in agent-327-cuts.json or an authorized local copy. The recipe in
agent-327-recipe.json is the 65-shot plan a blind trial of the runbook wrote
after this film. Its animatic, measured with reav's own fetch and measure, must
pass every declared claim; the same recipe with one cut moved by half a second
must fail the cut-time claim and only that one. Its first cut sits exactly on
the 10 s hook window's edge, and its black shot must render black. The studio
and teardown.md show both results, and compare sets the reference beside the
animatic.

The recipe's choice rules name the plan's own beats, so the 225 s plan can
carry choices measured on the 231.5 s film: each rule passes on the film
first, then on the animatic, and a look rule stays to look at. The same plan
with one cut added inside its long take, rendered and measured, fails the
hold rule and nothing else. A rule the film itself fails stops the check as an
error in the recipe, and so does a rule tied to no carry row. The studio and
teardown.md show each carry row's result on the film, the animatic and the
made video, with the animatic measured again as a stand-in for a made video.

field-test-recipe.json carries what made 6 of 12 animatics in the field test
fail without a fault in the plan: a title card popping on and off a long flat
take, which read as two cuts, and a shot left to the palette right after a mid
grey, which the old palette filled with a purple of the same brightness so the
detector saw no cut. A card that runs from a cut into a flat grey shot must
not move that cut either. Its animatic must pass every declared claim, and
its choice rules must not count a card's edges as shot changes. Two own
colours too close in brightness to show a cut are refused before rendering, and
so is a card set just inside a flat shot, as a round-two explainer plan had it:
the short flat stretch it leaves reads as a fade and moves the cut.
"""

import json
import subprocess
import sys
import tempfile
from pathlib import Path

here = Path(__file__).resolve()
scripts = here.parents[1]
recipe = json.loads(here.with_name("agent-327-recipe.json").read_text())


def call(script, *args, ok=True):
    result = subprocess.run(
        ["uv", "run", scripts / (script + ".py"), *map(str, args)],
        capture_output=True,
        text=True,
        check=False,
    )
    assert (result.returncode == 0) == ok, (script, result.returncode, result.stderr)
    assert len(result.stdout.encode()) <= 32768
    return json.loads(result.stdout)


def measured(root, source):
    call("fetch", root, "--", source)
    return call("measure", root)


with tempfile.TemporaryDirectory() as temp:
    temp = Path(temp)
    ref, anim = temp / "film", temp / "animatic"
    measured(ref, sys.argv[1])
    (ref / "recipe.json").write_text(json.dumps(recipe))
    made = call("animatic", ref / "recipe.json", temp / "out/animatic.mp4")
    assert made["shots"] == 65 and Path(made["edl"]).is_file()
    edl = Path(made["edl"]).read_text().splitlines()
    assert len(edl) == 66 and edl[2].startswith("2,") and edl[2].endswith(",240")
    measured(anim, made["animatic"])

    passed = call("verify", ref, anim)
    claims = {c["claim"]: c["pass"] for c in passed["claims"]}
    assert passed["pass"] and all(claims.values()), passed
    assert set(claims) == {
        "cut times within 2 frames",
        "shot count",
        "average shot length within 10%",
        "cuts in the first 10 s",
        "integrated loudness within 1 LU",
        "duration within 2 frames and 0.05 s",
    }, claims
    assert "only these declared rules and claims" in passed["scope"]
    rules = [(x["choice"], x["kind"]) for x in recipe["rules"]]
    for key in ["reference", "choices"]:
        rows = passed[key]
        assert [(x["choice"], x["kind"]) for x in rows] == rules, rows
        assert all(
            x["pass"] is (None if x["kind"] == "look" else True) for x in rows
        ), rows
    hold = passed["choices"][0]
    assert (
        hold["detail"] == "0 changes strictly inside B. One take, wanted at most 0"
    ), hold
    assert passed["reference"][3]["detail"].startswith(
        "49.9 changes a minute in D. Speeding cross-cut against 25.2"
    ), passed["reference"][3]

    shots = recipe["shots"]
    i = next(k for k, s in enumerate(shots) if s["label"].startswith("D5 "))
    moved = dict(recipe, shots=[dict(s) for s in shots])
    moved["shots"][i]["start"] += 0.5
    (temp / "moved.json").write_text(json.dumps(moved))
    failed = call("verify", ref, anim, "--recipe", temp / "moved.json", ok=False)
    assert not failed["pass"]
    assert [c["claim"] for c in failed["claims"] if not c["pass"]] == [
        "cut times within 2 frames"
    ], failed
    assert "missed 1:52.000; unplanned 1:51.500" in failed["claims"][0]["detail"]
    assert all(x["pass"] is not False for x in failed["choices"]), failed["choices"]

    # One cut added inside the long take: the edit matches its own plan, and
    # only the hold rule fails.
    held = dict(recipe, shots=[dict(s) for s in shots])
    held["shots"].insert(6, {"start": 36.0, "label": "B1b a cut inside the take"})
    (temp / "held.json").write_text(json.dumps(held))
    cut = call("animatic", temp / "held.json", temp / "out/held.mp4")
    measured(temp / "held", cut["animatic"])
    broke = call("verify", ref, temp / "held", "--recipe", temp / "held.json", ok=False)
    assert all(c["pass"] for c in broke["claims"]), broke["claims"]
    wrong = [x for x in broke["choices"] if x["pass"] is False]
    assert wrong == [broke["choices"][0]] and wrong[0]["value"] == 1, broke["choices"]

    # A rule the film fails says nothing about the film; verify keeps no run.
    kept = (ref / "verify.json").read_text()
    loose = dict(recipe, rules=[dict(x) for x in recipe["rules"]])
    loose["rules"][2]["at_least"] = 8
    (temp / "loose.json").write_text(json.dumps(loose))
    refused = subprocess.run(
        [
            "uv",
            "run",
            scripts / "verify.py",
            ref,
            anim,
            "--recipe",
            temp / "loose.json",
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    assert refused.returncode and "do not describe the reference" in refused.stderr, (
        refused
    )
    assert "7 changes in D. Speeding cross-cut, wanted at least 8" in refused.stderr
    assert (ref / "verify.json").read_text() == kept

    # The black shot G1 (3:24.5 to 3:25.75) is pure black, with no band or label.
    black = subprocess.run(
        [
            "ffmpeg",
            "-v",
            "error",
            "-ss",
            "205",
            "-i",
            made["animatic"],
            "-frames:v",
            "1",
            "-f",
            "rawvideo",
            "-pix_fmt",
            "rgb24",
            "-",
        ],
        capture_output=True,
        check=True,
    ).stdout
    assert black and max(black) <= 2, max(black)

    side = call("compare", ref, anim)
    rows = {r["measure"]: r for r in side["rows"]}
    assert rows["shots"]["b"] == 65 and rows["longest shot s"]["b"] == 20.5
    assert (anim / "compare.md").is_file()

    # The studio and teardown.md show both runs, the current recipe's first.
    board = json.loads((scripts.parent / "assets/board.json").read_text())
    board.update(
        form="Animated short",
        summary="Long holds break into fast runs that end on a wide.",
        coverage="Shot sheets and summary only.",
        sections=[{"start": 0, "end": 231.521, "name": "Whole film"}],
        choices=["holds", "runs", "black"],
        beat_sheet=[
            {"start": 0, "end": 26, "beat": "Arrive", "action": "Show the place"}
        ],
        materials=[
            {
                "beat": "Arrive",
                "what": "A high wide of the place",
                "count": 1,
                "role": "scene",
                "how": "Blender, camera locked",
            }
        ],
    )
    board["recipe"].update(
        premise="A night shift at a bakery, cut to the same pace.",
        duration=recipe["duration"],
        carry=[
            {
                "choice": key,
                "rule": "Hold long, then break into a fast run that ends on a wide.",
                "make": "Blender scenes rendered on the edit list.",
                "check": "Measured: the run's changes a minute against the holds'.",
                "free": "The subject and the number of runs.",
            }
            for key in board["choices"]
        ],
        look=[
            {
                "class": "Bakery interiors",
                "beats": ["Arrive"],
                "reference": "Feature-style 3D: a dim barbershop under warm lamps, "
                "with shallow focus on the faces.",
                "ours": "Blender scenes of a bakery at night: block models, "
                "one warm oven light against a cold window.",
                "finish": "Depth of field on the wide, then one grade: "
                "warm lamps, blue shadows, light grain.",
                "role": "scene",
                "gap": "Block models will not reach its character animation.",
            }
        ],
        sound=[
            {
                "layer": "voice",
                "reference": "Short spoken lines, from the uploader's captions.",
                "ours": "No speech: the baker works alone.",
                "role": "none",
                "gap": "The reference's dialogue has no counterpart.",
            },
            {
                "layer": "music",
                "reference": "Not listened to: shot sheets and summary only.",
                "ours": "No music: the toolbox has no music role.",
                "role": "none",
                "gap": "Unknown until the reference is listened to.",
            },
            {
                "layer": "effects",
                "reference": "Not listened to: shot sheets and summary only.",
                "ours": "No effects: the toolbox has no role to make them.",
                "role": "none",
                "gap": "Unknown until the reference is listened to.",
            },
        ],
        toolbox=[
            {
                "role": "scene",
                "use": "Every shot",
                "route": "Local: Blender",
                "check": "Frame count matches the edit list",
            }
        ],
        build=[
            {
                "step": "Render the edit list",
                "role": "scene",
                "makes": "All shots",
                "check": "verify.py passes",
            }
        ],
    )
    (ref / "board.json").write_text(json.dumps(board))
    (ref / "claims.jsonl").write_text(
        "".join(
            json.dumps(
                {
                    "id": key,
                    "kind": "measured",
                    "title": key,
                    "lens": "edit rhythm",
                    "evidence": "From the shot list.",
                    "why": "It sets the pace.",
                    "spans": [[0, 30]],
                    "frames": [],
                    "confidence": "medium",
                    "paths": ["measures/shots.json"],
                    "audit": "supported",
                }
            )
            + "\n"
            for key in board["choices"]
        )
    )
    stray = dict(recipe, rules=[dict(x) for x in recipe["rules"]])
    stray["rules"][0]["choice"] = "pace"
    (temp / "stray.json").write_text(json.dumps(stray))
    refused = subprocess.run(
        [
            "uv",
            "run",
            scripts / "verify.py",
            ref,
            anim,
            "--recipe",
            temp / "stray.json",
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    assert refused.returncode and "pace has no carry row" in refused.stderr, refused
    bare = dict(recipe, rules=[x for x in recipe["rules"] if x["choice"] != "black"])
    (temp / "bare.json").write_text(json.dumps(bare))
    refused = subprocess.run(
        ["uv", "run", scripts / "verify.py", ref, anim, "--recipe", temp / "bare.json"],
        capture_output=True,
        text=True,
        check=False,
    )
    assert refused.returncode and "carry row black has no rule" in refused.stderr, (
        refused
    )
    made = call("verify", ref, anim, "--made")
    assert made["measured"]["role"] == "made" and made["pass"]
    call("board", ref)
    teardown = (ref / "teardown.md").read_text()
    holds = teardown.split("**holds · holds**")[1].split("**runs")[0]
    assert "- Reference: pass, 0 changes strictly inside B. One take" in holds, holds
    assert "- Animatic: pass, 0 changes strictly inside B. One take" in holds, holds
    assert "- Made video: pass, 0 changes strictly inside B. One take" in holds, holds
    black = teardown.split("**black · black**")[1].split("### Toolbox")[0]
    assert (
        "- Reference: pass, 1 of 1 hard cuts" in black
        and "to look at, Open a frame" in black
    ), black
    assert "pass, Open a frame" not in black
    part = teardown.split("## Recipe check")[1]
    assert part.index("**Pass**: recipe.json") < part.index("**Fail**: moved.json")
    assert "- FAIL holds count: reference 0 changes strictly inside B. One take" in part
    assert "- LOOK black: Open a frame from the black beat" in part
    assert "an earlier or other recipe than recipe.json" in part
    assert "FAIL cut times within 2 frames" in part
    assert '"verify":[{"recipe":"recipe.json"' in (ref / "index.html").read_text()
    field = here.with_name("field-test-recipe.json")
    tag = call("animatic", field, temp / "out/field.mp4")
    measured(temp / "field-anim", tag["animatic"])
    tagged = call("verify", ref, temp / "field-anim", "--recipe", field)
    assert tagged["pass"], tagged
    # The title card's edges inside the one take, and the second card's inside
    # the tags, are set aside for the rules too: no change inside the hold, and
    # the tags' seven cuts and no more.
    assert [x["value"] for x in tagged["choices"]] == [0, 7, None], tagged["choices"]

    close = json.loads(field.read_text())
    close["shots"][5]["color"] = [106, 106, 106]
    close["shots"][6]["color"] = [100, 100, 100]
    (temp / "close.json").write_text(json.dumps(close))
    refused = subprocess.run(
        [
            "uv",
            "run",
            scripts / "animatic.py",
            temp / "close.json",
            temp / "out/close.mp4",
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    assert refused.returncode and "differ by 6 grey levels" in refused.stderr, refused

    inset = json.loads(field.read_text())
    inset["text_cards"][1] = {"start": 30.3, "end": 32.5, "text": "TAKE 2"}
    (temp / "inset.json").write_text(json.dumps(inset))
    refused = subprocess.run(
        [
            "uv",
            "run",
            scripts / "animatic.py",
            temp / "inset.json",
            temp / "out/inset.mp4",
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    assert refused.returncode and "leaves 0.30 s of flat colour" in refused.stderr, (
        refused
    )

    print(
        "recipe check passed:",
        passed["claims"][0]["detail"],
        "|",
        failed["claims"][0]["detail"],
    )
