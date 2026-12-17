# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Exercise the studio contract on a measured Coffee Run folder, without its media.

The teardown must keep label counts separate from the audit, never promote an
unsupported claim, and keep the last usable pair when an edit is invalid.

The ledger is written the way a reading writes it: the field test found readers
adding 20 to 30 claims one call at a time and editing verdicts by hand, so the
whole candidate ledger goes in with one add, a batch with one bad row writes
nothing and names that row, and verdicts go in one at a time with verdict.

The recipe carries the look and the sound beside the cuts: a film made from a
recipe without them can pass every check and still fall far short of its
reference, so the builder refuses a recipe without them.
Both outputs show each row, and mark what a route leaves short of the reference.
"""

import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

builder = Path(__file__).resolve().parents[1] / "board.py"
ledger = builder.with_name("claims.py")
source = Path(sys.argv[1])
FINISH = "Flat shading, one palette per street, motion blur on the backdrop only."
BED = "One 20 s bed of ffmpeg tones on a 140 BPM grid."
SHORT = "Tones will not reach a scored and mixed track."
LABELS = {"measured": 1, "seen": 3, "inferred": 0, "unknown": 0}
VERDICTS = {"supported": 4, "contradicted": 0, "not shown": 1}


def claims(root, *args, stdin=None, error=None):
    result = subprocess.run(
        [sys.executable, ledger, root, *args],
        input=stdin,
        text=True,
        capture_output=True,
        check=False,
    )
    if error:
        assert result.returncode and error in result.stderr, result
    else:
        assert not result.returncode, result.stderr
        return json.loads(result.stdout)


def write(root, name, value):
    (root / name).write_text(json.dumps(value), encoding="utf8")


def run(root, data, error=None):
    write(root, "board.json", data)
    result = subprocess.run(
        [sys.executable, builder, root], text=True, capture_output=True, check=False
    )
    if error:
        assert result.returncode and error in result.stderr, result
    else:
        assert not result.returncode, result.stderr
        return json.loads(result.stdout)


def part(report, start, end):
    """The text between two markers, which must both be there in that order."""
    _, opened, rest = report.partition(start)
    body, closed, _ = rest.partition(end)
    assert opened and closed, (start, end)
    return body


with tempfile.TemporaryDirectory() as temp:
    root = Path(temp)
    shutil.copy(source / "manifest.json", root)
    for folder in ["measures", "sheets"]:
        shutil.copytree(source / folder, root / folder, symlinks=True)
    data = json.loads((builder.parents[1] / "assets/board.json").read_text())
    data.update(
        form="Animated short",
        summary="A repeated run changes meaning at each stop.",
        coverage="Overview at one second intervals; no direct listening.",
        sections=[{"start": 7, "end": 44, "name": "First run"}],
        choices=["run", "palette", "stop"],
        findings=["repeat"],
        beat_sheet=[{"start": 0, "end": 20, "beat": "Run", "action": "Keep moving"}],
        materials=[
            {
                "beat": "Run",
                "what": "A long strip of original scenery",
                "count": 1,
                "role": "scene",
                "how": "One Blender scene, camera tracking sideways",
            }
        ],
    )
    data["recipe"].update(
        premise="A courier cycles one route through a new town.",
        duration=20,
        look=[
            {
                "class": "Profile ride",
                "beats": ["Run"],
                "reference": "A small figure in profile crosses flat graphic sets, "
                "and the whole palette changes at each location.",
                "ours": "One Blender scene: a courier on a bicycle in profile, "
                "the camera tracking sideways past three streets.",
                "finish": FINISH,
                "role": "scene",
                "gap": "Block models will not reach its character animation.",
            }
        ],
        sound=[
            {
                "layer": "voice",
                "reference": "No speech: no captions, and none was recognised.",
                "ours": "No voice; the ride is told in pictures.",
                "role": "none",
                "gap": "none",
            },
            {
                "layer": "music",
                "reference": "A score under the whole film, measured near 140 BPM.",
                "ours": BED,
                "role": "music",
                "gap": SHORT,
            },
            {
                "layer": "effects",
                "reference": "Not listened to; unknown under the score.",
                "ours": "No effects; the bed carries the ride.",
                "role": "none",
                "gap": "Unknown until the reference is listened to.",
            },
        ],
        toolbox=[
            {
                "role": "scene",
                "use": "The route and the rider",
                "route": "Local: Blender, run by a script",
                "check": "The rider stays in profile",
            },
            {
                "role": "music",
                "use": "One bed under the whole ride",
                "route": "Local: ffmpeg tones",
                "check": "The first beat lands on the first frame",
            },
        ],
        build=[
            {
                "step": "Render the route",
                "role": "scene",
                "makes": "One sideways track",
                "check": "Open a frame a second",
            }
        ],
    )
    rows = []
    for key, kind, lens, title, evidence in [
        (
            "run",
            "seen",
            "camera and staging",
            "Side view",
            "The runner stays in profile.",
        ),
        (
            "palette",
            "seen",
            "colour and light",
            "Distinct locations",
            "The backdrop changes hue.",
        ),
        (
            "stop",
            "seen",
            "writing and structure",
            "A pause",
            "The run ends at a counter.",
        ),
        (
            "repeat",
            "measured",
            "edit rhythm",
            "Repeat",
            "The strongest lag is 50 seconds.",
        ),
        (
            "take",
            "inferred",
            "edit rhythm",
            "One take",
            "The overview cannot rule out hidden cuts.",
        ),
    ]:
        rows.append(
            {
                "id": key,
                "kind": kind,
                "title": title,
                "lens": lens,
                "evidence": evidence,
                "why": "The repeating route makes changes easy to compare.",
                "spans": [[7, 55]],
                "frames": [],
                "confidence": "medium",
                "paths": [
                    "measures/visual.json"
                    if key == "repeat"
                    else "sheets/overview-001.jpg"
                ],
            }
        )
    (root / "claims.jsonl").write_text("")
    bad = dict(rows[2], id="late", frames=[60])
    batch = "".join(json.dumps(c) + "\n" for c in [*rows, bad])
    claims(root, "add", stdin=batch, error="late: Frame outside cited spans")
    assert (root / "claims.jsonl").read_text() == ""
    added = claims(root, "add", stdin=json.dumps(rows))
    assert added == {"added": [c["id"] for c in rows], "count": len(rows)}
    for c in rows:
        verdict = "not shown" if c["id"] == "take" else "supported"
        claims(root, "verdict", c["id"], verdict)
        c["audit"] = verdict
    claims(root, "verdict", "nobody", "supported", error="Unknown claim id")
    assert claims(root, "list") == rows
    # The plan carries every ranked choice once, as a rule with no clock time in it.
    rule = {
        "rule": "Keep the subject in profile while the backdrop changes.",
        "make": "One sideways camera in a Blender scene.",
        "check": "Look at one frame per location.",
        "free": "The subject and the route.",
    }
    data["recipe"]["carry"] = [dict(rule, choice=k) for k in ["run", "palette"]]
    run(root, data, "recipe.carry: no row for stop")
    data["recipe"]["carry"].append(dict(rule, choice="stop", rule="Stop at 0:44."))
    run(root, data, "recipe.carry[2].rule")
    data["recipe"]["carry"][2] = dict(rule, choice="stop")

    def plan(**change):
        return dict(data, recipe=dict(data["recipe"], **change))

    # A plan of the cuts alone is refused, with what to add and where it is described.
    cuts_only = {k: v for k, v in data["recipe"].items() if k != "look"}
    run(
        root,
        dict(data, recipe=cuts_only),
        "recipe.look: reav no longer builds a recipe without its look; add look "
        "(one row per picture class, saying how it is made and finished) "
        "in the shape from assets/board.json and references/recipe.md",
    )
    # Every beat is made as some picture class: a second beat needs a look row too.
    brake = {"start": 16, "end": 20, "beat": "Stop", "action": "Brake at the counter"}
    ride = dict(data["beat_sheet"][0], end=16)
    run(root, dict(data, beat_sheet=[ride, brake]), "recipe.look: no row for beat Stop")
    # A look is made by a tool the plan has: stills is a role, but not in this toolbox.
    drawn = dict(data["recipe"]["look"][0], role="stills")
    run(root, plan(look=[drawn]), "recipe.look[0].role: expected a toolbox role")
    # The sound is voice, music and effects, each stated even when left out.
    run(
        root,
        plan(sound=data["recipe"]["sound"][:2]),
        "recipe.sound: no row for effects",
    )

    result = run(root, data)
    assert result["labels"] == LABELS and result["audit"] == VERDICTS
    # Both outputs carry what the plan says of the look and the sound.
    page = (root / "index.html").read_text(encoding="utf8")
    studio = json.loads(
        part(page, '<script type="application/json" id="data">', "</script>")
    )
    assert studio["recipe"]["look"][0]["finish"] == FINISH
    assert studio["recipe"]["sound"][1]["ours"] == BED
    report = (root / "teardown.md").read_text(encoding="utf8")
    look = part(report, "### Look to carry\n", "### Sound to carry\n")
    sound = part(report, "### Sound to carry\n", "## Toolbox\n")
    assert "- Finish: " + FINISH in look and "- Ours: " + BED in sound
    # What a route leaves short of the reference is marked; the word none is not.
    assert "- **Gap:** " + SHORT in part(sound, "**music**", "**effects**")
    assert "- Gap: none" in part(sound, "**voice**", "**music**")
    # The pre-publication audit must account for every supported finding, even
    # when the missing ID would otherwise still count in the ledger totals.
    audit = [sys.executable, builder.with_name("claims.py"), root, "audit"]
    counts = json.loads(subprocess.check_output(audit))
    assert counts == {"labels": LABELS, "verdicts": VERDICTS}
    write(root, "board.json", dict(data, findings=[]))
    missing = subprocess.run(audit, check=False, text=True, capture_output=True)
    assert missing.returncode and "repeat" in missing.stderr, missing

    outputs = [root / name for name in ["index.html", "teardown.md"]]
    good = [p.read_bytes() for p in outputs]
    run(root, dict(data, findings=["take"]), "findings[0]")
    # The beat sheet runs on the new video's 20 s clock, not the reference's.
    data["beat_sheet"][0]["end"] = 44
    run(root, data, "beat_sheet[0].end")
    data["beat_sheet"][0]["end"] = 20
    # A board written for the three human budgets stops and names what to rewrite.
    tiers = [{"name": "Phone", "kit": "Phone", "time": "A day", "steps": ["Film it."]}]
    run(
        root,
        dict(data, recipe=tiers * 3, shot_list=[]),
        "recipe, shot_list: this board has the earlier three-tier recipe",
    )
    assert good == [p.read_bytes() for p in outputs]

    # A re-check may leave fewer than three choices and invalidate the whole plan.
    data["choices"] = ["run", "palette"]
    data["recipe"]["carry"].pop()
    run(root, data, "choices")
    data["mine"] = {
        "subject": "A day at the bakery",
        "duration": 30,
        "tools": "local",
        "keep": [],
        "beats": [
            {"start": 0, "end": 30, "beat": "Morning", "action": "Pan past the ovens."}
        ],
    }
    whole = data["recipe"]["carry"] + [dict(rule, choice="stop")]
    full = dict(data, choices=["run", "palette", "stop"])
    run(root, dict(full, recipe=dict(data["recipe"], carry=whole)), "keep")
    data["rechecks"] = [
        {"claim": "take", "note": "The overview cannot rule out hidden cuts."}
    ]
    run(root, data, "choices")
    data["choices"].append("stop")
    data["recipe"]["carry"].append(dict(rule, choice="stop"))
    run(root, data, "mine.keep")
    data["mine"]["keep"] = ["stop"]
    run(root, data)

    def choices():
        report = (root / "teardown.md").read_text(encoding="utf8")
        return report.split("## Choices\n", 1)[1].split("\n## ", 1)[0]

    assert "A pause" in choices()
    claims(root, "verdict", "stop", "not shown")
    data["rechecks"].append(
        {"claim": "stop", "note": "The overview does not establish a complete stop."}
    )
    data["withdrawn_choices"] = [data["choices"].pop()]
    data["recipe"]["carry"].pop()
    lost = data["mine"]["keep"].pop()
    run(root, data, "mine.keep")
    data["mine"]["withdrawn_keep"] = ["take"]
    run(root, data, "mine.withdrawn_keep")
    data["mine"]["withdrawn_keep"] = [lost]
    run(root, data)
    report = (root / "teardown.md").read_text(encoding="utf8")
    assert "Partial update" in report and "My version needs revision" in report
    assert (
        "Side view" in choices()
        and "Distinct locations" in choices()
        and "A pause" not in choices()
        and "One take" not in report
    )
