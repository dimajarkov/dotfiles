"""Speech without asking: captions, then a subtitle track, then a recogniser already on this computer.

Ported from the vre 1.1.0 helper (parse_subs, transcript_stage,
sentence_spans). Nothing here downloads a model: the faster-whisper path runs
uv and Hugging Face offline, so it only succeeds when the package and the
weights are already cached.
"""

import html
import json
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

from core import ff, run

SENTENCE_END = re.compile(r"[.?!…][\"'”’)\]]*$")
SOUND_TAG = re.compile(r"[\[(].*[\])]")
TAG = re.compile(r"<(\d\d:\d\d:\d\d[.,]\d+)>")
PACKAGE = "faster-whisper==1.2.1"
LIMITS = {
    "uploader": "Captions the uploader supplied: wording is usually edited, times are per caption, not per word.",
    "automatic": "Automatic platform captions: word times are approximate and words can be wrong; punctuation is often missing.",
    "sidecar": "A subtitle file beside the local video: times are per caption and the wording is whoever made the file.",
    "embedded": "The video's own first text subtitle track: times are per caption; it may be a translation or describe sounds.",
    "whisper.cpp": "Local whisper.cpp recognition: estimated words and times; music, silence and overlapping speech can fool it.",
    "faster-whisper": "Local Whisper tiny recognition: estimated words and times; music, silence and overlapping speech can fool it.",
}


def seconds(s):
    v = 0.0
    for p in s.strip().replace(",", ".").split(":"):
        v = v * 60 + float(p)
    return v


def clean(t):
    t = html.unescape(re.sub(r"<[^>]+>", "", t))
    t = re.sub(r"[\u200b-\u200f\u2060\ufeff]", "", t).replace(">>", " ")
    return re.sub(r"\s+", " ", t).strip()


def parse_subs(raw, track, kind):
    """WebVTT or SRT text -> caption rows in captions.json's shape.

    Rolling captions (each cue repeats the last line and adds one, as YouTube's
    VTT does) keep only each cue's new line, so words are not counted twice.
    """
    raw = raw.replace("\r\n", "\n").replace("\r", "\n")
    cues, cur = [], None
    for line in raw.split("\n"):
        if "-->" in line:
            if cur is not None:
                while cur and re.fullmatch(r"\s*\d+\s*", cur[-1]):
                    cur.pop()  # the SRT index of the next cue
                cues.append(cur)
            cur = [line]
        elif cur is not None:
            cur.append(line)
    if cur is not None:
        cues.append(cur)
    parsed = []
    for lines in cues:
        m = re.match(r"\s*([\d:.,]+)\s*-->\s*([\d:.,]+)", lines[0])
        body = [x for x in lines[1:] if x.strip()]
        if m and body:
            parsed.append((seconds(m.group(1)), seconds(m.group(2)), body))
    rolling = any(TAG.search(x) for _, _, body in parsed for x in body)
    rows, prev = [], None
    for a, b, body in parsed:
        if rolling:
            if b - a < 0.05:
                continue
            body = body[-1:]
        text = clean(" ".join(body))
        if not text or b - a < 0.02 or text == prev:
            continue
        prev = text
        words = []
        if rolling:
            t = a
            for tok in TAG.split(body[0]):
                if re.fullmatch(r"\d\d:\d\d:\d\d[.,]\d+", tok):
                    t = seconds(tok)
                    continue
                words += [{"time": round(t, 3), "text": w} for w in clean(tok).split()]
        rows.append(
            {
                "start": round(a, 3),
                "end": round(b, 3),
                "text": text,
                "words": words,
                "track": track,
                "kind": kind,
            }
        )
    return rows


def tracks(captions):
    out = {}
    for r in captions:
        t = out.setdefault(
            r["track"],
            {"track": r["track"], "kind": r.get("kind", "automatic"), "rows": []},
        )
        t["rows"].append(r)
    for t in out.values():
        t["timed"] = any(r["words"] for r in t["rows"])
        t["punctuated"] = any(SENTENCE_END.search(r["text"]) for r in t["rows"])
    return list(out.values())


def words_of(rows, duration):
    """Word rows with estimated ends: the next word's start, at most 1 s later."""
    ws = [
        {"start": w["time"], "text": w["text"].strip()}
        for r in rows
        for w in r["words"]
        if w["text"].strip()
        and not SOUND_TAG.fullmatch(w["text"].strip())
        and re.search(r"\w", w["text"])
    ]
    ws.sort(key=lambda w: w["start"])
    for i, w in enumerate(ws):
        nxt = ws[i + 1]["start"] if i + 1 < len(ws) else min(duration, w["start"] + 0.4)
        w["end"] = round(max(w["start"], min(nxt, w["start"] + 1.0)), 3)
    return ws


def from_captions(captions, duration):
    ts = tracks(captions)
    if not ts:
        return None
    order = {"uploader": 0, "sidecar": 1, "embedded": 2, "automatic": 3}
    timed = next((t for t in ts if t["timed"]), None)
    # Wording: a timed track whose words already carry punctuation keeps words
    # and sentences on one clock. Automatic captions without punctuation give
    # no sentences and often wrong words, so the uploader's track is preferred.
    if timed and timed["punctuated"]:
        wording = timed
    else:
        wording = min(
            ts, key=lambda t: (not t["punctuated"], order.get(t["kind"], 9), t["track"])
        )
    timing = timed or wording
    kinds = {wording["kind"], timing["kind"]}
    return {
        "method": "captions"
        if kinds & {"uploader", "automatic"}
        else wording["kind"] + " subtitles",
        "wording_track": wording["track"],
        "wording_kind": wording["kind"],
        "timing_track": timing["track"],
        "segments": [
            {"start": r["start"], "end": r["end"], "text": " ".join(r["text"].split())}
            for r in wording["rows"]
        ],
        "words": words_of(timing["rows"], duration),
        "word_ends": "estimated",
        "limits": " ".join(
            dict.fromkeys(
                LIMITS[k] for k in (wording["kind"], timing["kind"]) if k in LIMITS
            )
        ),
    }


def embedded(media, f):
    probe = json.loads(
        run(
            [
                "ffprobe",
                "-v",
                "error",
                "-protocol_whitelist",
                "file,pipe",
                "-format_whitelist",
                "mov,matroska,avi,flv,ogg,mpeg,mpegts,asf,webm,mxf,dv,h264,hevc",
                "-select_streams",
                "s",
                "-show_entries",
                "stream=index,codec_name",
                "-of",
                "json",
                str(media.absolute()),
            ]
        )
    )
    streams = probe.get("streams") or []
    if not streams:
        return None, "embedded subtitle: none in file"
    s = streams[0]
    try:
        raw = run(ff(media, "-map", f"0:{s['index']}", "-f", "srt", "-"))
    except subprocess.CalledProcessError:
        return (
            None,
            f"embedded subtitle: track {s['index']} ({s.get('codec_name')}) is not text",
        )
    rows = parse_subs(
        raw.decode("utf8", "replace"), f"embedded track {s['index']}", "embedded"
    )
    if not rows:
        return None, f"embedded subtitle: track {s['index']} is empty"
    return rows, None


def whisper_model():
    env = os.environ.get("REAV_WHISPER_MODEL")
    if env and Path(env).is_file():
        return Path(env)
    dirs = [
        "~/.cache/whisper.cpp",
        "~/.cache/whisper",
        "/opt/homebrew/share/whisper-cpp",
        "/opt/homebrew/share/whisper.cpp",
        "/usr/local/share/whisper-cpp",
    ]
    found = sorted(
        p
        for d in dirs
        if Path(d).expanduser().is_dir()
        for p in Path(d).expanduser().glob("ggml-*.bin")
    )
    pref = [
        "ggml-large-v3-turbo",
        "ggml-medium.en",
        "ggml-small.en",
        "ggml-small",
        "ggml-base.en",
        "ggml-base",
    ]
    for name in pref:
        for p in found:
            if p.stem == name or p.name.startswith(name + "."):
                return p
    return found[0] if found else None


def whisper_cpp(media, f):
    exe = shutil.which("whisper-cli") or shutil.which("whisper-cpp")
    if not exe:
        return None, "whisper.cpp: not installed"
    model = whisper_model()
    if not model:
        return None, "whisper.cpp: no ggml model found (set REAV_WHISPER_MODEL)"
    with tempfile.TemporaryDirectory() as temp:
        wav = Path(temp) / "speech.wav"
        run(ff(media, "-map", "0:a:0", "-ac", "1", "-ar", "16000", str(wav)))
        base = Path(temp) / "wc"
        run(
            [
                exe,
                "-m",
                str(model),
                "-f",
                str(wav),
                "-ojf",
                "-of",
                str(base),
                "-l",
                "auto",
                "-t",
                str(min(8, os.cpu_count() or 4)),
                "-np",
            ]
        )
        data = json.loads(
            (base.with_suffix(".json")).read_text(encoding="utf8", errors="replace")
        )
    words = []
    for s in data.get("transcription", []):
        cur = None
        for tk in s.get("tokens", []):
            t = tk.get("text", "")
            if t.startswith(("[_", "<|")):
                continue
            a, b = tk["offsets"]["from"] / 1000, tk["offsets"]["to"] / 1000
            if t.startswith(" ") or cur is None:
                if cur and cur["text"].strip():
                    words.append(cur)
                cur = {"start": round(a, 3), "end": round(b, 3), "text": t.strip()}
            else:
                cur["text"] += t
                cur["end"] = round(b, 3)
        if cur and cur["text"].strip():
            words.append(cur)
    return {
        "model": model.name,
        "language": (data.get("result") or {}).get("language"),
        "words": [w for w in words if w["start"] < f["duration"]],
    }, None


def faster_whisper(root):
    """Run the speech worker with uv and Hugging Face offline: cached package and weights only."""
    cmd = [
        "uv",
        "run",
        "--offline",
        "--quiet",
        "--no-project",
        "--python",
        "3.12",
        "--with",
        PACKAGE,
        "python",
        str(Path(__file__).absolute().with_name("perception.py")),
        str(root),
        "speech",
        "--approved",
    ]
    proc = subprocess.run(
        cmd,
        capture_output=True,
        check=False,
        env={
            **os.environ,
            "HF_HUB_OFFLINE": "1",
            "HF_HUB_DISABLE_TELEMETRY": "1",
            "HF_HUB_DISABLE_IMPLICIT_TOKEN": "1",
            "UV_OFFLINE": "1",
        },
    )
    if proc.returncode:
        return (
            None,
            "faster-whisper: package or Whisper tiny weights not already on this computer",
        )
    return json.loads(proc.stdout), None


def segments_of(words):
    """Caption-like segments from recognised words, split at sentence ends and pauses over 0.7 s."""
    segs, cur = [], []
    for w in words:
        if cur and w["start"] - cur[-1]["end"] > 0.7:
            segs.append(cur)
            cur = []
        cur.append(w)
        if SENTENCE_END.search(w["text"]):
            segs.append(cur)
            cur = []
    if cur:
        segs.append(cur)
    return [
        {
            "start": s[0]["start"],
            "end": s[-1]["end"],
            "text": " ".join(w["text"] for w in s),
        }
        for s in segs
    ]


def sentences(tr, duration, cuts):
    """Spoken sentences from punctuated words, else from caption segments merged up to a sentence end."""
    words = tr.get("words") or []
    groups = []
    if words and any(SENTENCE_END.search(w["text"]) for w in words):
        cur = []
        for w in words:
            cur.append(w)
            if SENTENCE_END.search(w["text"]):
                groups.append(cur)
                cur = []
        if cur:
            groups.append(cur)
        rows = [
            {
                "start": g[0]["start"],
                "end": round(
                    groups[k + 1][0]["start"]
                    if k + 1 < len(groups)
                    else min(duration, g[-1]["end"] + 0.5),
                    3,
                ),
                "words": len(g),
                "text": " ".join(w["text"] for w in g),
            }
            for k, g in enumerate(groups)
        ]
    else:
        segs = [
            s for s in tr.get("segments") or [] if not SOUND_TAG.fullmatch(s["text"])
        ]
        if not any(SENTENCE_END.search(s["text"]) for s in segs):
            return []
        rows, cur = [], []
        for k, s in enumerate(segs):
            cur.append(s)
            # A caption ends a sentence at its punctuation, or at a pause of a
            # second or more before the next one: captions often drop the full stop.
            gap = segs[k + 1]["start"] - s["end"] if k + 1 < len(segs) else 0
            if SENTENCE_END.search(s["text"]) or gap >= 1.0:
                rows.append(cur)
                cur = []
        if cur:
            rows.append(cur)
        rows = [
            {
                "start": g[0]["start"],
                "end": g[-1]["end"],
                "words": sum(len(s["text"].split()) for s in g),
                "text": " ".join(s["text"] for s in g),
            }
            for g in rows
        ]
    for r in rows:
        r["shot_changes"] = sum(1 for c in cuts if r["start"] <= c < r["end"])
    return rows


def transcript(root, f, captions):
    """measures/transcript.json: which speech source ran, or why none did, with segments and words."""
    media = root / f["media"]
    tried = []
    tr = from_captions(captions, f["duration"])
    if tr is None:
        tried.append("captions: none from the platform or beside the file")
        rows, why = embedded(media, f)
        if rows:
            tr = from_captions(rows, f["duration"])
            tr["captions"] = rows
        else:
            tried.append(why)
    if tr is None and not f["audio"]:
        tried.append("recognisers: no audio stream")
    elif tr is None:
        for name, fn in (
            ("whisper.cpp", lambda: whisper_cpp(media, f)),
            ("faster-whisper", lambda: faster_whisper(root)),
        ):
            try:
                result, why = fn()
            except (
                subprocess.CalledProcessError,
                OSError,
                ValueError,
                KeyError,
            ) as exc:
                result, why = (
                    None,
                    f"{name}: failed ({str(exc).splitlines()[0][:160] if str(exc) else type(exc).__name__})",
                )
            if result is None:
                tried.append(why)
                continue
            if name == "faster-whisper":
                tr_words = [
                    {
                        "start": round(w["start"], 3),
                        "end": round(w["end"], 3),
                        "text": w["text"],
                    }
                    for w in result["rows"]
                ]
                tr = {
                    "method": "faster-whisper",
                    "model": result["model"],
                    "language": result["language"],
                    "speech": result,
                }
            else:
                tr_words = result["words"]
                tr = {
                    "method": "whisper.cpp",
                    "model": result["model"],
                    "language": result["language"],
                }
            tr.update(
                {
                    "segments": segments_of(tr_words),
                    "words": tr_words,
                    "word_ends": "recognised",
                    "limits": LIMITS[name],
                }
            )
            break
    if tr is None:
        tr = {
            "method": "none",
            "segments": [],
            "words": [],
            "reason": "No captions, no text subtitle track and no recogniser already on this computer. "
            "Ask before downloading one (extra.py speech --allow-download), or read burned-in "
            "text from the sheets and tag it as read from sampled frames.",
        }
    tr["tried"] = tried
    tr["word_times"] = bool(tr["words"])
    return tr
