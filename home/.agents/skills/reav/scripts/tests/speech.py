# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Speech arrives without asking, from the first source a video offers.

Pass the Agent 327 link (or an authorized local copy) from agent-327-cuts.json.
The test cuts a 22 s excerpt with dialogue (0:40 to 1:02) and measures it
three ways, as a local file:

- with a subtitle file beside it: the transcript comes from that file;
- with the same subtitles as a track inside the file: from the track;
- with neither, no whisper.cpp and an empty model cache: no speech, each
  source tried is named, and nothing was downloaded.

The subtitle text is the uploader's own captions for those seconds, taken
from the platform at fetch time. With --recogniser, also measure the bare
excerpt with this computer's own model cache: Whisper tiny must already be
cached there, and the transcript must hold recognised words.
"""

import argparse
import json
import os
import subprocess
import tempfile
from pathlib import Path

scripts = Path(__file__).resolve().parents[1]
START, END = 40.0, 62.0


def call(script, root, *args, env=None):
    raw = subprocess.check_output(
        ["uv", "run", scripts / (script + ".py"), root, *args], env=env
    )
    return json.loads(raw)


def srt_time(t):
    ms = round(t * 1000)
    return f"{ms // 3600000:02}:{ms // 60000 % 60:02}:{ms // 1000 % 60:02},{ms % 1000:03}"


def transcript(root):
    return json.loads((root / "measures/transcript.json").read_text())


p = argparse.ArgumentParser(allow_abbrev=False)
p.add_argument("source")
p.add_argument("--recogniser", action="store_true")
args = p.parse_args()
with tempfile.TemporaryDirectory() as temp:
    temp = Path(temp)
    film = temp / "film"
    call("fetch", film, args.source)
    rows = json.loads((film / "measures/captions.json").read_text())
    uploader = [
        r
        for r in rows
        if r.get("kind") in ("uploader", "sidecar")
        and START <= r["start"]
        and r["end"] <= END
    ]
    assert len(uploader) >= 3, "Expected the uploader's captions for 0:40 to 1:02"
    cues = [
        (r["start"] - START, r["end"] - START, " ".join(r["text"].split()))
        for r in uploader
    ]
    media = next((film / "media").iterdir())
    clips = temp / "clips"
    clips.mkdir()
    bare = clips / "bare.mp4"
    subprocess.run(
        ["ffmpeg", "-v", "error", "-ss", str(START), "-i", media, "-t", str(END - START),
         "-map", "0:v:0", "-map", "0:a:0", "-vf", "scale=640:-2", "-c:v", "libx264",
         "-crf", "23", "-c:a", "aac", bare],
        check=True,
    )
    side = clips / "side"
    side.mkdir()
    (side / "excerpt.mp4").write_bytes(bare.read_bytes())
    srt = side / "excerpt.en.srt"
    srt.write_text(
        "\n".join(
            f"{i}\n{srt_time(a)} --> {srt_time(b)}\n{text}\n"
            for i, (a, b, text) in enumerate(cues, 1)
        ),
        encoding="utf8",
    )
    inside = clips / "inside.mp4"
    subprocess.run(
        ["ffmpeg", "-v", "error", "-i", bare, "-i", srt, "-map", "0", "-map", "1",
         "-c", "copy", "-c:s", "mov_text", inside],
        check=True,
    )
    texts = [text for _, _, text in cues]

    # 1. A subtitle file beside a local video.
    root = temp / "side"
    fetched = call("fetch", root, side / "excerpt.mp4")
    assert fetched["captions"] == len(cues), fetched
    measured = call("measure", root)
    tr = transcript(root)
    assert tr["method"] == "sidecar subtitles", tr["method"]
    assert tr["wording_track"] == "excerpt.en.srt"
    assert [s["text"] for s in tr["segments"]] == texts
    assert measured["speech"]["method"] == "sidecar subtitles"
    summary = (root / "summary.md").read_text()
    assert "- Method: sidecar subtitles (wording from excerpt.en.srt)" in summary

    # 2. The same subtitles as a track inside the file, with nothing beside it.
    root = temp / "inside"
    call("fetch", root, inside)
    call("measure", root)
    tr = transcript(root)
    assert tr["method"] == "embedded subtitles", tr
    assert [s["text"] for s in tr["segments"]] == texts
    assert tr["tried"] == ["captions: none from the platform or beside the file"]
    captions = json.loads((root / "measures/captions.json").read_text())
    assert [c["kind"] for c in captions] == ["embedded"] * len(cues)

    # 3. Neither, and no recogniser on this computer: nothing is downloaded.
    empty = temp / "empty-cache"
    empty.mkdir()
    bin_dir = temp / "bin"
    bin_dir.mkdir()
    for tool in ("ffmpeg", "ffprobe", "uv"):
        found = subprocess.check_output(["which", tool], text=True).strip()
        (bin_dir / tool).symlink_to(found)
    env = {
        **os.environ,
        "PATH": str(bin_dir),
        "HF_HOME": str(empty),
        "REAV_WHISPER_MODEL": "",
    }
    root = temp / "bare"
    call("fetch", root, bare, env=env)
    measured = call("measure", root, env=env)
    tr = transcript(root)
    assert tr["method"] == "none" and not tr["words"], tr
    assert tr["tried"] == [
        "captions: none from the platform or beside the file",
        "embedded subtitle: none in file",
        "whisper.cpp: not installed",
        "faster-whisper: package or Whisper tiny weights not already on this computer",
    ], tr["tried"]
    assert not any(empty.iterdir()), "A model was downloaded"
    assert "extra.py speech --allow-download" in (root / "summary.md").read_text()

    # 4. Optional: the bare excerpt with this computer's own cache.
    if args.recogniser:
        root = temp / "heard"
        call("fetch", root, bare)
        call("measure", root)
        tr = transcript(root)
        assert tr["method"] == "faster-whisper", tr
        assert tr["words"] and tr["word_ends"] == "recognised"
        assert (root / "measures/speech.json").is_file()
        print("recognised:", " ".join(w["text"] for w in tr["words"])[:200])
    print("Speech passed")
