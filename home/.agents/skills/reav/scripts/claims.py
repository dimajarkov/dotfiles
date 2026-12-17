# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
import json
import os
import re
import sys

from core import emit, interval, main, open_folder, parser


def check(c, root, duration):
    if len(json.dumps(c, ensure_ascii=False).encode()) > 32767:
        raise ValueError("Split this claim into smaller claims under 32 KiB")
    if not re.fullmatch("[A-Za-z][A-Za-z0-9_-]*", c["id"]):
        raise ValueError("Invalid id")
    if c["kind"] not in ("measured", "seen", "inferred", "unknown"):
        raise ValueError("Invalid kind")
    if c["confidence"] not in ("low", "medium", "high"):
        raise ValueError("Invalid confidence")
    if c.get("audit") not in (None, "supported", "contradicted", "not shown"):
        raise ValueError("Invalid audit")
    for k in ("title", "why", "evidence", "lens"):
        if not isinstance(c[k], str) or not c[k].strip():
            raise ValueError("Expected text: " + k)
    for k in ("spans", "paths", "frames"):
        if not isinstance(c[k], list) or (not c[k] and k != "frames"):
            raise ValueError("Expected list: " + k)
    for span in c["spans"]:
        if (
            not isinstance(span, list)
            or len(span) != 2
            or any(type(n) not in (int, float) for n in span)
        ):
            raise ValueError("Expected numeric [start,end]")
        interval(*span, duration)
    for t in c["frames"]:
        if type(t) not in (float, int) or not any(x <= t < y for x, y in c["spans"]):
            raise ValueError("Frame outside cited spans")
    for i, name in enumerate(c["paths"]):
        if not isinstance(name, str) or not name or "\0" in name:
            raise ValueError(f"paths[{i}]: expected a relative evidence path")
        file = root / name
        if c["kind"] == "measured" and file == root / "measures/listen-youtube.json":
            raise ValueError("Hosted observations are never measured")
        if c["kind"] != "inferred" and file == root / "measures/motion.json":
            raise ValueError("Camera motion is inferred, never measured")
        if (
            not file.is_file()
            or not file.resolve().is_relative_to(root.resolve())
            or name.split("/")[0] not in ("sheets", "frames", "measures")
            or ".." in name.split("/")
        ):
            raise ValueError(f"paths[{i}]: invalid evidence path")


def read_ledger(file, root, duration):
    file.seek(0)
    text = file.read()
    items = [json.loads(line) for line in text.split("\n") if line.strip()]
    ids = set()
    for c in items:
        check(c, root, duration)
        if c["id"] in ids:
            raise ValueError("Duplicate id")
        ids.add(c["id"])
    return items, ids, "\n" if text and not text.endswith("\n") else ""


def append_claims(root, duration, prepare):
    # Keep both writers serialized through the transfer so a second listener
    # cannot pay twice. Closing the descriptor releases the lock even on error.
    with (root / "claims.jsonl").open("r+", encoding="utf8") as file:
        if os.name == "nt":
            import msvcrt

            msvcrt.locking(file.fileno(), msvcrt.LK_NBLCK, 1)
        else:
            import fcntl

            fcntl.flock(file, fcntl.LOCK_EX)
        items, ids, prefix = read_ledger(file, root, duration)
        added = prepare(items, ids.copy())
        for c in added:
            try:
                check(c, root, duration)
            except KeyError as e:
                # A batch is written whole or not at all; name the row that stopped it.
                raise ValueError(f"{c.get('id', '?')}: missing field {e}") from None
            except ValueError as e:
                raise ValueError(f"{c.get('id', '?')}: {e}") from None
            if c["id"] in ids:
                raise ValueError("Duplicate id")
            ids.add(c["id"])
        if added:
            offset = file.seek(0, os.SEEK_END)
            try:
                file.write(
                    prefix
                    + "".join(json.dumps(c, allow_nan=False) + "\n" for c in added)
                )
                file.flush()
            except OSError:
                os.ftruncate(file.fileno(), offset)
                raise
        return items + added


VERDICTS = ("supported", "contradicted", "not shown")


def read_rows(text):
    """One claim object, a JSON array of them, or one object per line."""
    text = text.strip()
    try:
        data = json.loads(text)
    except json.JSONDecodeError:
        data = [json.loads(line) for line in text.split("\n") if line.strip()]
    rows = data if isinstance(data, list) else [data]
    if not rows or not all(isinstance(c, dict) for c in rows):
        raise ValueError("Expected one or more claim objects")
    return rows


def set_verdict(root, duration, cid, verdict):
    """Record one audit verdict in place; every other row stays byte for byte."""
    with (root / "claims.jsonl").open("r+", encoding="utf8") as file:
        if os.name == "nt":
            import msvcrt

            msvcrt.locking(file.fileno(), msvcrt.LK_NBLCK, 1)
        else:
            import fcntl

            fcntl.flock(file, fcntl.LOCK_EX)
        items, ids, _ = read_ledger(file, root, duration)
        if cid not in ids:
            raise ValueError("Unknown claim id")
        for c in items:
            if c["id"] == cid:
                c["audit"] = verdict
        file.seek(0)
        file.truncate()
        file.write("".join(json.dumps(c, allow_nan=False) + "\n" for c in items))
        file.flush()
    return {"id": cid, "audit": verdict}


def claims():
    p = parser()
    p.add_argument("action", choices=["add", "check", "list", "get", "verdict", "audit"])
    p.add_argument("id", nargs="?")
    p.add_argument("verdict", nargs="?", choices=VERDICTS)
    args = p.parse_args()
    if (args.action in ("get", "verdict")) != (args.id is not None):
        p.error("Supply one id for get and verdict only")
    if (args.action == "verdict") != (args.verdict is not None):
        p.error("Supply a verdict for verdict only: " + ", ".join(VERDICTS))
    root = args.folder
    manifest = open_folder(root)
    duration = manifest["facts"]["duration"]
    if args.action == "audit":
        # Reuse the studio's verdict counts and withdrawal rules without publishing.
        from board import content

        board = content(root, duration, manifest["sheets"])
        selected = {c["id"] for c in board["claims"] + board["findings"]}
        for c in board["citations"]:
            if c["kind"] == "unknown":
                if c["id"] in selected:
                    raise ValueError(f"Move {c['id']} to unknowns")
            elif c["id"] not in selected:
                raise ValueError(f"Missing supported finding: {c['id']}")
        return emit({"labels": board["labels"], "verdicts": board["audit"]})
    if args.action == "add":
        added = read_rows(sys.stdin.read())
        items = append_claims(root, duration, lambda items, ids: added)
        return emit({"added": [c["id"] for c in added], "count": len(items)})
    if args.action == "verdict":
        return emit(set_verdict(root, duration, args.id, args.verdict))
    else:
        with (root / "claims.jsonl").open(encoding="utf8") as file:
            items, ids, _ = read_ledger(file, root, duration)
    if args.action == "get":
        if args.id not in ids:
            raise ValueError("Unknown claim id")
        return emit(next(c for c in items if c["id"] == args.id))
    emit(
        items
        if args.action == "list"
        else {"count": len(items), "path": "claims.jsonl"}
    )


if __name__ == "__main__":
    main(claims)
