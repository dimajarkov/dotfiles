# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2", "pillow>=10.1"]
# ///
"""The picture measures on kept frames; it needs no video.

A film can pass every timing check and still fall far short of its
reference; reav measures finish so it can name that gap (references/finish.md).

A frame of flat drawn cards must read as little shaded and mostly flat.
frame-flat.png is a frame of a film made of flat cards drawn in code, a grey
card of type on a dark grid, as finish.py decodes it: 320 px wide, area scaled.

Grain must not buy shading. frame-flat-grain.png is the same frame after film
grain of 4.2 levels and an H.264 encode, decoded the same way; read as it
stands it measured 81% shaded, so it must fall in the flat frame's ranges.

A lit frame must read as shaded. frame-lit.png is 0:04.167 of reav's launch
film, a strip of film on a light table in a dark room with a shallow focus,
under the grain the film carries.

Each row of FRAMES is a frame and the range its shaded and flat share must
fall in. A frame of one colour has one tone: 0 bits, never minus zero.
"""

import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image

here = Path(__file__).resolve()
# Importing the scripts must leave no cache folder in the skill.
sys.dont_write_bytecode = True
sys.path.insert(0, str(here.parents[1]))
from finish import texture

# frame, shaded share from and to, flat share from and to
FRAMES = [
    ("frame-flat.png", (0, 0.15), (0.6, 1)),
    ("frame-flat-grain.png", (0, 0.15), (0.6, 1)),
    ("frame-lit.png", (0.3, 1), (0, 0.4)),
]

for name, shaded, flat in FRAMES:
    with Image.open(here.with_name(name)) as image:
        got = texture(np.asarray(image.convert("RGB")))
    for key, (low, high) in (("shaded_share", shaded), ("flat_share", flat)):
        assert low <= got[key] <= high, (name, key, got[key], low, high)
one_tone = texture(np.full((180, 320, 3), 128, "uint8"))["tones_bits"]
assert one_tone == 0 and math.copysign(1, one_tone) == 1, one_tone
print("Finish picture passed:", len(FRAMES), "frame(s)")
