# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2"]
# ///
"""The sound measures on a mix that cancels in mono; it writes its own two seconds of sound.

It needs ffmpeg, which packs each track without loss into a container reav reads.

A film can pass every timing check and still fall far short of its
reference; reav measures finish so it can name that gap (references/finish.md).

A track whose two channels carry one signal with opposite signs sums to
nothing in mono, and a reading of the mid alone called it silent. A 1 kHz
tone at half scale written that way must read as one third-octave band in
use (1 kHz sits inside the band from 898 to 1131 Hz), a side 60 dB over its
mid, which is the cap, and a crest of 3.0 dB, a sine's peak over its RMS. The
same tone in phase has no side at all, so its side reads null, and its band
count and crest are the same.
"""

import subprocess
import sys
import tempfile
import wave
from pathlib import Path

import numpy as np

here = Path(__file__).resolve()
# Importing the scripts must leave no cache folder in the skill.
sys.dont_write_bytecode = True
sys.path.insert(0, str(here.parents[1]))
from finish import sound

RATE = 48000
tone = np.round(16384 * np.sin(2 * np.pi * 1000 * np.arange(2 * RATE) / RATE))
# right channel's sign, then the side against mid it must read
TRACKS = [("antiphase", -1, 60.0), ("in-phase", 1, None)]

with tempfile.TemporaryDirectory() as folder:
    for name, sign, side in TRACKS:
        written, path = Path(folder) / f"{name}.wav", Path(folder) / f"{name}.mov"
        with wave.open(str(written), "wb") as out:
            out.setnchannels(2)
            out.setsampwidth(2)
            out.setframerate(RATE)
            out.writeframes(np.stack([tone, sign * tone], 1).astype("<i2").tobytes())
        subprocess.run(
            ["ffmpeg", "-v", "error", "-i", written, "-c:a", "pcm_s16le", path],
            check=True,
        )
        got = sound(path)
        assert got["bands_within_20db"] == 1, (name, got)
        assert got["side_to_mid_db"] == side, (name, got)
        assert got["crest_db"] == 3.0, (name, got)
print("Finish sound passed:", len(TRACKS), "tracks")
