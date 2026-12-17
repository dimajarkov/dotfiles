# Finish: how the picture and sound were made

A video's effect rests on two things. Its **structure**: what is cut where, how fast, against which sound. And its **finish**: light, lens, surface, movement inside the shot, grade, and a sound mix with a voice, music and effects. Structure can be counted, so it is tempting to read only that. A recipe that carries only structure produces the reference's cuts on a slide deck.

A film made from a recipe whose six rules all read the edit can pass every rule and every claim, to the frame, and still sit far below its reference. Flat cards drawn in code, cut on such a recipe, measure beside the reference they were planned from:

| | reference | flat cards |
| --- | ---: | ---: |
| shaded share of the frame | 34% | 9% |
| seconds that hold almost still | 25% | 68% |
| sound bands in use, of 30 | 27 | 12 |
| side against mid | −8.6 dB | −22.5 dB |
| voice | 116 words a minute | none |

A reading that never says how the reference's pictures were made gives the maker no reason to think flat drawings will not do.

So every reading that ends in a recipe also answers: **how was each kind of picture made and finished, and what is the sound made of?**

## Read the numbers first

`summary.md` has a **Finish (measured)** section, from `measures/finish.json`:

- **Picture texture**, on frames sampled twice a second: the share of the frame that is **shaded** (a soft gradient between neighbouring pixels: light falling off, focus falling off, texture), the share that is **flat** (no change at all in a 3 × 3 patch) and the spread of **tones** in bits. Each frame is read 320 px wide after a 5 × 5 median and a 3 × 3 mean, so grain and coding noise are not read as shading and grain laid over a flat card still reads flat. Lit photography and renders sit high on shaded and low on flat; cards, diagrams and screen captures the other way.
- **Movement inside shots**: the share of seconds with almost no change between cuts, and the median change. A film of holds and a film where every shot moves can have the same shot lengths.
- **Sound**: how many third-octave bands lie within 20 dB of the loudest, the side against the mid (how wide the stereo is), the level in five bands from sub to air, and the crest.

These read texture, movement and spectrum. They never say whether a picture is good, what is in it, or which instruments play. Heavy compression lowers the shaded share, and faint hard lines read as a little shading. Tag them **measured** and give the limit.

## Sort the shots into picture classes

Open the shot sheets and sort the shots by **how the picture was made**, not by what it shows. Typical classes: photographed people and places; an object in a studio (photographed or rendered: say which only if you can show it); a screen or interface; type on a plain ground; drawn or animated graphics; archive footage. Most videos use two to four. Name each class in your own words, note which beats use it and roughly how much of the running time.

For each class, open two or three frames at full size (`look.py frame`) and one `window` on a moving shot, and write down what you see:

- **Light**: where the main light comes from, how hard its shadows are, what lights the edge of the subject, what is left dark. A bright thing in the frame (a screen, a lamp, a window) is a light too.
- **Lens and depth**: close or wide; what is sharp and how fast the rest falls off; whether the background is a place or a blur.
- **Surface**: what the materials are and how they take light: gloss, grain, fabric, glass, skin. Flat colour with no surface is a finding too.
- **Movement**: what moves in a shot that has no cut: the camera (push, slide, orbit, handheld), the subject, the light, or nothing. Whether a move starts and stops gently or is cut mid-move. Whether fast movement blurs.
- **Grade and finish**: contrast, how far the palette is held to a few colours, glow around bright areas, grain, dark corners.
- **Type**: the class of face, its size against the frame, where it sits, and whether it is laid over the picture or is a thing in the scene.

These are **seen**, with the frames as citations. How it was made is **inferred**: say “reads as a studio render” with what shows it (perfect reflections, impossible camera path), never as fact, and say **unknown** when you cannot tell.

## Name the sound's layers

From `summary.md`, the transcript and `query.py audio`:

- **Voice**: is there one, how many speakers, words a minute (measured), where it pauses, and whether it carries the argument or decorates it.
- **Music**: when it enters and leaves, tempo (measured, with the half and double time caveat), where it swells or drops (the loudness curve), and how it sits against the voice (does the level dip under speech).
- **Effects**: onsets that land on cuts and on movements (measured in `window` files), and true silences.

Local measurement hears levels, onsets and spectrum, not instruments or mood. Without hosted listening, write **sound character unknown** for those, and still state the layers the numbers show: a voice in the transcript, a full or thin spectrum, a wide or narrow image.

## File what you find

Finish findings are ordinary claims under the six lenses: light, surface and grade under **colour and light**; lens, depth and movement under **camera and staging**; the layers and the mix under **sound and music**; type under **type and graphics**. There is no seventh lens.

- Write at least one finish claim for each picture class that fills a tenth of the running time or more, and one for the sound mix.
- Apply the slide-deck test to every ranked choice: **if each shot were replaced by a flat card with its label, would the effect survive?** If it would not, the finish is doing the work, and a finish claim belongs among the ranked choices or beside the one it supports.
- A recipe's `look` and `sound` rows cite these claims; see [the recipe guide](recipe.md#look-and-sound).
