---
description: Run the repository checks and a review, then present a reviewable summary before any commit
argument-hint: [slice or feature name]
---

Prepare delivery for: $ARGUMENTS

1. Run the repository's declared gate commands and report each command with its observed result. Never weaken, skip or edit a gate to make it pass.
2. Review the diff for correctness, security, unrequested changes and tests that prove nothing, grading findings P0 to P3, as `/review` does.
3. Present one summary: files touched, what changed, gate results, review findings, and open risks.
4. Ask the user before running `omp commit`. Never commit, push or open a pull request without an explicit answer.
