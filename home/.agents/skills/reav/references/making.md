# Make it look and sound finished

[The tools guide](tools.md) says which tool fills which role. This guide says what to do with them so the result sits beside the reference, not under it. It is for a plan whose `look` rows ask for lit, photographed or rendered pictures; a reference that is itself flat graphics needs the type and movement parts only.

## Picture

**Build a set, not a slide.** Put real things in front of a camera: objects with thickness, on a surface, under lights. An abstract subject gets a body first (see [the recipe guide](recipe.md)). Give things their true sizes and scale the camera to match, so focus and perspective behave.

**Light with intent.** One main light, soft, from the side or above and behind, never from the camera. A fill at a small fraction of it, or none. An edge light to lift the subject off the ground. Let part of the frame go dark. A bright thing in the scene (a screen, a light table, a window) is a light: let it spill. Even light from the front is what makes a render look like a diagram.

**Choose a lens.** Pick a focal length per shot: wide for a place, long and close for a detail. Turn on depth of field and put the focus on what the shot is about. A close shot has a thin plane of focus; widen the aperture number until the subject reads and stop there.

**Give surfaces a surface.** No pure white, pure black or even colour. Vary roughness, add fine bump (paper fibre, brushed metal, dust), round every hard edge a little. Press type into a material or print it on one. A thing that reflects needs something to reflect: place a light where the reflection is seen from.

**Every shot moves.** A push, a slide, a slow orbit, a light crossing, a part arriving. Ease long moves in and out; cut short shots mid-move so the motion carries the cut. Turn on motion blur. Hold still only where the recipe's rule is a hold, and even then let the light or the focus move.

**Never show a screen flat.** A screen capture or interface filling the frame reads as a slide. Show it as an object in the scene, with light on its glass, or rebuild what it shows as physical things.

**Set type as part of the picture.** Two faces at most, a clear order of sizes, generous margins. Prefer type that is a thing in the scene (printed, pressed, engraved) to type laid over it. Set words in code, never with an image model.

**Finish the frame.** A view transform made for renders, not the raw values. A little glow on bright areas, fine grain that changes every frame, slightly darker corners, and a grade that holds the palette to a few colours. Apply the same finish to every shot, including any flat card, so the film is one piece.

**Check as you go.** Render one frame of every look row small before anything else, then at final size, and open each beside a reference frame of its class. Time one final frame and multiply by the frame count before starting a batch. Render the whole film small first and measure it: cuts, flashes and timing fail the same at any size. A burst of fast changes can flash: keep every part of the frame to three flashes a second or fewer (WCAG 2.3.1) by changing one part of the frame at each step, never the whole frame from dark to bright and back.

## Sound

**Three layers, as the `sound` rows say.** Write the voice first, at the reference's measured words a minute, in lines that end before the cut that follows them. Build the music around the voice: enter under it, leave room in the middle of the spectrum while it speaks, rise where it stops. Put an effect on what the picture does: a hit on a hard cut the rule names, a soft whoosh on a fast move, a click on a small one.

**Fill the spectrum and the width.** Something low (a sub or bass line), something in the middle, something bright (air, cymbals, breath), and movement between left and right. A track that is one tone in the middle of the head measures thin and sounds it. Compare your band levels and side level with the reference's in `summary.md` before mixing down.

**Land the hits.** Place every hit from the edit list's frame times, then measure the mix and read where the onsets fell. Move the hit, never the cut.

**Mix to the target.** Normalise to the recipe's loudness, keep peaks under −1 dB, dip the music a few dB under the voice, and make planned silence true silence.

**Mind the voice's licence.** The voices that ship with an operating system are often licensed for personal use only. For a video that will be published, use a speech model whose licence allows it, and name the model and its licence in the report.

## When the route cannot reach

Say so before making, in the row's `gap` and to the person, with the route that would close it. After making, `compare.py` names each finish gap against the reference; report those sentences as they are. A film that passes every rule and shows a finish gap has not carried the reference.
