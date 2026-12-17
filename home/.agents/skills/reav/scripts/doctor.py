# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
# Runs under a system python3 too (3.9 on stock macOS), so the agent can learn
# how to get uv before uv exists: keep this file free of 3.10+ syntax.
import os
import shutil
import subprocess
import sys
from pathlib import Path

from core import emit

WINDOWS = sys.platform == "win32"
INSTALL = (
    'powershell -ExecutionPolicy ByPass -c "irm https://astral.sh/uv/install.ps1 | iex"'
    if WINDOWS
    else "curl -LsSf https://astral.sh/uv/install.sh | sh"
)


def installed_uv():
    """uv on PATH, the uv running this script, or uv where its installer puts it.

    The installer writes to UV_INSTALL_DIR, else XDG_BIN_HOME, else
    XDG_DATA_HOME/../bin, else ~/.local/bin, and only a new shell sees that
    folder on PATH; older installers used ~/.cargo/bin.
    """
    found = shutil.which("uv")
    if found:
        return found, True
    # uv run exports its own path as UV, so a full-path uv still passes.
    own = os.environ.get("UV")
    if own and os.path.isfile(own):
        return own, True
    name = "uv.exe" if WINDOWS else "uv"
    folders = [os.environ.get("UV_INSTALL_DIR"), os.environ.get("XDG_BIN_HOME")]
    if os.environ.get("XDG_DATA_HOME"):
        folders.append(str(Path(os.environ["XDG_DATA_HOME"]).parent / "bin"))
    folders += [str(Path.home() / ".local" / "bin"), str(Path.home() / ".cargo" / "bin")]
    for folder in folders:
        if folder and os.access(Path(folder) / name, os.X_OK):
            return str(Path(folder) / name), False
    return None, False


paths = {k: shutil.which(k) for k in ["uv", "ffmpeg", "ffprobe", "npx", "node"]}
uv, uv_on_path = installed_uv()
if uv_on_path:
    paths["uv"] = uv
emit(
    {
        "paths": paths,
        "missing": [k for k, v in paths.items() if not v],
        "note": "Node 22+ with npx and uv required; ffmpeg and ffprobe for media.",
    }
)

required = ("node", "npx")
missing = [tool for tool in required if not paths[tool]]
if missing:
    sys.exit(f"reav requires Node 22+ and npx. Missing: {', '.join(missing)}.")

for tool in required:
    try:
        version = subprocess.check_output(
            [paths[tool], "--version"], stderr=subprocess.DEVNULL, timeout=5
        ).strip()
    except (OSError, subprocess.SubprocessError):
        sys.exit(f"Cannot run {tool} --version. reav requires Node 22+ and npx.")
    if tool == "node":
        major = version.removeprefix(b"v").split(b".", 1)[0]
        if not major.isdigit() or int(major) < 22:
            sys.exit("reav requires Node 22 or newer on PATH.")

if uv and not uv_on_path:
    sys.exit(
        f"uv is installed at {uv} but this shell's PATH does not include it. "
        f'Run reav\'s scripts with that full path, such as "{uv}" run doctor.py.'
    )
if not uv:
    sys.exit(
        "reav runs its scripts through uv, which is not installed. "
        "Ask the person before installing it. uv's official installer for this "
        f"computer is: {INSTALL}\n"
        "Then run uv by the full path the installer prints until a new shell "
        "finds it on PATH."
    )
