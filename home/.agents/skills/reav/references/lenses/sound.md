# Sound and music

What the viewer hears, how it is shaped, and how it sits against the picture.

## Measure

- From `summary.md` and `measures/audio.json`: integrated loudness (LUFS), loudness range (LU) and true peak (dBFS); most streaming and social platforms normalise near -14 LUFS.
- Level and brightness per second: build-ups, drops and quiet sections. Silences and where they fall against cuts and lines.
- Third-octave bands in use, level per band and side against mid, from the Finish section of `summary.md`. The layers (voice, music, effects) and how they sit together: [the finish guide](../finish.md).
- Tempo with its confidence, beat support and onsets; hard cuts against beats and onsets with chance beside each.
- Speech: source, words per minute over the speaking span, time to the first word, spoken sentences and shot changes per sentence.

## How

- Check for an audio stream and actual readings first. Separate whole-program loudness, range and peak from per-second energy and spectral centroid.
- Line up the level curve with the structure: a drop or silence before a payoff, a riser into a reveal. Compare a local trough and recovery to the picture.
- Voice-over or sync sound: does the voice continue across cuts or change with each shot? `look.py window` lists words beside frame numbers for the cuts in question.
- For pulse claims cite `cut_alignment`: hits / total, radius in seconds, and chance as a percentage of time covered. With zero cuts or no grid, skip the ratio.
- If authorised listening evidence exists, compare source, distance and texture across a join. Does incoming sound lead the picture or outgoing sound linger? Cite the audible cue separately from levels.
- Suggest a new sound cue, duck or deliberate gap with an entry and exit tied to action; check clarity on a small speaker.

## Devices to look for

- A cold open on sound before picture; a sound bridge across a scene change.
- Risers, whooshes, impacts and stingers on cuts or reveals; a button sound at the end.
- Music ducking under voice; a beat drop on a title; silence or a level drop as emphasis before a payoff.
- J and L cuts carried by dialogue or effects.
- A motif or theme that returns with a character or place; diegetic music that becomes score.

## Tags

Levels, times, tempo and alignment percentages are **measured**. What a hosted model heard is **inferred** and labelled as heard by it. “The sound design builds tension” is **inferred**. Instruments, voices and licensing are **unknown** from levels alone.

## Traps

A threshold silence isn't absolute silence. A bright spectrum is not a specific instrument. No captions doesn't mean no voice. If 60% of cuts land inside windows covering 65% of playback, there is no excess; even an excess is descriptive, not proof of intent: inspect a passage and a counterexample, consider clustering and drift. Tempo can read at half or double and reads poorly under speech. Don't call the first predicted beat a downbeat.
