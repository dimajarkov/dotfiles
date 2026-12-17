# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Report what this computer can make a video with, before a recipe names tools.

Looks only on this computer: programs on PATH, free disk, memory, and which
provider key names are set. It never prints a key's value and never uses the
network, so it is safe to run before anyone has agreed to spend or upload.
"""

import os
import platform
import re
import shutil
import subprocess
from pathlib import Path

from core import Arguments, emit, main

# Programs by the role they can fill. A program may serve several roles: ffmpeg
# draws pictures and moves them with its filters and makes tones with its sources.
ROLES = {
    "scene": ["blender"],
    "stills": ["comfy", "magick", "ffmpeg"],
    "motion": ["blender", "comfy", "ffmpeg"],
    "voice": ["say", "espeak-ng", "espeak", "piper"],
    "music": ["sox", "fluidsynth", "ffmpeg"],
    "type": ["magick", "ffmpeg"],
    "edit": ["ffmpeg", "ffprobe"],
}
# Runners that serve downloaded models; what they can make depends on the model.
RUNNERS = ["ollama", "comfy"]
VERSIONED = {"blender": "--version", "ffmpeg": "-version"}
# ffmpeg sets type only with drawtext, which a build without libfreetype lacks
# (Homebrew's plain ffmpeg is one); the other roles use filters every build has.
NEEDS_FILTER = {("type", "ffmpeg"): "drawtext"}
KEYS = [
    "OPENAI_API_KEY",
    "GEMINI_API_KEY",
    "GOOGLE_API_KEY",
    "XAI_API_KEY",
    "REPLICATE_API_TOKEN",
    "FAL_KEY",
    "STABILITY_API_KEY",
    "ELEVENLABS_API_KEY",
    "RUNWAYML_API_SECRET",
    "LUMAAI_API_KEY",
    "HF_TOKEN",
]
OTHER_KEY = re.compile(r"[A-Z0-9_]+_(API_KEY|API_TOKEN|API_SECRET)")
# What a missing program would add, and what adding it takes. Shown so a plan that
# falls back to drawing in code says what it gives up, and what would close it.
ADD = {
    "blender": {
        "roles": ["scene", "motion"],
        "gives": "lit 3D sets, objects and camera moves, with depth of field and motion blur; drawing in code does not reach these",
        "takes": "a free download of a few hundred MB that runs unpacked from any folder, with no install; point REAV_BLENDER at it",
    },
    "piper": {
        "roles": ["voice"],
        "gives": "narration from a local speech model whose licence allows publishing",
        "takes": "a download of a model's weights, a few hundred MB; any local speech model under an open licence serves",
    },
}
# A route that is here but carries a condition the plan must respect.
CAUTIONS = {
    "say": "A voice that ships with the operating system is often licensed for personal use only; read its licence before publishing a video that uses it.",
}
# Blender is often installed as an app, not on PATH.
APPS = {"blender": ["/Applications/Blender.app/Contents/MacOS/Blender"]}


def find(name):
    if name == "blender" and os.environ.get("REAV_BLENDER"):
        path = Path(os.environ["REAV_BLENDER"])
        return str(path) if path.is_file() and os.access(path, os.X_OK) else None
    found = shutil.which(name)
    if found:
        return found
    for path in APPS.get(name, []):
        if os.access(path, os.X_OK):
            return path
    return None


def version(path, flag):
    try:
        out = subprocess.run(
            [path, flag],
            capture_output=True,
            text=True,
            timeout=30,
            check=False,
        ).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    lines = [line.strip() for line in out.splitlines() if line.strip()]
    return lines[0][:120] if lines else None


def has_filter(path, name):
    try:
        out = subprocess.run(
            [path, "-hide_banner", "-filters"],
            capture_output=True,
            text=True,
            timeout=30,
            check=False,
        ).stdout
    except (OSError, subprocess.SubprocessError):
        return False
    return any(line.split()[1:2] == [name] for line in out.splitlines())


def free_disk(folder):
    # The working folder may not exist yet; its nearest existing parent shares its disk.
    folder = folder.resolve()
    while not folder.exists():
        folder = folder.parent
    return round(shutil.disk_usage(folder).free / 2**30, 1)


def memory_gb():
    try:
        return round(
            os.sysconf("SC_PHYS_PAGES") * os.sysconf("SC_PAGE_SIZE") / 2**30, 1
        )
    except (ValueError, OSError, AttributeError):
        return None


def report():
    p = Arguments(allow_abbrev=False)
    p.add_argument(
        "--folder",
        type=Path,
        default=Path.cwd(),
        help="where renders and downloads would go, for free disk (default: here)",
    )
    a = p.parse_args()
    names = sorted({n for group in ROLES.values() for n in group} | set(RUNNERS))
    programs = {}
    for name in names:
        path = find(name)
        row = {"path": path}
        if path and name in VERSIONED:
            row["version"] = version(path, VERSIONED[name])
        programs[name] = row if path else None
    filters = {
        f: has_filter(programs[n]["path"], f)
        for (_, n), f in NEEDS_FILTER.items()
        if programs[n]
    }
    keys = {k: bool(os.environ.get(k)) for k in KEYS}
    other = sorted(
        k
        for k, v in os.environ.items()
        if v and OTHER_KEY.fullmatch(k) and k not in keys
    )
    emit(
        {
            "system": platform.system(),
            "machine": platform.machine(),
            "memory_gb": memory_gb(),
            "disk_free_gb": free_disk(a.folder),
            "programs": programs,
            "roles": {
                role: [
                    n
                    for n in group
                    if programs[n] and filters.get(NEEDS_FILTER.get((role, n)), True)
                ]
                for role, group in ROLES.items()
            },
            "ffmpeg_filters": filters,
            "runners": [n for n in RUNNERS if programs[n]],
            "add": [
                {"program": name} | row
                for name, row in ADD.items()
                if not programs[name]
            ],
            "cautions": [
                {"program": name, "caution": text}
                for name, text in CAUTIONS.items()
                if programs[name]
            ],
            "keys": keys,
            "other_keys": other,
            "note": "Key names only, never values. No network was used: a set key is not a working key, and a runner says nothing about which models it holds.",
        }
    )


if __name__ == "__main__":
    main(report)
