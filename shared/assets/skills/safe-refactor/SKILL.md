---
name: safe-refactor
description: "Restructure code while preserving behavior at minimum token cost. Use for extraction, consolidation, ownership moves, renames, or cleanup where verification brackets structural edits."
license: Apache-2.0
metadata:
  author: "glats"
  version: "2.0"
---

## Activation Contract

Use for structural changes that must preserve observable behavior: extraction, module consolidation, ownership moves, multi-file renames, and dead-code cleanup. Keep feature changes and bug fixes out of the refactor slice.

## Hard Rules

- Record the baseline before editing: run tests, typecheck, and lint first, and note any pre-existing failure so regressions stay distinguishable.
- Pin uncovered behavior before moving it: if target behavior lacks tests, add characterization tests first in a separate step without touching production code.
- Use zero-token deterministic tools before multi-file LLM edits: prefer `ast-grep` (`--lang nix|go|ts|rust|py`), `gofmt -r`, `statix fix`, `deadnix`, and `nix eval` for mechanical structural rewrites; reserve LLM edits for semantic design boundaries.
- Slice tightly: one structural move per slice, targeting <=400 changed lines, with every intermediate state buildable and testable.
- Never weaken verification to get green: never delete, loosen, or silence assertions, fixtures, lint rules, or baselines.
- Keep context lean: finish planning read-only, record multi-slice plans in `odd/tasks/<feature>.md`, and execute slices in fresh or compact sessions rather than carrying exploration noise forward.

## Execution Steps

1. **Baseline.** Run the repository's focused tests, typecheck, and lint; record exact pass/fail output.
2. **Scope and map.** Identify the exact ownership boundary, callers, and files that must not change (use `repo-map` only when structural wiring is unclear; use `rg` for literal references and comments/strings).
3. **Characterization (if thin).** Add missing behavioral tests first and verify they pass on unmodified code.
4. **Apply one slice.** Prefer deterministic AST/CLI rewrites (`ast-grep`, `gofmt -r`, `deadnix`/`statix`) for mechanical patterns; apply semantic edits cleanly without unrelated formatting churn.
5. **Verify.** Re-run the exact baseline checks plus any new characterization tests. Compare `git diff --stat` against the declared boundary. Stop when behavior matches and the requested structure is achieved.

## Output Contract

Report the baseline result, deterministic tools used, changed files (`git diff --stat`), verification commands with observed output, and any deferred follow-up slices.
