# Edit rhythm

How fast new pictures arrive, how that speed changes, and what each edit lands on. Pacing and rhythm questions start here.

## Measure

- From `summary.md` and `measures/shots.json`: shot count, average, median, shortest and longest length, shot changes and hard cuts per minute, changes in the first 3, 5 and 10 s, changes by kind (cut, dissolve, fade, wipe or move) and the pass that found each.
- Pace per 15 s and by thirds, and where it peaks or drops. Pace per section: count the boundaries inside each section you name and divide by its length.
- Motion inside shots: the motion line in `summary.md`, per second in `measures/change.json`.
- Cuts against sound: `cut_alignment` (hard cuts within 125 ms of a beat, against chance) and `onset_alignment` (within 62.5 ms of any audio hit) in `measures/audio.json`; cuts against words and shot changes per sentence in `summary.md` and `measures/sentences.json`.
- New-information rate: boundaries plus text cards plus sentences per 10 s.

## How

- Start with the unit the eye follows. Use `query.py` shots for boundaries with their kind, pass and limits, and for other candidates; inspect both sides in a strip.
- Compare like-length windows from different sections. Count changes per second or compare median complete shot lengths, naming the denominator and excluding clipped edge shots. Then find the longest exception: what motion, new information or stillness carries that time?
- A passage that feels fast without cuts: run `look.py window` and read `diff_prev`. A lone spike is a cut or flash, a steady high run is motion. Spikes the shot list lacks are joins it missed; check them in the window's frames before counting them.
- For a cut-on-the-beat claim, open a window on two or three cuts: `window.json` lists beats, onsets and words beside frame numbers. When tempo confidence is low or speech dominates, say the grid is unreliable and fall back to onsets.
- One-take or few-cut pieces: rhythm lives in movement. Open windows in two or three sections and read `motion_at_beats` (mean change on beat frames against all frames). A ratio well above 1 in several windows supports movement accents on the beat, measured per window; the whole piece stays inferred.
- For a repeating sequence, check whether action resets at a constant interval even when cut density doesn't change.
- For a match, track eye position, screen direction or action phase across the join. Test a nearby ordinary join as a control. Give a reproducible cue (“cut while the hand covers the edge; resume on its exit”), not just “fast montage”.

## Devices to look for

- Pattern interrupts every few seconds: a cut, zoom, sound hit or text pop.
- Acceleration into a climax, then a held beat; a fast open and a slower body.
- Match cuts on shape, motion or eyeline; cuts on action; smash cuts; cutaways and inserts.
- J cuts (the next shot's sound starts before its picture) and L cuts (sound continues over the next picture): words that cross a cut in `window.json`.
- Cuts on beats or downbeats through a montage, a shot held for a bar, a sound hit on a cut.
- Jump cuts that remove breaths in talking-head pieces.
- Speed ramps, punch-ins and freeze frames that change pace without a new shot.
- Wipes, whip pans and full-frame occlusions that hide a join; dissolves and fades that mark time passing.

## Tags

Counts, lengths, rates and alignment percentages are **measured**. A join, match or wipe seen in a strip or window is **seen**. Motion between sampled frames, “feels urgent” and the editor's intent are **inferred**.

## Traps

Draw separate marks for detector peaks, visible joins and within-shot events. A discontinuous edge suggests a cut, a period with two images suggests a blend, and full occlusion can hide a join. Never promote a threshold crossing alone to a verified cut. Alignment above chance is descriptive, not proof of intent: with 60% of cuts inside windows covering 65% of playback there is no excess. A `wipe-or-move` can be a big move inside one shot; check its tile before calling it a scene change.
