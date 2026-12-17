# /// script
# requires-python = ">=3.11"
# dependencies = ["yt-dlp>=2025.11.12"]
# ///
import glob
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
from fractions import Fraction
from pathlib import Path
from urllib.parse import urlsplit

import yt_dlp.version

from core import brief, emit, load, main, parser, register, run, save
from transcript import parse_subs


def download(url, d, a):
    cmd = [
        sys.executable,
        "-I",
        "-m",
        "yt_dlp",
        "--ignore-config",
        "--no-playlist",
        # --no-playlist alone still expands a collection with no video ID.
        "--playlist-items",
        "1:0",
        "--print",
        "playlist:collection:%(id)s",
        "--no-simulate",
        "--max-downloads",
        "1",
        "--ignore-errors",
        "--no-progress",
        "--no-cache-dir",
        "--retries",
        "0",
        "--fragment-retries",
        "0",
        "--extractor-retries",
        "0",
        "--abort-on-unavailable-fragments",
        "--match-filter",
        "!is_live",
        "--write-info-json",
        "--no-write-playlist-metafiles",
        "--write-subs",
        "--write-auto-subs",
        "--sub-langs",
        a.language,
        "--sub-format",
        "json3",
        "--js-runtimes",
        "node",
        "-o",
        str(d / "source.%(ext)s"),
        "--print",
        "after_move:filepath",
    ]
    if a.cookies:
        # yt-dlp writes its cookie jar at exit. Never modify the supplied file.
        jar = d / "cookies.txt"
        shutil.copyfile(a.cookies, jar)
        cmd.extend(["--cookies", str(jar)])
    for attempt in range(2):
        proc = subprocess.run([*cmd, "--", url], check=False, capture_output=True)
        lines = proc.stdout.decode().splitlines()
        if any(line.startswith("collection:") for line in lines):
            raise ValueError("Choose one video, not a playlist")
        if len(lines) == 1 and Path(lines[0]).is_file():
            return Path(lines[0]), load(d / "source.info.json")
    raise ValueError(
        "The platform did not deliver one playable video after one retry. Access may be restricted or the link unavailable. Try a local file; only supply your own cookie file if you explicitly choose to."
    )


def captions(d, info):
    rows = []
    uploaded = info.get("subtitles") or {}
    for f in sorted(d.glob("source.*.json3")):
        # yt-dlp prefers the uploader's track when a language has both kinds.
        kind = "uploader" if f.name[7:-6] in uploaded else "automatic"
        for e in load(f).get("events", []):
            start = e.get("tStartMs", 0)
            parts = e.get("segs", [])
            text = "".join(s.get("utf8", "") for s in parts).strip()
            if text:
                words = (
                    [
                        {
                            "time": (start + s.get("tOffsetMs", 0)) / 1000,
                            "text": s["utf8"],
                        }
                        for s in parts
                        if s.get("utf8", "").strip()
                    ]
                    if any("tOffsetMs" in s for s in parts)
                    else []
                )
                rows.append(
                    {
                        "start": start / 1000,
                        "end": (start + e.get("dDurationMs", 0)) / 1000,
                        "text": text,
                        "words": words,
                        "track": f.name,
                        "kind": kind,
                    }
                )
    return rows


def sidecars(src):
    """Subtitle files beside a local video: VIDEO.srt, VIDEO.en.vtt and the like."""
    rows = []
    for f in sorted(src.parent.glob(glob.escape(src.stem) + ".*")):
        if f.suffix.lower() in (".srt", ".vtt") and f.is_file() and not f.is_symlink():
            rows += parse_subs(
                f.read_text(encoding="utf8", errors="replace"), f.name, "sidecar"
            )
    return rows


def fetch():
    p = parser()
    p.add_argument("source")
    # A named uploader track has its own code, such as en-nP7-2PuUl7o; en-en-...
    # is the platform's machine translation of it and adds nothing.
    p.add_argument("--language", default="en,en-orig,.*-orig,en-(?!en-).+")
    p.add_argument("--cookies", type=Path)
    a = p.parse_args()
    out = a.folder.absolute()
    if out.exists():
        raise ValueError("Choose a new folder; never overwrite evidence")
    out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out.parent) as temp:
        d = Path(temp)
        info = {}
        src = Path(a.source)
        if urlsplit(a.source).scheme in ("https", "http"):
            if urlsplit(a.source).username is not None:
                raise ValueError("Use a public URL without credentials")
            src, info = download(a.source, d, a)
        if not src.is_file():
            raise ValueError("Expected a local video or HTTP(S) link")
        data = json.loads(
            run(
                [
                    "ffprobe",
                    "-v",
                    "error",
                    "-protocol_whitelist",
                    "file,pipe",
                    "-format_whitelist",
                    "mov,matroska,avi,flv,ogg,mpeg,mpegts,asf,webm,mxf,dv,h264,hevc",
                    "-show_streams",
                    "-show_format",
                    "-show_chapters",
                    "-of",
                    "json",
                    str(src.absolute()),
                ]
            )
        )
        video = next(
            (
                s
                for s in data["streams"]
                if s["codec_type"] == "video"
                and not s.get("disposition", {}).get("attached_pic")
            ),
            None,
        )
        if not video or data["format"]["format_name"] in (
            "hls",
            "concat",
            "dash",
            "image2",
        ):
            raise ValueError("Expected a self-contained video file")
        w, h = video["width"], video["height"]
        sar = video.get("sample_aspect_ratio")
        aspect = Fraction(w, h) * (
            Fraction(sar.replace(":", "/"))
            if sar and sar not in ("N/A", "0:1", "0:0")
            else 1
        )
        if any(x.get("rotation", 0) % 180 for x in video.get("side_data_list", [])):
            w, h = h, w
            aspect = 1 / aspect
        duration = float(data["format"]["duration"])
        fps = float(
            Fraction(
                video["avg_frame_rate"]
                if video["avg_frame_rate"] != "0/0"
                else video["r_frame_rate"]
            )
        )
        if duration <= 0 or fps <= 0:
            raise ValueError("Missing duration or frame rate")
        root = d / "result"
        root.mkdir(mode=0o700)
        for name in ["media", "measures", "frames", "sheets"]:
            (root / name).mkdir()
        ext = src.suffix.lower()
        media = "media/video" + (ext if ext[1:].isalnum() else ".bin")
        shutil.copyfile(src, root / media)
        with (root / media).open("rb") as file:
            digest = hashlib.file_digest(file, "sha256").hexdigest()
        tags = data["format"].get("tags", {})
        facts = {
            "title": info.get("title") or tags.get("title") or src.name,
            "credit": info.get("uploader") or tags.get("artist"),
            "license": info.get("license") or tags.get("license"),
            "duration": duration,
            "fps": fps,
            "width": w,
            "height": h,
            "aspect": f"{aspect.numerator}:{aspect.denominator}",
            "media": media,
            "video_index": video["index"],
            "audio": any(s["codec_type"] == "audio" for s in data["streams"]),
        }
        chapters = info.get("chapters") or data["chapters"]
        subs = captions(d, info) if info else sidecars(src)
        source = (
            urlsplit(a.source)._replace(query="", fragment="").geturl()
            if info
            else src.name
        )
        if info.get("extractor") == "youtube":
            source = "https://www.youtube.com/watch?v=" + info["id"]
        manifest = {
            "schema": "reav/1",
            "id": digest[:16],
            "sha256": digest,
            "source": source,
            "facts": facts,
            "versions": {
                "yt-dlp": yt_dlp.version.__version__,
                "ffmpeg": run(["ffmpeg", "-version"]).decode().splitlines()[0],
                "python": sys.version.split()[0],
            },
        }
        save(root / "manifest.json", manifest)
        save(root / "measures/captions.json", subs)
        save(
            root / "measures/chapters.json",
            [
                {
                    "start": float(c["start_time"]),
                    "end": float(c["end_time"]),
                    "title": c.get("title") or c.get("tags", {}).get("title"),
                }
                for c in chapters
            ],
        )
        save(root / "board.json", {})
        for name in ["claims.jsonl", "teardown.md"]:
            (root / name).touch()
        register(
            root,
            [
                "manifest.json",
                "measures/captions.json",
                "measures/chapters.json",
                "claims.jsonl",
                "teardown.md",
                "board.json",
                media,
            ],
        )
        root.rename(out)
        emit(
            {
                "facts": brief(facts),
                "chapters": len(chapters),
                "captions": len(subs),
                "timed_segments": sum(bool(s["words"]) for s in subs),
                "manifest": "manifest.json",
            }
        )


main(fetch)
