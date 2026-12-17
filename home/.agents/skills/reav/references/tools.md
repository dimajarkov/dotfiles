# Tools for making the video

The agent makes the new video. It may use any tool the job needs, on this computer or from an established cloud provider. This guide names tools by **role**, never by model: providers retire models often, so the model for a cloud route is looked up on the day.

## Rules

1. **Run `tools.py` first.** `mkdir -p "$W" && uv run "$S/tools.py" --folder "$W"` lists what this computer has by role (Blender, ffmpeg, a system voice, local model runners), free disk and memory, and which provider key names are set. It never prints a value and uses no network: a set key may still be wrong or out of credit. Name only routes it shows, or that the person agrees to add. ffmpeg counts for stills, motion and music too: its filters draw shapes and grids and move them over time, and its sources make tones. It sets type only when its build has the `drawtext` filter, which `tools.py` checks; a plain build often lacks it. A route that is present is not a route that reaches: drawing in code makes graphics and type, never lit photography or a 3D set, and a tone is not a score. When a `look` or `sound` row needs more than the routes here can make, read the report's `add` list (what a missing program would give and what adding it takes) and put the choice to the person before planning around the lack. Its `cautions` list names routes with a condition, such as a system voice's licence.
2. **Look the model up on the day.** Write no model name into this skill. For a cloud route, read the provider's current model list and prices, then name the model and that date in the recipe's `route`.
3. **Ask before spending, downloading or installing**, with an estimate: calls × unit price, and the total against any cap the person set; or a download's size on disk. As a scale: one 25 s trial took 15 stills, eight clips of 3 to 8 s (32 s in all) and one 30 s music clip from one provider, for about $3. Ask once per plan, then keep a running total and stop at the cap. A local model or Blender is a download; unpack it into the working folder and point `REAV_BLENDER` at a Blender kept outside `PATH`.
4. **Keys come from the environment only.** Never ask for a value in chat, put one in a command's arguments, write it to a file or print it.
5. **Never send the reference to a generator.** No frame, sound, transcript, caption or title of the reference goes into a prompt or an upload. Prompts describe the new video in your own words.
6. **No real person's likeness or voice, and no brand marks.** No logos, trademarked product designs, characters or fonts tied to a brand; no voice cloned from a person. Image and video models add real makers' badges and readable signs on their own, most often on cars: ask for unbadged vehicles with blank plates, open each still and a frame from each clip at full size (a contact sheet hides a badge), and regenerate or crop out any mark you find.
7. **Keep what you make in the working folder `W`**, not the evidence folder. Write each output to an absolute path in `W` and check the file is there and opens before the next step: a program run with a key through a broker or sandbox may run on a copy of its folder, and what it saves beside its own script is lost. Note each call's role, route, model, prompt, seed and cost; the report gives what was made and the total spent. Run a batch of calls from one job file, so one approval covers it and a rerun skips what exists.

## Roles

Each role: what it is for, its local and cloud routes, how to run it unattended, what to check and how it fails. [The making guide](making.md) says how to light, move and finish what these tools make.

### scene: 3D scenes and camera

For sets, objects, products and camera moves that must stay consistent across shots. Local: Blender, run without its window: `blender -b scene.blend -P build.py -- args`, the scene built by a Python script so a fix is a rerun. Cloud: none needed. Render one test frame at final size before a batch, and fix the seed for noise. Use the path tracer on the graphics processor with denoising, depth of field and motion blur on. Check: frame count and size match the edit list, the camera does what the rule needs (a hold has no cut; its light or focus may still move), no missing textures (bright pink). Fails by running out of memory on large renders, or taking hours: estimate from the test frame's time × frames.

### stills: look frames and still pictures

For look frames, plates, versions of an object, backgrounds. Local: an image model through a runner `tools.py` lists, after the person agrees to its download; or drawn in code (SVG, Pillow, ImageMagick) for graphics. Cloud: a provider's image model. Fix the seed and keep one prompt with only the changing part varied, so a series stays consistent. For a recurring character or object, make one design still first and pass it as a reference image to every later still. Video models give 16:9 or 9:16; for another aspect, such as 2.39:1, ask for the subject in the middle band and crop in the edit. Check: open every still on one sheet; same framing and light across a series; no garbled text (set type in code instead); no hands or faces you did not ask for. Fails by drifting in style between calls and by refusing prompts: rewrite in plain description.

### motion: moving shots

For movement inside a shot. Local: Blender renders; a pan or push on a still with ffmpeg (`zoompan`, `crop` over time); a local video model where the computer has the memory. Cloud: a provider's video model, started from your stills so the look holds. Generate a little longer than the slot, for handles. Check: duration, frame rate and frame count; open a `window` of frames for warping, melting objects, flicker and drifting text. Fails by changing the subject mid-clip, by a jump inside the clip that the detector reads as a cut, and by short maximum lengths: plan shots within the model's limit, measure each clip or open a `window` over it, and cut around a jump. Clips may come with their own sound; leave it out unless the sound plan uses it.

### voice

For narration and lines. Local: a speech model under an open licence, run through uv after the person agrees to its download; or the system voice (`say -o line.aiff` on macOS, `espeak-ng` or `piper` on Linux), which is quick for a draft but often licensed for personal use only, so read its licence before publishing. Cloud: a provider's speech model, with a stock voice. Write for the ear: short sentences, one idea each, at the words a minute the recipe sets. Check: each line's measured length fits its slot in `recipe.json`'s script and ends before the cut after it; listen for mispronounced names; transcribe it back when a recogniser is installed. Fails by reading numbers and abbreviations oddly: write them out.

### music

For the bed, its hits and the effects. Local: sampled instruments from a free soundfont, played from notes written in code or a MIDI file (`fluidsynth`, or a soundfont player run through uv), layered with synthesis for sub, pads, noise sweeps and hits; a local music model after agreement. Plain tones alone measure thin: [the making guide](making.md#sound) says how to fill the spectrum and the stereo width. Cloud: a provider's music model, prompted by tempo, instruments and mood, never by an artist or song. Check: measure the track with reav's audio measurement: tempo, where the hits land against the planned cuts, loudness, and the Finish section's bands and side level against the reference's. Fails by drifting tempo and by hits and sections that do not land where asked, which is usual: measure the per-second level and onsets, then start the track at an offset so its loud section meets the planned one, set levels in the mix, and make a hit that must land on a frame in code. Regenerating rarely moves a hit to a named second.

### type: type and graphics

For titles, labels and cards. Local: drawn in code (ffmpeg `drawtext` when `tools.py` lists ffmpeg for type, Pillow under uv, SVG rendered to PNG, Blender text), with fonts whose licence allows it; DejaVu, which ships with matplotlib, is one. Cloud: none needed. Check: legible at the final size on a phone; about three words a second at most; the same position and style wherever the rule needs it. Fails by clipping at the frame's edge and by fonts missing on the computer.

### edit

For assembling the video on the edit list. Local: ffmpeg. Conform every clip first to one frame rate, size and pixel format; cut on frame numbers from `recipe.json`'s shots; mix voice and music and normalise to the loudness target. Check: measure the result with `fetch.py` and `measure.py`, run `verify.py --made` against `recipe.json` and look at each carry row's frames. Fails by dropping or doubling frames when rates differ: conform before cutting. Render each shot to its exact frame count and count it; join the shots by re-encoding, since a stream copy of pieces made by different routes can play out of order.
