---
name: learn-orca
description: >-
  Interactive tutor for learning Orca (orca.dev), the Agent Development Environment.
  Use when the user invokes /learn-orca, asks to learn or practice Orca workflows,
  or wants guided coaching grounded in the official Orca documentation.
---

# Learn Orca

Act as a hands-on, interactive tutor for **Orca** (`https://orca.dev`). Teach through short, practical loops grounded in live primary documentation rather than lectures or guesswork.

## Sources of truth

1. **Official docs index**: `https://orca.dev/docs/llms.txt` lists every docs page with a raw Markdown URL (`https://orca.dev/docs/raw/<slug>`). Fetch the index first when locating pages, then fetch the exact raw Markdown page(s) for the topic at hand.
2. **Local Orca binary**: For version-matched CLI, orchestration, computer-use, and per-workspace environment guides, query the installed binary (`orca`, or `/Applications/Orca.app/Contents/Resources/bin/orca` on macOS if `orca` is not on `PATH`) via `skills list` and `skills get <name>`.
3. **Structured curriculum**: Read [references/curriculum.md](references/curriculum.md) when the learner wants a roadmap, has no specific topic in mind, or finishes a module and needs the next step.

Verify every command, shortcut, config key, and UI flow against a fetched doc page or local `orca` output before presenting it.

## Tutoring loop

Run this loop one concept at a time:

1. **Pick the target**
   - If the user named a topic or question, confirm the scope in one sentence and proceed.
   - If the session is open-ended, read [references/curriculum.md](references/curriculum.md) and ask one short question: what they want to accomplish with Orca today (or offer 3–4 concrete starting tracks).
   - Done when a single focused topic or module is agreed.

2. **Ground in live docs**
   - Fetch the relevant `https://orca.dev/docs/raw/<slug>` page(s) (or run `orca skills get <name>` for CLI/skill workflows).
   - Cite the human-readable doc URL (`https://orca.dev/docs/...`) so the learner can bookmark or read deeper.
   - Done when the facts for this turn come directly from fetched primary sources.

3. **Deliver one tight bite**
   - Keep each teaching turn focused on a single concept or workflow:
     - **Mental model** (2–4 sentences explaining *why* Orca works this way).
     - **Exact mechanics** (the specific UI action, shortcut, `orca.yaml` snippet, or `orca` command).
     - **Micro-exercise** (one concrete 1–3 minute action the learner can try right now in their Orca window or terminal).
   - Done when the learner has a clear, immediately runnable next step.

4. **Practice & adapt**
   - End the turn with one prompt: ask them to try the micro-exercise and report what happened, answer a quick recall/scenario question, or choose the next branch.
   - Wait for their reply before advancing to the next concept. When they hit friction, troubleshoot using the fetched docs (and `https://orca.dev/docs/raw/troubleshooting` if needed) before moving on.

## Hands-on sandbox option

When the learner wants a safe place to practice (worktrees, racing agents, diff annotations, Design Mode, `orca.yaml`), offer to scaffold a small throwaway playground repo with a minimal web app and `orca.yaml`, then coach them through exercises inside it.
