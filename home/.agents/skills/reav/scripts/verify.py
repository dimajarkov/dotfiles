# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Check a measured evidence folder against the recipe in the reference's folder.

The recipe's choice rules run on the reference first: a rule that fails there
does not describe the reference, so the recipe is in error and nothing is kept.
Then the rules run on the measured folder, with spans from the recipe's beat
sheet, and the declared claims after them. Prints pass or fail per rule and
claim, keeps the result in the reference's verify.json for the studio and
teardown, and exits 1 when any measured rule or claim fails. A look rule is
listed to look at and never counts as a pass.
"""

import sys
from pathlib import Path

from core import Arguments, emit, load, main, open_folder, register, save
from recipe import SCOPE, as_planned, check, choice_rules, load_recipe, profile


def verify():
    p = Arguments(allow_abbrev=False)
    p.add_argument("folder", type=Path, help="the reference's evidence folder")
    p.add_argument("measured", type=Path, help="the measured animatic or your own cut")
    p.add_argument(
        "--recipe", type=Path, help="default: recipe.json in the reference's folder"
    )
    p.add_argument(
        "--made",
        action="store_true",
        help="the measured folder is the made video, not the animatic",
    )
    a = p.parse_args()
    root = a.folder
    open_folder(root)
    own = root / "recipe.json"
    path = a.recipe or own
    r = load_recipe(path)
    rules = r["_rules"]
    board = root / "board.json"
    if rules and board.is_file():
        carry = load(board).get("recipe")
        carry = carry.get("carry") if isinstance(carry, dict) else None
        if isinstance(carry, list):
            ids = {row.get("choice") for row in carry if isinstance(row, dict)}
            stray = [x["choice"] for x in rules if x["choice"] not in ids]
            if stray:
                raise ValueError(
                    f"rules: {stray[0]} has no carry row in board.json; "
                    "tie each rule to a ranked choice's carry row by its ID"
                )
            bare = sorted(ids - {x["choice"] for x in rules})
            if bare:
                raise ValueError(
                    f"rules: the carry row {bare[0]} has no rule; give every carry "
                    "row's check a rule, a look rule when no measurement fits"
                )
    reference = []
    if rules:
        ref = profile(root)
        late = [
            n
            for n, (_, z) in r["_reference_spans"].items()
            if z > ref["duration_s"] + 0.05
        ]
        if late:
            raise ValueError(
                f"reference_spans.{late[0]}: ends after the reference's {ref['duration_s']:g} s"
            )
        reference = choice_rules(rules, r["_reference_spans"], ref)
        wrong = [x for x in reference if x["pass"] is False]
        if wrong:
            raise ValueError(
                "the recipe's rules do not describe the reference, so nothing was checked: "
                + "; ".join(f"{x['choice']} ({x['kind']}) {x['detail']}" for x in wrong)
                + ". Fix the rule or its reference_spans, never the reference."
            )
    got = profile(a.measured)
    choices = choice_rules(rules, r["_plan_spans"], as_planned(r, got))
    claims = check(r, got)
    ok = all(c["pass"] for c in claims) and all(x["pass"] is not False for x in choices)
    run = {
        "recipe": path.name,
        "recipe_sha256": r["_sha256"],
        "measured": {
            "id": got["id"],
            "title": got["title"],
            "folder": a.measured.name,
            "role": "made" if a.made else "animatic",
        },
        "pass": ok,
        "reference": reference,
        "choices": choices,
        "claims": claims,
        "scope": SCOPE,
    }
    kept = root / "verify.json"
    runs = load(kept)["runs"] if kept.exists() else []
    # One run per recipe, measured video and role: a check again replaces it.
    key = (run["recipe_sha256"], got["id"], run["measured"]["role"])
    runs = [
        x
        for x in runs
        if (
            x["recipe_sha256"],
            x["measured"]["id"],
            x["measured"].get("role", "animatic"),
        )
        != key
    ]
    save(kept, {"runs": [run, *runs][:12]})
    names = (root / ".reav-files").read_text(encoding="utf8").splitlines()
    fresh = [
        n
        for n in ["verify.json", "recipe.json"]
        if n not in names and (root / n).is_file()
    ]
    if fresh:
        register(root, fresh)
    emit({k: v for k, v in run.items() if k != "recipe_sha256"})
    if not ok:
        sys.exit(1)


if __name__ == "__main__":
    main(verify)
