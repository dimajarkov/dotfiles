# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Doctor reports missing Node and npx instead of provisioning them, and stops
on a missing uv, naming its official installer or the full path of a uv the
installer left off PATH. Without that stop, an agent on a computer without uv
passed doctor and then failed on the first script with no way forward named.

Stand-in programs on a scratch PATH and HOME play node, npx and uv.
"""

import subprocess
import sys
import tempfile
from pathlib import Path

doctor = Path(__file__).resolve().parents[1] / "doctor.py"


def stand_in(folder, name, line):
    folder.mkdir(parents=True, exist_ok=True)
    path = folder / name
    path.write_text(f"#!/bin/sh\necho '{line}'\n")
    path.chmod(0o755)
    return path


def run(path, home, **env):
    return subprocess.run(
        [sys.executable, doctor],
        env={"PATH": str(path), "HOME": str(home), **env},
        check=False,
        capture_output=True,
        text=True,
    )


with tempfile.TemporaryDirectory() as scratch:
    scratch = Path(scratch)
    empty = scratch / "empty"
    empty.mkdir()
    home = scratch / "home"
    home.mkdir()

    result = run(empty, home)
    assert result.returncode != 0, result
    assert "Node 22+" in result.stderr and "npx" in result.stderr, result

    node = scratch / "node-bin"
    stand_in(node, "node", "v22.11.0")
    stand_in(node, "npx", "10.9.0")

    result = run(node, home)
    assert result.returncode == 1, result
    assert "uv, which is not installed" in result.stderr, result
    assert "curl -LsSf https://astral.sh/uv/install.sh | sh" in result.stderr, result
    assert "Ask the person" in result.stderr, result

    local_uv = stand_in(home / ".local" / "bin", "uv", "uv 0.11.2")
    result = run(node, home)
    assert result.returncode == 1, result
    assert f"uv is installed at {local_uv}" in result.stderr, result
    assert "astral.sh" not in result.stderr, result

    result = run(node, scratch / "elsewhere", UV=str(local_uv))
    assert result.returncode == 0, result

    on_path = scratch / "all-bin"
    stand_in(on_path, "node", "v22.11.0")
    stand_in(on_path, "npx", "10.9.0")
    stand_in(on_path, "uv", "uv 0.11.2")
    result = run(on_path, scratch / "elsewhere")
    assert result.returncode == 0, result
    assert result.stderr == "", result

print("runtime: doctor stops on missing Node, npx and uv, and names the way to uv")
