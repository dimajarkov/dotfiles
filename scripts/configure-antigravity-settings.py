"""Ensure Antigravity CLI settings.json uses the managed default color scheme."""

import argparse
import json
import os
from pathlib import Path
import tempfile


def configure(destination: Path, color_scheme: str) -> bool:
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

    if data.get("colorScheme") == color_scheme and destination.exists():
        return False

    data["colorScheme"] = color_scheme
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
    print(f"Configured Antigravity CLI colorScheme: {color_scheme}")
    return True


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--destination", required=True, type=Path)
    parser.add_argument("--color-scheme", default="adaptive")
    arguments = parser.parse_args()
    configure(arguments.destination, arguments.color_scheme)
