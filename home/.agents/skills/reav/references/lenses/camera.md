# Camera and staging

How shots are framed, who moves relative to what, and how the camera moves.

## Measure

- Aspect ratio, frame size and rate from `summary.md`.
- How much the picture moves between cuts, from the Finish section of `summary.md`. Lens, depth and movement per picture class: [the finish guide](../finish.md).
- Per tile on the shot sheets: shot size (extreme wide, wide, medium, close, extreme close), angle, subject position, headroom, eye line and depth of field.
- The distribution of shot sizes across the video, and how it changes toward the climax.
- Motion inside shots: `measures/change.json` and, with consent, `measures/motion.json` from [local perception](../perception.md).

## How

- Read framing from the shot sheets: one tile per shot, so a count of sizes is a count of shots.
- Choose a stable landmark. At entrance, turn and exit note subject height as a fraction of frame, headroom, sightline, negative space, foreground overlaps and background lines. In a two-person scene trace who crosses whose line and when the frame gives the next speaker space.
- Movement needs consecutive frames: `look.py window` at the native rate. Track two stationary points at different depths. Consistent position change across frames suggests a pan, tilt, push or handheld drift; give the frame range.
- Punch-in (a digital zoom in the edit): same angle, tighter framing, softer detail, often on a cut in a talking head.
- Give a setup a reader can mark out: camera height relative to subject, near and far planes, start and end marks and the cue to move or hold.

## Devices to look for

- Shot-size progression from wide to close for intensity; a cut-in to an insert on the key object.
- Match cuts on shape or motion; whip pans as transitions.
- POV, over-the-shoulder and reverse-angle coverage; crossing or holding the line.
- Low and high angles for power; Dutch angles for unease; top-down shots.
- Centre framing for vertical platforms' safe zone; rule of thirds; leading lines; frames within frames.
- Rack focus and a changing sharp plane that redirects attention with fixed framing.
- Push-ins on a realisation; pull-backs that reveal context; tracking shots that follow action.

## Tags

Framing read from a tile is **seen**. Movement is **inferred** from N frames, with the frame range, unless a perception row says how it was measured. Lens, sensor and camera model are usually **unknown**.

## Traps

If the subject grows but both reference points stay fixed, test blocking before proposing a push. Differential displacement supports a change of viewpoint or layered animation; uniform enlargement may equally be an optical zoom or a crop. Check a strip for a hidden join. Describe visible results before possible methods. Blur alone doesn't establish aperture, focal length, sensor or focus pulling.
