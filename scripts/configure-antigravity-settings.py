"""Ensure Antigravity CLI settings.json uses managed defaults and trusted workspaces."""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import tempfile


def configure(
    destination: Path,
    color_scheme: str,
    trusted_workspaces: list[str] | None = None,
) -> bool:
    if destination.exists() and not destination.is_file():
        raise ValueError(f"Settings destination is not a regular file: {destination}")

    data: dict[str, object]
    if destination.exists():
        raw = destination.read_text(encoding="utf-8")
        parsed = json.loads(raw) if raw.strip() else {}
        if not isinstance(parsed, dict):
            raise ValueError(f"Settings file must contain a JSON object: {destination}")
        data = parsed
    else:
        data = {}

    changed = not destination.exists()
    if data.get("colorScheme") != color_scheme:
        data["colorScheme"] = color_scheme
        changed = True

    if trusted_workspaces:
        existing = data.get("trustedWorkspaces")
        if existing is None:
            merged: list[str] = []
        elif isinstance(existing, list):
            merged = [item for item in existing if isinstance(item, str)]
        else:
            raise ValueError(
                f"Settings trustedWorkspaces must be a JSON array: {destination}"
            )
        for workspace in trusted_workspaces:
            if workspace and workspace not in merged:
                merged.append(workspace)
                changed = True
        if data.get("trustedWorkspaces") != merged:
            data["trustedWorkspaces"] = merged
            changed = True

    if not changed:
        return False

    content = json.dumps(data, indent=2) + "\n"

    destination.parent.mkdir(parents=True, exist_ok=True)
    descriptor, temporary = tempfile.mkstemp(
        prefix=f".{destination.name}.", dir=destination.parent
    )
    try:
        os.fchmod(descriptor, 0o600)
        with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
            stream.write(content)
        os.replace(temporary, destination)
    finally:
        Path(temporary).unlink(missing_ok=True)
    print(f"Configured Antigravity CLI settings: {destination}")
    return True


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--destination", required=True, type=Path)
    parser.add_argument("--color-scheme", default="adaptive")
    parser.add_argument(
        "--trust-workspace",
        action="append",
        default=[],
        help="Workspace root to ensure is present in trustedWorkspaces (repeatable).",
    )
    arguments = parser.parse_args()
    configure(
        arguments.destination,
        arguments.color_scheme,
        arguments.trust_workspace,
    )
