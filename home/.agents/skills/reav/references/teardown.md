# One reading, two outputs

Use [reav/1](evidence.md) for spelling and units. Fill `board.json` from the starter, referencing the ledger by ID. No layout code. `teardown.md` must work alone, with relative links and readable timecodes. Both carry the same content below, in the same rank and time order. Keep a single source for each fact; never invent metadata or publish working notes.

## 1 · What am I looking at?

Header from manifest: title, source, credit and stated license if supplied, duration, frame size, display aspect and fps. Name the form and **unit** and say why (e.g. panels rather than cuts because objects change within a locked frame). Give budget, overview count and spacing, closer-look count and ranges. Distinguish sampled coverage from playback. Use `form` for a short category (e.g. “Animated trailer”). Put the unit, reason, counts and compact list of ranges directly in `coverage` (one string), not the thesis or a “see below” reference. The builder may move pictures to another tab. Add a `closer` row for each kept detail picture, including every page of a strip, with the page’s own interval and a caption naming what to compare. Multiple pages still cost one look per request.

`summary` is one sentence: what the piece keeps doing, what it changes and what that lets the viewer follow. Write it last, using only supported findings. Avoid generic adjectives and claims about the maker's intentions.

## 2 · Style DNA

`choices` is **three to six distinct supported IDs**, strongest first. Rank by the damage removing a choice would do to the reading, then breadth of evidence. Prefer a repeat with one important exception over two near-identical observations. Use the claim title to name the device, evidence for the visible or measured difference, why for a bounded reading of its effect. Give precise spans, frame times where visual, paths, kind and confidence. A thumbnail without a time isn't a citation.

## 3 · Structure

`sections` partitions the whole runtime in order, including slates, holds and credits. Use the next start as the preceding end and exact duration for the last end. Name each by its job and distinguishing change, not 'part 2'. Use the closest defensible sample boundary; mark approximate timing once in coverage. Don't equate a proposed story beat with a detected cut.

## 4 · Further findings

Use these exact ledger lenses and display all six groups: **edit rhythm**, **camera and staging**, **colour and light**, **sound and music**, **type and graphics**, **writing and structure**. `findings` contains additional supported IDs only. Cross-reference a ranked ID where it already covers the lens. For an empty lens use a dash, not an invented observation. Keep the explanation of a material gap under unknowns. Include a supported claims table (ID, kind, confidence, time, claim and source paths); links or ID references can stand in for repeated prose.

## 5 · Make one like it

Follow [the recipe guide](recipe.md): a premise and length, one **carry** row per ranked choice (rule, make, check, free), one **look** row per picture class and one **sound** row per layer, the **toolbox**, the **build** order, then the **beat sheet** and **materials** on the new video's own clock. Each look and sound row sets the reference beside ours and states the gap; both outputs mark any gap but `none`. These are an agent's plan for new material, not factual claims about how the reference was made. When `recipe.json` was checked, the board and `teardown.md` show each carry row's rule results on the reference, the animatic and the made video, and each `verify.py` run with pass or fail per rule and claim and its scope line; the builder reads them from `verify.json`, so never retype them.

## 6 · What I could not tell

`unknowns` holds deduplicated open questions and limits: what the missing evidence prevents deciding and what would settle it. If none, say so. Say each caveat once in the teardown, not next to every claim. Do not restate rejected guesses, even as possibilities. Finish with **two counts**: supported rows by kind and all reviewed rows by verdict, including zeros. Use [audit](audit.md), not a hand count of cards or citations.

## Final read

Can a reader jump from the strongest choice to a specific moment and from there to a feasible instruction? Do the header and every section agree with the manifest and audit? Does every ranked choice have a carry row whose rule holds for the new subject and length, and can the build run in its order with the tools named? Reconcile IDs, times, steps and counts across both outputs after any change. Escape untrusted text, including Markdown table separators, links and HTML. Never embed the working ledger wholesale.
