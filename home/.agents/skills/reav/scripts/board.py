# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Build both views from one checked snapshot, without re-measuring the video."""

import hashlib
import html
import json
import math
import re
from collections import Counter
from pathlib import Path
from tempfile import NamedTemporaryFile

from claims import check
from core import emit, load, main, open_folder, parser, register

KIT = Path(__file__).resolve().parents[1] / "assets" / "studio"


def require(condition, field, message):
    if not condition:
        raise ValueError(f"{field}: {message}")


def text(value, field):
    require(isinstance(value, str) and value.strip(), field, "expected nonempty text")
    return value


def array(value, field, minimum=0):
    require(
        isinstance(value, list) and len(value) >= minimum,
        field,
        f"expected list with at least {minimum} entries",
    )
    return value


def number(value, field, lo=-math.inf, hi=math.inf):
    require(
        type(value) in (int, float) and math.isfinite(value) and lo <= value <= hi,
        field,
        "expected a finite number in range",
    )
    return value


def fields(row, field, names):
    require(isinstance(row, dict), field, "expected object")
    for key in names.split():
        text(row.get(key), f"{field}.{key}")


def strings(row, key, minimum=0):
    return [
        text(v, f"{key}[{i}]") for i, v in enumerate(array(row.get(key), key, minimum))
    ]


def timed(rows, field, duration, names, ordered=False):
    last = 0
    for i, row in enumerate(array(rows, field, int(ordered))):
        label = f"{field}[{i}]"
        fields(row, label, names)
        a = number(row.get("start"), label + ".start", last, duration)
        z = number(row.get("end"), label + ".end", a, duration)
        require(z > a, label + ".end", "must follow start")
        if ordered:
            last = z
        if "kind" in row:
            text(row["kind"], label + ".kind")
    return rows


def picture(root, name, field):
    require(
        re.fullmatch(
            r"(frames|sheets|measures)/[\w.-]+\.(jpg|jpeg|png|webp)", text(name, field)
        )
        and (root / name).is_file(),
        field,
        "expected a kept picture path",
    )


def ledger(root, duration):
    claims = {}
    for i, line in enumerate(
        (root / "claims.jsonl").read_text(encoding="utf8").split("\n"), 1
    ):
        if not line.strip():
            continue
        try:
            c = json.loads(line)
            fields(c, "claim", "id audit")
            check(c, root, duration)
            require(c["id"] not in claims, "id", "duplicate claim")
            c.pop("check", None)  # Only board rechecks can supply a review note.
            claims[c["id"]] = c
        except (ValueError, KeyError, TypeError) as exc:
            raise ValueError(f"claims.jsonl row {i}: {exc}") from exc
    return claims


def content(root, duration, sheets):
    b = load(root / "board.json")
    fields(b, "board", "form summary")
    earlier(b)
    b.setdefault(
        "coverage",
        f"{sheets['count']} overview samples, {sheets['step']} s step. Review scope not recorded.",
    )
    text(b["coverage"], "coverage")
    for key in b:
        require(
            key
            in [
                "form",
                "summary",
                "coverage",
                "sections",
                "choices",
                "withdrawn_choices",
                "findings",
                "recipe",
                "beat_sheet",
                "materials",
                "unknowns",
                "closer",
                "rechecks",
                "mine",
            ],
            "board." + key,
            "unexpected field",
        )
    timed(b.get("sections"), "sections", duration, "name", True)
    strings(b, "unknowns")
    rows = ledger(root, duration)
    supported = {k: c for k, c in rows.items() if c["audit"] == "supported"}
    choices = strings(b, "choices")
    require(len(choices) <= 6, "choices", "expected three to six ranked IDs")
    findings = strings(b, "findings")
    ids = choices + findings
    require(len(set(ids)) == len(ids), "choices/findings", "duplicate claim ID")
    for key in ["choices", "findings"]:
        for i, k in enumerate(b[key]):
            require(k in supported, f"{key}[{i}]", "expected supported claim ID")
    for i, r in enumerate(array(b.get("rechecks"), "rechecks")):
        fields(r, f"rechecks[{i}]", "claim note")
        require(r["claim"] in rows, f"rechecks[{i}].claim", "unknown ID")
        rows[r["claim"]]["check"] = r["note"]
    failed = {r["claim"] for r in b["rechecks"] if r["claim"] not in supported}
    withdrawn = strings(b, "withdrawn_choices") if "withdrawn_choices" in b else []
    require(
        set(withdrawn) <= failed and len(set(withdrawn)) == len(withdrawn),
        "withdrawn_choices",
        "expected distinct former ranked IDs with failed re-checks",
    )
    require(
        len(choices) + len(withdrawn) >= 3,
        "choices",
        "expected three supported IDs unless withdrawn on re-check",
    )
    if len(choices) < 3:
        b["partial"] = (
            f"Partial update after re-check · Supported choices: {len(choices)}. The usual minimum is three."
        )
    for i, c in enumerate(timed(b.get("closer"), "closer", duration, "src caption")):
        picture(root, c["src"], f"closer[{i}].src")
    recipe(b, choices)
    if "mine" in b:
        m = b["mine"]
        fields(m, "mine", "subject")
        require(m.get("tools") in TOOLS, "mine.tools", "expected local or cloud")
        length = number(m.get("duration"), "mine.duration", 1, LONGEST)
        keep = strings(m, "keep")
        lost = strings(m, "withdrawn_keep") if "withdrawn_keep" in m else []
        require(
            set(lost) <= set(withdrawn) and len(set(lost)) == len(lost),
            "mine.withdrawn_keep",
            "expected distinct IDs from withdrawn_choices",
        )
        if not keep:
            require(
                lost,
                "mine.keep",
                "expected at least one ranked ID unless withdrawn on re-check",
            )
            b["revision"] = (
                "My version needs revision. A re-check withdrew the last kept choice. These beats are a draft."
            )
        require(
            set(keep) <= set(choices) and len(set(keep)) == len(keep),
            "mine.keep",
            "expected distinct ranked IDs",
        )
        timed(m.get("beats"), "mine.beats", length, "beat action", True)
    b["claims"] = [supported[k] for k in choices]
    b["findings"] = [supported[k] for k in findings]
    labels = Counter(c["kind"] for c in supported.values())
    b["labels"] = {
        k: labels[k]
        for k in dict.fromkeys(["measured", "seen", "inferred", "unknown", *labels])
    }
    counts = Counter(c["audit"] for c in rows.values())
    b["audit"] = {k: counts[k] for k in ("supported", "contradicted", "not shown")}
    b["citations"] = [
        {
            "id": k,
            "kind": c["kind"],
            "title": c["title"],
            "paths": c["paths"],
            "spans": c["spans"],
            "confidence": c["confidence"],
        }
        for k, c in supported.items()
    ]
    return b


ROLES = ["scene", "stills", "motion", "voice", "music", "type", "edit"]
LAYERS = ["voice", "music", "effects"]
TOOLS = ["local", "cloud"]
LONGEST = 3600
# A clock reading such as 0:32 or 1:02.5 names one moment of one video; a rule
# must hold for another subject at another length, so it may not carry one.
TIMECODE = re.compile(r"\b\d{1,2}:[0-5]\d\b")
STARTER = "assets/board.json and references/recipe.md"
PRODUCTION = {
    "look": "one row per picture class, saying how it is made and finished",
    "sound": "one row each for voice, music and effects",
}


def earlier(b):
    """Stop a board written for the three human budgets, naming what to rewrite."""
    old = []
    if isinstance(b.get("recipe"), list):
        old.append("recipe")
    if "shot_list" in b:
        old.append("shot_list")
    if isinstance(b.get("mine"), dict) and (
        "tier" in b["mine"] or "shots" in b["mine"]
    ):
        old.append("mine")
    require(
        not old,
        ", ".join(old),
        "this board has the earlier three-tier recipe, which reav no longer builds; "
        f"rewrite {' and '.join(old)} in the new shape from {STARTER}"
        + ("; shot_list becomes materials" if "shot_list" in old else ""),
    )


def production(r, beats, roles):
    """The look and the sound: a plan of the edit alone gives the right cuts on a slide deck."""
    absent = [key for key in PRODUCTION if not r.get(key)]
    require(
        not absent,
        ", ".join("recipe." + key for key in absent),
        f"reav no longer builds a recipe without its {' and '.join(absent)}; add "
        + " and ".join(f"{key} ({PRODUCTION[key]})" for key in absent)
        + f" in the shape from {STARTER}",
    )
    classes, shown = [], []
    for i, row in enumerate(array(r["look"], "recipe.look", 1)):
        label = f"recipe.look[{i}]"
        fields(row, label, "class reference ours finish role gap")
        for j, beat in enumerate(array(row.get("beats"), label + ".beats", 1)):
            require(beat in beats, f"{label}.beats[{j}]", "expected a beat_sheet beat")
        require(row["role"] in roles, label + ".role", "expected a toolbox role")
        classes.append(row["class"])
        shown.extend(row["beats"])
    require(
        len(set(classes)) == len(classes), "recipe.look", "expected distinct classes"
    )
    bare = [k for k in dict.fromkeys(beats) if k not in shown]
    require(not bare, "recipe.look", "no row for beat " + ", ".join(bare))
    heard = []
    for i, row in enumerate(array(r["sound"], "recipe.sound", 1)):
        label = f"recipe.sound[{i}]"
        fields(row, label, "layer reference ours role gap")
        layer = row["layer"]
        require(layer in LAYERS, label + ".layer", "expected " + ", ".join(LAYERS))
        require(layer not in heard, label + ".layer", f"{layer} has a row already")
        require(
            row["role"] in [*roles, "none"],
            label + ".role",
            "expected a toolbox role, or none for a layer the new video leaves out",
        )
        heard.append(layer)
    silent = [k for k in LAYERS if k not in heard]
    require(not silent, "recipe.sound", "no row for " + ", ".join(silent))


def recipe(b, choices):
    """The agent's plan: one carry row per ranked choice, the look, the sound, a toolbox, a build order."""
    r = b.get("recipe")
    fields(r, "recipe", "premise")
    for key in r:
        require(
            key
            in ["premise", "duration", "carry", "look", "sound", "toolbox", "build"],
            "recipe." + key,
            "unexpected field",
        )
    length = number(r.get("duration"), "recipe.duration", 1, LONGEST)
    carried = []
    for i, row in enumerate(array(r.get("carry"), "recipe.carry")):
        label = f"recipe.carry[{i}]"
        fields(row, label, "choice rule make check free")
        require(row["choice"] in choices, label + ".choice", "expected a ranked ID")
        require(
            not TIMECODE.search(row["rule"]),
            label + ".rule",
            "a rule states a relationship, not a time in this video; "
            "write it so it holds for another subject and length",
        )
        carried.append(row["choice"])
    require(
        len(set(carried)) == len(carried),
        "recipe.carry",
        "expected one row per ranked choice",
    )
    missing = [k for k in choices if k not in carried]
    require(not missing, "recipe.carry", "no row for " + ", ".join(missing))
    roles = []
    for i, row in enumerate(array(r.get("toolbox"), "recipe.toolbox", 1)):
        label = f"recipe.toolbox[{i}]"
        fields(row, label, "role use route check")
        require(row["role"] in ROLES, label + ".role", "expected " + ", ".join(ROLES))
        roles.append(row["role"])
    require(len(set(roles)) == len(roles), "recipe.toolbox", "expected distinct roles")
    for i, row in enumerate(array(r.get("build"), "recipe.build", 1)):
        label = f"recipe.build[{i}]"
        fields(row, label, "step role makes check")
        require(
            row["role"] in ["plan", *roles, "check"],
            label + ".role",
            "expected plan, check or a toolbox role",
        )
    beats = timed(b.get("beat_sheet"), "beat_sheet", length, "beat action", True)
    names = [row["beat"] for row in beats]
    production(r, names, roles)
    for i, row in enumerate(array(b.get("materials"), "materials", 1)):
        label = f"materials[{i}]"
        fields(row, label, "beat what role how")
        require(
            row["beat"] in names or row["beat"] == "all",
            label + ".beat",
            "expected a beat_sheet beat, or all for the whole video",
        )
        require(
            type(row.get("count")) is int and row["count"] > 0,
            label + ".count",
            "expected a positive whole number",
        )
        require(row["role"] in roles, label + ".role", "expected a toolbox role")


ROW_KINDS = ["ratio", "count", "sync", "silence", "look"]
SOURCES = [("reference", "Reference"), ("animatic", "Animatic"), ("made", "Made video")]


def rule_rows(rows, field, carried):
    for j, x in enumerate(array(rows, field)):
        label = f"{field}[{j}]"
        fields(x, label, "choice detail")
        require(x.get("kind") in ROW_KINDS, label + ".kind", "expected a rule kind")
        require(
            x["pass"] is None
            if x["kind"] == "look"
            else isinstance(x.get("pass"), bool),
            label + ".pass",
            "expected true or false, or null for a look",
        )
        require(
            carried is None or x["choice"] in carried,
            label + ".choice",
            "expected the ID of a recipe.carry row",
        )
    return rows


def results(runs, carried):
    """Each carry row's rule rows on the reference, the animatic and the made video.

    Each source takes the newest run of the current recipe.json; the reference's
    rows come from the newest such run, since every run checks the reference first.
    """
    out = {k: {"reference": None, "animatic": None, "made": None} for k in carried}
    newest = {}
    for run in runs:
        if run["current"]:
            newest.setdefault(run["measured"].get("role", "animatic"), run)
            newest.setdefault("reference", run)
    for source, run in newest.items():
        rows = run.get(source if source == "reference" else "choices") or []
        for k in carried:
            mine = [x for x in rows if x["choice"] == k]
            if mine:
                out[k][source] = {
                    "rows": mine,
                    "folder": None
                    if source == "reference"
                    else run["measured"]["folder"],
                }
    return out


def checks(root, carried=None):
    """Recipe check runs kept by verify.py, each marked against the current recipe.json."""
    kept = root / "verify.json"
    if not kept.is_file():
        return []
    own = root / "recipe.json"
    sha = hashlib.sha256(own.read_bytes()).hexdigest() if own.is_file() else None
    runs = array(load(kept).get("runs"), "verify.runs")
    for i, run in enumerate(runs):
        label = f"verify.runs[{i}]"
        fields(run, label, "recipe recipe_sha256 scope")
        fields(run.get("measured"), label + ".measured", "title folder")
        require(
            isinstance(run.get("pass"), bool), label + ".pass", "expected true or false"
        )
        require(
            run["measured"].get("role", "animatic") in ["animatic", "made"],
            label + ".measured.role",
            "expected animatic or made",
        )
        current = run["recipe_sha256"] == sha
        for key in ["reference", "choices"]:
            rule_rows(run.get(key, []), f"{label}.{key}", carried if current else None)
        for j, c in enumerate(array(run.get("claims"), label + ".claims", 1)):
            fields(c, f"{label}.claims[{j}]", "claim detail")
            require(
                isinstance(c.get("pass"), bool),
                f"{label}.claims[{j}].pass",
                "expected true or false",
            )
        run["current"] = current
    return sorted(runs, key=lambda run: not run["current"])


def lanes(root, manifest, board, duration):
    def measure(key):
        return load(root / "measures" / f"{key}.json")

    result = [{"type": "segments", "label": "Structure", "items": board["sections"]}]
    picture(root, manifest.get("barcode"), "barcode")
    result.append({"type": "image", "label": "Colour", "src": manifest["barcode"]})
    visual = measure("visual")
    fields(visual, "visual", "")
    changes = array(visual["palette_boundaries"], "palette_boundaries")
    for pair in changes:
        require(
            len(array(pair, "palette_boundaries")) == 2,
            "palette_boundaries",
            "expected time and distance",
        )
        number(pair[0], "palette_boundaries.time", 0, duration)
        number(pair[1], "palette_boundaries.distance", 0)
    result.append({"type": "ticks", "label": "Colour changes", "at": changes})
    shots = array(measure("shots"), "shots", 1)
    cuts, soft = [], []
    for shot in shots[1:]:
        fields(shot, "shots", "")
        t = number(shot.get("start_time"), "shots.start_time", 0, duration)
        (cuts if shot.get("transition_in", "cut") == "cut" else soft).append(t)
    result.append({"type": "ticks", "label": "Cuts", "cls": "strong", "at": cuts})
    if soft:
        result.append({"type": "ticks", "label": "Transitions", "at": soft})
    audio = measure("audio")
    fields(audio, "audio", "")
    levels = array(audio["energy_db_per_s"], "energy_db_per_s")
    if levels:
        result.append(
            {
                "type": "curve",
                "label": "Loudness",
                "step": 1,
                "values": [number(x, "energy_db_per_s") for x in levels],
            }
        )
    beats = array(audio["beats"], "beats")
    if beats:
        bpm = round(number(audio["tempo"], "tempo", 0))
        # The grid estimates pulse, not downbeats. Mark groups of four as a guide.
        ticks = [number(t, "beats", 0, duration) for t in beats]
        result.append(
            {
                "type": "ticks",
                "label": f"Bars* · {bpm} BPM",
                "cls": "quiet",
                "at": ticks[::4],
            }
        )
    cues = array(measure("captions"), "captions")
    label, field = "Captions", "captions"
    if not cues and (root / "measures/speech.json").is_file():
        saved = measure("speech")
        fields(saved, "speech", "")
        label, field = "Speech (est.)", "speech.rows"
        cues = array(saved.get("rows"), field)
    speech = []
    for c in cues:
        fields(c, field, "")
        a, z = (
            max(0, number(c.get("start"), field + ".start")),
            min(duration, number(c.get("end"), field + ".end")),
        )
        if z > a:
            speech.append({"start": a, "end": z, "name": ""})
    if speech:
        result.append({"type": "segments", "label": label, "items": speech})
    return result


def snapshot(root):
    m = open_folder(root)
    fields(m, "manifest", "id source")
    f = m["facts"]
    fields(f, "facts", "title aspect media")
    for k in ["credit", "license"]:
        if f.get(k) is not None:
            require(isinstance(f[k], str), "facts." + k, "expected text or null")
    for k in ["duration", "fps"]:
        require(number(f.get(k), "facts." + k) > 0, "facts." + k, "must be positive")
    require(
        re.fullmatch(r"media/video\.\w+", f["media"]),
        "facts.media",
        "expected local video",
    )
    if not (root / f["media"]).is_file():
        f["media"] = None
    s = m["sheets"]
    fields(s, "sheets", "")
    for k in ["count", "cols", "rows", "cellw", "cellh", "width", "pad", "lab", "step"]:
        require(
            type(s.get(k)) is int and s[k] > 0,
            "sheets." + k,
            "expected positive integer",
        )
    files = strings(s, "files", 1)
    require(
        len(files) == math.ceil(s["count"] / (s["cols"] * s["rows"])),
        "sheets.files",
        "page count mismatch",
    )
    for name in files:
        picture(root, name, "sheets.files")
    times = [
        number(t, "sheets.times", 0, f["duration"])
        for t in array(s.get("times"), "sheets.times")
    ]
    require(
        len(times) == s["count"] and times == sorted(times),
        "sheets.times",
        "expected one ordered time per sample",
    )
    b = content(root, f["duration"], s)
    carried = [row["choice"] for row in b["recipe"]["carry"]]
    b["verify"] = checks(root, carried)
    b["results"] = results(b["verify"], carried)
    b["planId"] = hashlib.sha256(
        json.dumps(b.get("mine"), sort_keys=True).encode()
    ).hexdigest()[:16]
    return dict(
        b,
        id=m["id"],
        source=m["source"],
        facts=dict(f, form=b["form"]),
        sheets=s,
        lanes=lanes(root, m, b, f["duration"]),
    )


def page(data):
    def read(name):
        return (KIT / name).read_text(encoding="utf8")

    f = data["facts"]
    # Export discovers files in CSS and markup, not in the inline JSON.
    parts = {
        "TITLE": html.escape(f["title"]),
        "CSS": read("studio.css"),
        "JS": read("studio.js"),
        "SHEET_RULES": "\n".join(
            f'[data-sh="{i}"]{{background-image:url("{name}")}}'
            for i, name in enumerate(data["sheets"]["files"])
        ),
        "VIDEO_SRC": f' src="{f["media"]}"' if f["media"] else "",
        "LOOK_IMAGES": "".join(
            f'<img data-look="{i}" src="{c["src"]}" alt="Closer look {i + 1}" hidden>'
            for i, c in enumerate(data["closer"])
        ),
        "LANE_IMAGES": "".join(
            f'<img data-lane="{i}" src="{l["src"]}" alt="">'
            for i, l in enumerate(data["lanes"])
            if l["type"] == "image"
        ),
        "DATA": json.dumps(data, separators=(",", ":"), allow_nan=False).replace(
            "<", r"\u003c"
        ),
    }
    return re.sub(r"{{(\w+)}}", lambda match: parts[match[1]], read("studio.html"))


def tc(t):
    minutes, ms = divmod(round(1000 * t), 60000)
    return f"{minutes}:{ms / 1000:06.3f}".rstrip("0").rstrip(".")


def md(value):
    return re.sub(
        r"([\\`*_\[\]#|~])", r"\\\1", html.escape(" ".join(value.split()), quote=False)
    )


def verdict(x):
    return "LOOK" if x["pass"] is None else "PASS" if x["pass"] else "FAIL"


def outcome(got):
    """One carry row's rules on one source, for teardown.md."""
    if got is None:
        return "not checked yet"
    words = {"LOOK": "to look at", "PASS": "pass", "FAIL": "fail"}
    return "; ".join(
        f"{words[verdict(x)]}, {md(x['detail'].removeprefix('to look at: '))}"
        for x in got["rows"]
    ) + (f" ({md(got['folder'])})" if got["folder"] else "")


def markdown(d):
    f = d["facts"]
    out = [
        f"# {md(f['title'])}",
        "",
        " · ".join(
            md(str(v))
            for v in [
                d["form"],
                tc(f["duration"]),
                f["aspect"],
                f"{f['fps']:g} fps",
                f.get("credit"),
                f.get("license"),
                d["source"],
            ]
            if v
        ),
        "",
        md(d["summary"]),
        "",
        "Coverage: " + md(d["coverage"]),
    ]

    def heading(title):
        out.extend(["", "## " + title, ""])

    def table(title, labels, rows):
        heading(title)
        out.extend([" | ".join(labels), " | ".join(["---"] * len(labels))])
        out.extend(" | ".join(md(cell) for cell in row) for row in rows)

    def span(s):
        return f"{tc(s['start'])}–{tc(s['end'])}"

    def where(c):
        return ", ".join(f"{tc(a)}–{tc(z)}" for a, z in c["spans"])

    def gap(row):
        if row["gap"] == "none":
            return "- Gap: none"
        return "- **Gap:** " + md(row["gap"])

    def claim(c):
        out.extend(
            [
                f"**{md(c['title'])}** ({md(c['id'])}, {md(c['kind'])}) · {where(c)}",
                "",
                md(c["why"]),
                "",
                "Evidence: " + md(c["evidence"]),
                "",
            ]
        )
        if c["frames"]:
            out.extend(["Frames: " + ", ".join(map(tc, c["frames"])), ""])

    heading("Choices")
    if "partial" in d:
        out.extend([d["partial"], ""])
    for i, c in enumerate(d["claims"], 1):
        out.append(f"### {i}. {md(c['lens'])}")
        out.append("")
        claim(c)
    for lens in dict.fromkeys(c["lens"] for c in d["findings"]):
        heading("Further findings: " + md(lens))
        for c in d["findings"]:
            if c["lens"] == lens:
                claim(c)
    table(
        "Structure", ["Time", "Section"], ((span(s), s["name"]) for s in d["sections"])
    )
    heading("Make one like it")
    r = d["recipe"]
    titles = {c["id"]: c["title"] for c in d["claims"]}
    out.extend(
        [
            md(r["premise"]),
            "",
            f"Length of the new video: {tc(r['duration'])}. Every time below is on its clock.",
            "",
            "### Choices to carry",
            "",
        ]
    )
    for row in r["carry"]:
        out.extend(
            [
                f"**{md(row['choice'])} · {md(titles[row['choice']])}**",
                "",
                "- Rule: " + md(row["rule"]),
                "- Make: " + md(row["make"]),
                "- Check: " + md(row["check"]),
                "- Free: " + md(row["free"]),
                *(
                    f"- {name}: " + outcome(d["results"][row["choice"]][source])
                    for source, name in SOURCES
                ),
                "",
            ]
        )
    out.extend(["### Look to carry", ""])
    for row in r["look"]:
        out.extend(
            [
                f"**{md(row['class'])}**",
                "",
                "- Beats: " + ", ".join(map(md, row["beats"])),
                "- Reference: " + md(row["reference"]),
                "- Ours: " + md(row["ours"]),
                "- Finish: " + md(row["finish"]),
                "- Role: " + md(row["role"]),
                gap(row),
                "",
            ]
        )
    out.extend(["### Sound to carry", ""])
    for row in r["sound"]:
        out.extend(
            [
                f"**{md(row['layer'])}**",
                "",
                "- Reference: " + md(row["reference"]),
                "- Ours: " + md(row["ours"]),
                "- Role: " + md(row["role"]),
                gap(row),
                "",
            ]
        )
    table(
        "Toolbox",
        ["Role", "Use", "Route", "Check"],
        ((t["role"], t["use"], t["route"], t["check"]) for t in r["toolbox"]),
    )
    heading("Build order")
    out.extend(
        f"{i}. {md(b['step'])} ({md(b['role'])}): {md(b['makes'])} · Check: {md(b['check'])}"
        for i, b in enumerate(r["build"], 1)
    )
    table(
        "Beat sheet",
        ["Time", "Beat", "Action"],
        ((span(s), s["beat"], s["action"]) for s in d["beat_sheet"]),
    )
    table(
        "Materials",
        ["Beat", "What", "Count", "Role", "How"],
        (
            (m["beat"], m["what"], str(m["count"]), m["role"], m["how"])
            for m in d["materials"]
        ),
    )
    if d["verify"]:
        heading("Recipe check")
        for run in d["verify"]:
            out.extend(
                [
                    f"**{'Pass' if run['pass'] else 'Fail'}**: {md(run['recipe'])} against "
                    f"{md(run['measured']['title'])} ({md(run['measured']['folder'])})"
                    + (
                        ""
                        if run["current"]
                        else ", an earlier or other recipe than recipe.json"
                    ),
                    "",
                ]
            )
            if run.get("choices"):
                out.extend(["Choice rules, on the reference first:", ""])
                out.extend(
                    f"- LOOK {md(x['choice'])}: {md(x['detail'].removeprefix('to look at: '))}"
                    if x["pass"] is None
                    else f"- {verdict(x)} {md(x['choice'])} {x['kind']}: reference "
                    f"{md(y['detail'])}; here {md(x['detail'])}"
                    for x, y in zip(run["choices"], run["reference"])
                )
                out.extend(["", "The edit against its own plan:", ""])
            out.extend(
                f"- {'PASS' if c['pass'] else 'FAIL'} {md(c['claim'])}: {md(c['detail'])}"
                for c in run["claims"]
            )
            out.extend(["", md(run["scope"]), ""])
    if "mine" in d:
        m = d["mine"]
        heading("My version")
        if "revision" in d:
            out.extend([d["revision"], ""])
        tools = "local tools only" if m["tools"] == "local" else "cloud allowed"
        out.append(
            md(
                f"{m['subject']} · {tc(m['duration'])} · {tools} · Keep: {', '.join(m['keep']) or 'none'}"
            )
        )
        table(
            "My beats",
            ["Time", "Beat", "Action"],
            ((span(s), s["beat"], s["action"]) for s in m["beats"]),
        )
    if d["closer"]:
        heading("Closer looks")
        out.extend(
            f"- {span(c)}: {md(c['caption'])} ({md(c['src'])})" for c in d["closer"]
        )
    if d["rechecks"]:
        heading("Re-checks")
        out.extend(f"- {md(r['claim'])}: {md(r['note'])}" for r in d["rechecks"])
    heading("What I could not tell")
    out.extend("- " + md(u) for u in d["unknowns"])
    table(
        "Supported claims",
        ["ID", "Claim", "Kind", "Confidence", "Time", "Evidence"],
        (
            (
                c["id"],
                c["title"],
                c["kind"],
                c["confidence"],
                where(c),
                ", ".join(c["paths"]),
            )
            for c in d["citations"]
        ),
    )
    for title, key in [("Supported labels", "labels"), ("Audit", "audit")]:
        out.extend(
            ["", title + ": " + " · ".join(f"{k}: {v}" for k, v in d[key].items())]
        )
    return "\n".join(out) + "\n"


def build():
    root = parser().parse_args().folder
    data = snapshot(root)
    outputs = {"teardown.md": markdown(data), "index.html": page(data)}
    for name, body in outputs.items():
        # Never let the live preview reload a partial page.
        with NamedTemporaryFile("w", encoding="utf8", dir=root, delete=False) as file:
            file.write(body)
        Path(file.name).replace(root / name)
    registry = root / ".reav-files"
    if (
        not registry.exists()
        or "index.html" not in registry.read_text(encoding="utf8").splitlines()
    ):
        register(root, ["index.html"])
    emit({"files": list(outputs), "audit": data["audit"], "labels": data["labels"]})


if __name__ == "__main__":
    main(build)
