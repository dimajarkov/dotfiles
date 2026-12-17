# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow>=10.1"]
# ///
"""The finish gap rules on two films' kept readings; it needs no media.

A film can pass every timing check and still fall far short of its
reference; reav measures finish so it can name that gap (references/finish.md).

finish-readings.json holds what finish.py measured on that pair. The reference:
0.336 of the frame shaded, 0.247 of its seconds still, 27 of 30 bands in use,
side -8.6 dB against mid, 116.3 words a minute. The film made from its recipe:
0.093 shaded, 0.675 still, 12 bands, side -22.5 dB, no words. Made against
reference must be called flatter, stiller, thinner, nearer mono and without a
voice, each with the two readings. The rules read B against A only, so the
reference against the made film names nothing, and neither does the reference
against itself.
"""

import json
import sys
from pathlib import Path

here = Path(__file__).resolve()
# Importing the scripts must leave no cache folder in the skill.
sys.dont_write_bytecode = True
sys.path.insert(0, str(here.parents[1]))
from compare import gaps

kept = json.loads(here.with_name("finish-readings.json").read_text())
reference, made = kept["reference"], kept["made"]

assert gaps(reference, made) == [
    "B's pictures are flatter: 9% of the frame is shaded against 34%",
    "B holds still more: 68% of its seconds have almost no change inside shots against 25%",
    "B's sound uses less of the spectrum: 12 of 30 bands against 27",
    "B is nearer mono: its side is -22.5 dB against its mid, where A's is -8.6 dB",
    "A has a voice at 116 words a minute; B has none",
], gaps(reference, made)
assert gaps(made, reference) == [], gaps(made, reference)
assert gaps(reference, reference) == [], gaps(reference, reference)
print("Finish gaps passed: 5 named for the made film, none for the reference")
