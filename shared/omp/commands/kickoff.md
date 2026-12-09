---
description: Turn a rough title into a v1 slice with gates, asking only the high-leverage decisions
argument-hint: <title or rough idea>
---

Start a guided kickoff for: $ARGUMENTS

1. Read the repository's `AGENTS.md`, `README.md` and the nearest feature documents under `odd/tasks/` before asking anything.
2. Use `ask` for exactly four decisions, one at a time, each with a recommended default: usage and UX, data model, architecture, v1 slice boundary. Decide everything else and record it.
3. Write the v1 slice: acceptance criteria, an explicit not-now list, and the exact gate commands from the repository's own checks. For substantial work, put it in `odd/tasks/<feature>.md` with verbatim specs.
4. Do not edit source files in this command.
5. End by naming the exact next step: leave plan mode to continue on `default`, or run `/vibe` with the slice as the first directive.
