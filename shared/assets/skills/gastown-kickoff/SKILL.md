---
name: gastown-kickoff
description: "Trigger: new gastown project, gt-bridge, native town, kickoff, hand a repository over to Gas Town, choose checks and agents. Build the exact dispatch and hand-off commands with verified checks, agents and a ready feature document."
license: Apache-2.0
metadata:
  author: "glats"
  version: "1.2"
---

## Activation Contract

Load when the user wants to point Gas Town at a repository. The hand-off is the
feature document plus `gt-bridge dispatch`. After kickoff, operate it with
`gastown-orchestrator`.

## Hard Rules

- The town clones committed state only. Commit or tell the user what is left out.
- Every check must be offline, deterministic and pass on the base today. Run each one inside the gate's own isolation (bwrap, cleared environment, no network, no USER or HOME, PATH limited to the tool packages), not in an interactive shell: a check that passes in your shell can fail every branch there. Never use checks that need root, network, devices or a VM: workers cannot run them.
- Credentials come from the user's environment (provider keys from their shell, `CLAUDE_CODE_OAUTH_TOKEN` for claude agents). Never print them and never use API-key billing.
- Always protect the `check` entry point and every rule or tool configuration file it reads (linter, formatter, type checker, test runner settings). The gate rebuilds each branch from the worker's own files, so an unprotected rule can be relaxed instead of satisfied.
- The native town is declared in Nix: `linux/home/gastown-native.nix`
  (`home.gastown.providerProfile`, `home.gastown.towns.*`), the
  `gastown-town-<name>.service` unit and the refinery gates that call
  `gt-bridge protect`. The provider profile is declarative; the town runs only
  when the user starts its unit.
- A dispatched task declares its order in the ODD `Depends:` field, and the feature
  document replaces the free-form intent: Gas Town executes the tasks as written and
  never re-plans them.
- Prefer one stable project `check` entry point, letting rules grow inside the
  repository, over a list of individual tool commands.

## Decision Gates

| Need | Choice |
|---|---|
| Planning quality | Strong Mayor (`opencode:anthropic/claude-opus-5-5`, `claude:opus` or `claude:sonnet`); it only plans and dispatches. |
| Volume | Workers `opencode:ollama-cloud/<model>`, fallback list in order; one low-tier agent per provider (`opencode:anthropic/...`, `opencode:openai/...`, `opencode:ollama-cloud/...`) keeps work moving when one limit is hit. |
| Cheap roles | Witness, refinery and deacon use the last worker model: keep it cheap. |
| Work to hand over | The ODD feature document with one `Depends: T1, T2 \| none` field per unchecked task; the plan is the document, not a prose intent. |
| Files the user is editing | `--protect <path>`; the gate rejects branches that touch them. For a native town the same list is the `--protect` list of `gt-bridge protect`. |
| Resources unknown | The feature document must tell the Mayor to ask the user before assuming any. |

## Execution Steps

1. Check the repo state and find the existing `check` entry point, test and lint commands. A project without a harness gets one first through `odd-project` (Delivery 0); do not start a feature campaign on bare checks.
2. Validate each check in a clean clone under the gate's isolation; set missing variables inline, ask for missing tools on the gate's `PATH`, and drop checks that still fail.
3. Write the feature document through `odd-project`: the specs, the tasks and one `Depends:` field per unchecked task. The document is the plan Gas Town receives.
4. Read the hand-off plan: `gt-bridge dispatch --state <town-state> --repo <repo> --doc <feature-doc> --base <branch> --dry-run`. It prints the beads, the dependencies, the convoy and the tasks to sling.
5. Hand over: the same command without `--dry-run`. It creates the beads, the dependencies and the convoy, then exits; the campaign runs on its own from there.

## Output Contract

One copy-paste command block, the list of checks with how each was verified, the protected paths, and what the checks do not prove.
