# Personal project delivery workflow on rog

Operational runbook for taking a personal project (`maquilinux`, `reimbursement-web`, or any new
one) from a rough title to a reviewable delivery on `rog`. It reuses the existing stack and adds
no new tooling: `agy` plans, `opencode` + `gentle-ai` (ODD, subagents, review, `judgment-day`)
delivers small and medium work, and Gas Town (`gt-bridge dispatch`, `home.gastown.towns.*`) runs
pre-sliced, check-backed work in the background.

Related records: `odd/tasks/rog-project-delivery-evolution.md` (this plan), Engram `#5788`
(agent-direction-plan: Antigravity plans, OpenCode implements, Gas Town in reserve) and `#5755`
(gated autonomy: gates declared before the first write, stop only on a real decision), and
`docs/gastown.md` for the command reference.

## Friction audit

| Friction | Cause | Fix in this runbook |
| --- | --- | --- |
| "There is never a delivery" | Work starts from a title with no v1 boundary, so nothing is ever "done". | Interview below ends in one v1 slice with a runnable check. |
| User is asked everything, or nothing | No rule for which decisions are the user's. | Only four decision classes reach the user (see Interview). |
| Gas Town idle | Handing it unshaped titles; it needs checks and a gate. | Routing rule below: it only gets pre-sliced, check-backed work. |
| Manual provider switching on 429 | Quotas differ per subscription. | Out of scope here; tracked by T2/T4/T6 of the plan. |
| Handoff loses context between `agy` and `opencode` | Plan lives in chat. | The interview result is saved as an ODD feature document, the single source both read. |

## 1. Title to v1 slice: the 10-minute interview

Run it with `agy` (planning) or `opencode`. Input: a title and nothing else. Output: one ODD
feature document, `odd/tasks/<project>-<slice>.md`, with specs that quote the answers verbatim.
The agent asks one question at a time and proposes a default for each, so the user can answer
with "yes".

1. **Usage (about 3 min).** Who uses it, what is the first thing they do, what does success look
   like on screen or in the terminal? Result: one user story and one acceptance example.
2. **Data model (about 3 min).** Entities, who owns them, what must never be lost, what can be
   rebuilt. Flag any migration or persisted-format change: that is a high-risk item.
3. **Architecture (about 2 min).** Stack, where it runs (`rog`, container, Nix module), auth, and
   external services. Reuse what the repository already uses before proposing anything new.
4. **V1 slice boundary (about 2 min).** The smallest vertical slice that is demonstrable end to
   end, and an explicit not-now list.

The agent decides everything else (naming, file layout, libraries inside the chosen stack,
test structure) and records it in `## Log`. It stops for the user only on:

- a usage or UX choice with no safe default,
- a data-model choice that is hard to undo,
- an architecture choice that adds a service, dependency or external account,
- a v1 boundary change.

Before the first source write it states the acceptance criteria and the exact gate commands
(focused tests, repository lint, build or type check already installed in that repo), per the
gated-autonomy rule. Gates are never weakened to pass.

## 2. Routing rule: where the work runs

| Work shape | Route | Why |
| --- | --- | --- |
| One understood change, any number of files | `opencode` inline | Cheapest; `gentle-ai` ODD applies. |
| Medium feature, several steps, one reviewable delivery | `opencode` + `gentle-ai` with gated autonomy, subagents only for a named reason | Keeps review and `judgment-day` available. |
| Planning, discovery, architecture options | `agy` | Used for plans; its output is saved into the feature document. |
| Slice already cut into tasks, each with a runnable check, several hours or more, unattended | Gas Town | Its gate only closes a task on passing checks. |

Gas Town entry test, all must hold: the feature document exists with explicit `Depends:` on every unchecked
task and a Delivery 0 check; every task has at least one deterministic check; the repository has a
declared town under `home.gastown.towns.*`; the user does not need to be present. If any fails, stay in
`opencode`.

Background hand-off (see `docs/gastown.md`; read the plan first with `--dry-run`):

```sh
gt-bridge dispatch --dry-run --state <town-state> --repo <repo> --doc odd/tasks/<feature>.md --base <branch>
gt-bridge dispatch --state <town-state> --repo <repo> --doc odd/tasks/<feature>.md --base <branch>
gt-bridge status --state <town-state>
```

The bridge turns unchecked tasks into beads, dependencies and a convoy, then exits; Gas Town does not
re-plan. Starting a town (`gastown-town-<name>.service`) stays a user action.

## 3. How deliveries and questions reach the user

Foreground (`opencode` / `agy` / `omp`): the agent runs the declared gates, then returns the diff plus
observed gate results in one message. It asks at most one question at a time and waits.

Background (Gas Town): read progress with `gt-bridge status --state <town-state>` (systemd state,
convoy and per-town pane capture). A blocked bead or an architectural question surfaces there; answer it
in the town's Mayor session, then let the convoy continue. The big tier stays the inspector: when specs
drift or a convoy stalls it corrects the feature document and hands back down.

Rules for a clean interruption: the user answers only in the four decision classes above; a
blocked item waits and independent items continue; nothing is merged, pushed or activated
without the user.

## 4. Per-delivery checklist

1. Feature document exists with verbatim specs and tasks that carry `Depends:`.
2. Gates stated before the first write.
3. Gates pass and are observed, not assumed.
4. Final diff and gate evidence handed to the user.
5. The user decides on commit, push, PR and activation.

## Open points (closed in the plan log)

- Automatic failover across subscriptions: T2/T4 (`omp` pilot) and T6 (router study).
- `agy` to `opencode` planning bridge over ACP/MCP: T3.
- Final role split and roadmap update: T7.
