import argparse
import json
import math
import subprocess
import sys
from pathlib import Path


def brief(facts):
    return {
        k: v[:256] + "… [full text in manifest.json]"
        if isinstance(v, str) and len(v) > 256
        else v
        for k, v in facts.items()
    }


def emit(value):
    raw = json.dumps(value, ensure_ascii=False, allow_nan=False).encode()
    if len(raw) > 32767:
        raw = b'{"limit":"Over 32 KiB; use a shorter range or read the named command output files in the evidence folder."}'
    sys.stdout.buffer.write(raw + b"\n")


def main(fn):
    try:
        fn()
    except subprocess.CalledProcessError as exc:
        sys.exit(
            f"{exc.cmd[0]} failed. Check the media format, range and available disk space."
        )
    except (
        ValueError,
        OSError,
        KeyError,
        TypeError,
        IndexError,
        ArithmeticError,
        AttributeError,
    ) as exc:
        sys.exit(str(exc)[:2000])


def load(path):
    return json.loads(path.read_text(encoding="utf8"))


def save(path, data):
    path.write_text(
        json.dumps(data, allow_nan=False, ensure_ascii=False) + "\n", encoding="utf8"
    )


class Arguments(argparse.ArgumentParser):
    def error(self, message):
        super().error(message[:2000])


def parser():
    p = Arguments(allow_abbrev=False)
    p.add_argument("folder", type=Path)
    return p


def open_folder(folder):
    if folder.is_symlink() or any(x.is_symlink() for x in folder.rglob("*")):
        raise ValueError("Expected an evidence directory without links")
    m = load(folder / "manifest.json")
    if not isinstance(m, dict) or m.get("schema") != "reav/1":
        raise ValueError("Not a reav evidence folder")
    facts = m.get("facts")
    media = facts.get("media") if isinstance(facts, dict) else None
    if not isinstance(media, str) or "\0" in media or Path(media).parent != Path("media"):
        raise ValueError("facts.media: expected a relative path under media/")
    return m


def current(root):
    """Stop on a folder whose shot list predates per-boundary kinds and passes."""
    edits = root / "measures/edits.json"
    if edits.exists() and "boundaries" not in load(edits):
        raise ValueError(
            "This folder was measured by an earlier reav without shot boundaries. Measure the video again in a new evidence folder."
        )


def interval(a, b, d):
    if not (0 <= a < b <= d and math.isfinite(d)):
        raise ValueError(f"Expected 0 <= start < end <= {d} seconds")


def ff(media, *args, start=None, end=None):
    seek = [] if start is None else ["-ss", str(start), "-copyts", "-start_at_zero"]
    if end is not None:
        seek.extend(["-t", str(end - start)])
    return [
        "ffmpeg",
        "-nostdin",
        "-hide_banner",
        "-v",
        "error",
        "-protocol_whitelist",
        "file,pipe",
        "-format_whitelist",
        "mov,matroska,avi,flv,ogg,mpeg,mpegts,asf,webm,mxf,dv,h264,hevc",
        *seek,
        "-i",
        str(media.absolute()),
        *args,
    ]


def run(cmd):
    return subprocess.run(cmd, capture_output=True, check=True).stdout


def register(root, paths):
    # Only record outputs actually written by this skill, never a directory scan.
    with (root / ".reav-files").open("a", encoding="utf8") as f:
        for path in paths:
            f.write(path + "\n")


def save_measure(path, data):
    save(path, data)
    register(path.parent.parent, [f"measures/{path.name}"])
