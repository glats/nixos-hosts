---
name: odd-project
description: "Trigger: odd-project, project-wide ODD, guiar proyecto, desarrollar proyecto. Understand the project and guide the user from discovery to verified deliveries."
license: MIT
metadata:
  author: "glats"
  version: "1.5"
---

## Activation Contract

Use when guiding a user through developing a whole project with ODD.
Understand how the project works before planning implementation. Treat the
product as the scope, not its first delivery. Skip isolated small changes.

## Hard Rules

- Inspect existing vision, roadmap, logbooks, repository policy and Git state
  first. Reuse authoritative documents; never create competing task ledgers.
- Preserve original intent and history. Quote user requirements verbatim; label
  assumptions. Never silently convert OpenSpec or mark inherited work complete.
- Keep one parent roadmap for direction, capabilities, dependencies and delivery
  boundaries. Give each selected feature one owner document for tasks and proof.
  Epics describe coverage, not parallel work queues.
- Expand only the next selected delivery or feature. Name future capabilities
  without empty task files, speculative implementation or a giant backlog.
- Use ODD for direction and continuity, and the agent with its subagents for
  discovery, guidance, orchestration and implementation. The user owns product
  decisions. Never hardcode model choices.
- Link task IDs to feature tasks; retain one acceptance ledger. Verify current
  capabilities; do not copy stale CLI recipes.
- Plans, checkpoints, memory and passing tests grant no permissions. Preserve
  repository rules and separate user acceptance from technical verification.
- Quality lives in deterministic checks, not prose. Every project, in any
  language, has one stable `check` entry point and protected rule files before
  workers write features. Prose instructions are the last resort for what no
  check can express.

## Decision Gates

| Situation | Action |
| --- | --- |
| Existing plan covers the product | Extend it; retain stable IDs and links. |
| Only a first slice is documented | Add a parent map linking that slice without rewriting its history. |
| Scope or acceptance needs a product choice | Ask one focused question and wait. |
| Finished work leaves decisions for the user | Read them, brief, and close them one by one with the native question tool: `references/decision-review.md`. |
| Evidence is missing or contradictory | Mark affected work pending; preserve both accounts. |
| A delivery's checks fail or cannot run | Report the blocker; do not silently replace or weaken checks. |
| Work shows no progress, workers die at launch, or a provider limit appears | Name the quota or auth error you observed, tell the user first, then offer waiting or other models; never report idle work as running. |
| Memory is unavailable | Keep local continuity and mark the mirror pending. |
| No harness yet, or it cannot express "done" for the next delivery | Make or extend the harness first (step 3); do not start feature work on it. |
| User corrects a delivery, or the gate rejects the same mistake twice | Turn it into a rule: `references/correction-to-rule.md`. |

## Execution Steps

1. Discover users, goals, terminology, real workflows, inputs, outputs,
   exceptions and constraints from existing documents, code and user examples.
   Trace a representative case end to end. Distinguish evidence from assumptions;
   research named gaps and ask one consequential question at a time. Explain
   your understanding in plain language; resolve material uncertainty before build.
2. Map product → delivery → feature → next task/decision. Use `odd/roadmap.md`
   and `odd/tasks/<feature>.md` only when no authoritative equivalent exists.
   Define delivery acceptance as an observable user outcome.
3. Discover the harness as Delivery 0, whatever the language. Once the stack is
   chosen, research its strict tooling with documentation tools (formatter,
   linter, type or evaluation check, test runner, architecture and import
   boundaries) and ask the user only the real choices: patterns to forbid,
   module boundaries, strictness that costs speed. Deliver one stable `check`
   entry point that runs all of it offline, dependencies already committed,
   plus the list of rule and entry-point files to protect. Acceptance: `check`
   passes on the base inside the gate's isolation and fails on a deliberate
   violation of each rule with a message that names the root-cause fix.
4. Record selected requirements, dependencies, checks and task IDs using the
   active ODD feature format. Every unchecked task carries an explicit
   `Depends: T1, T2 | none` field so the execution order is explicit. Guide the user toward the
   smallest useful delivery, explaining tradeoffs and acceptance. Keep future
   work named but unexpanded.
5. Check existing state before starting. Prepare the implementation brief from
   agreed workflows, non-goals, protected paths, dependencies and acceptance;
   verify checks in the actual gate environment. Preserve model/cost choices
   and obtain missing execution consent before starting.
6. Execute the base task by task in the current harness (`omp`, `opencode` or
   `agy`), delegating one bounded unit per subagent. Record each task's outcome
   and check evidence in the `## Log`.
7. Operate authorized work continuously: inspect task state and gate
   evidence, answer technical questions from established decisions, and bring
   only unresolved product or consent decisions to the user. Present a usable
   delivery with a concrete review walkthrough; gate acceptance is not user
   acceptance. Close the open decisions interactively, one question at a time
   (`references/decision-review.md`). Record feedback and carry it into the next selected work, as a rule
   whenever it can be one (`references/correction-to-rule.md`).
8. Maintain a named current checkpoint: completed work and evidence, active
   selection, pending decisions, exact next safe step, retained scope,
   authorization limits, Git branch/commit, task IDs and recovery locations.
9. Log scope corrections verbatim; change only affected requirements and reopen
   their tasks. Resolve incidents without losing the original objective.
10. Mirror canonical documents when project memory is available. Discover its
   project identity, store full content and locator, then read back both copies
   before claiming synchronization. Never overwrite a conflicting mirror.
11. Resume by reconciling checkpoint, documents, memory and Git state.
   Reuse valid evidence; do not redo finished work or infer acceptance from tests.

## Output Contract

Explain what the project does, the selected delivery, what checks have actually
verified, what the user can try, and the next step or real decision. Include the
checkpoint locator; label unverified claims, pending checks and mirrors honestly.
