# Tiered orchestration

This mode is opt-in. The agent uses it only when you ask for it in the session,
for example "modo por niveles", "tiered mode" or "arma la base". Without that,
the model you picked does the whole job and never stops to ask you to compact or
switch models.

A big-tier model builds the base of the work and acts as its inspector. A
mid-tier model executes it. You bring the inspector back whenever the work may
be going off track. The feature document is the bridge between the two tiers,
and the context is kept small so every switch is cheap.

| Tier | Models | Job |
| --- | --- | --- |
| Big | `claude-opus-5-5` (`gpt-6-astra` when Claude is out) | Orchestrator only: write the feature document, then inspect that the work stays on track |
| Mid | `claude-sonnet-5-5` or `gpt-6.1-sol` | Orchestrator while executing the tasks |

The big tier only ever runs as the orchestrator. Every subagent (explore,
worker, verify, review and judgment roles) runs on the mid tier or below, even
while the big tier is orchestrating.

Your part is three actions: **compact, switch model, decide when to call the inspector**.
The agent proposes the hand-off, keeps the log current and follows the document.

## New work

1. Open a session in the herdr worktree. It starts on the big tier.
2. The big tier delegates mapping to the explore subagent (mid tier or below),
   decides, and writes `odd/tasks/<feature>.md`: specs quoted
   verbatim, tasks, and the log.
3. The agent says the base is ready and proposes the hand-off.
4. Compact, then switch to the mid tier in the model picker.
5. The mid tier runs the tasks one by one until the feature is done.

## Work already in progress

1. Resume the session, or open a new one if the old one is very large.
2. Compact first.
3. Pick the tier from the state of the base:

| Base state | Tier |
| --- | --- |
| Solid; only tasks remain | Mid tier resumes at the next unfinished task |
| Outdated, or the work drifted | Big tier reads the document and log, fixes the base, hands back |
| No feature document exists | Big tier writes it from what exists before anything else |

## Calling the inspector

The big tier comes back to inspect, not to take over the execution. It compares
the work done against the specs and the log, corrects the base, and hands back.

Call it when the mid tier:

- repeats a mistake you already corrected;
- fails the same verification twice;
- proposes work the specs do not ask for;
- loses track of the task it is on.

Then:

1. Tell the agent what is wrong. It writes your correction verbatim into the
   document `## Log` first, because anything left only in the chat is lost.
2. Compact.
3. Switch to the big tier. It reads the document, checks the finished tasks
   against the specs, fixes the base and proposes the hand-off back down.

You can also call it without a symptom, for example after a few finished tasks,
as a routine check that nothing drifted.

## Rules of thumb

| Rule | Why |
| --- | --- |
| Always compact before switching | The new model rereads only the summary, not the whole history |
| Keep the context near 200k | Very large contexts (400k-800k) cost quota on every turn and dilute focus |
| Corrections go into the log | The document is what survives compaction and switches |
| The big tier plans and inspects, it does not execute | Running tasks on the scarce tier wastes it; its value is keeping the work on track |

## Role models

One profile per environment, all built with the same rule: big-tier
orchestrator, mid-tier-or-below subagents, verify from another family than the
worker.

| Profile | Orchestrator | Explore | Worker | Verify, review, judges |
| --- | --- | --- | --- | --- |
| `personal` | `claude-opus-5-5` | `deepseek-v4-pro` | `minimax-m3.1-flash` | `gpt-6.1-sol` |
| `personal-degraded` | `claude-opus-5-5` | `claude-sonnet-5-5` | `claude-haiku-5-5` | `claude-sonnet-5-5` (same family: no other provider) |
| `work` | `claude-opus-5-5` (Anthropic) | Copilot `claude-sonnet-5.5` | Copilot `claude-haiku-5.5` | Copilot `gpt-6.1-sol` |

`gpt-6-luna` is not used for worker or explore.

`personal-degraded` is the only fallback profile: switch a personal host to it
when OpenAI and Ollama are both out of quota, and back to `personal` when they
return. There are no per-provider profiles; Anthropic is the only provider that
covers every role on its own.

## Gas Town

Gas Town is driven from OpenCode, never by hand. The big tier builds the base and
announces `Base ready`; from there there are exactly two hand-offs:

- **mid tier** for short interactive work that finishes inside the session;
- **`gt-bridge dispatch`** for a multi-day campaign. The hand-off is deterministic:
  it turns the unchecked tasks of the feature document into Gas Town beads and a
  convoy, then exits. Every unchecked task must carry an explicit
  `Depends: T1, T2 | none` field, because that field is the only thing the
  dispatch reads; a task without it fails the dispatch closed.

The big tier comes back as inspector when the specs drift or a convoy stalls. It
corrects the document and hands back down; it does not re-plan the campaign.

Models and providers for the native towns come from one declarative option,
`home.gastown.providerProfile`, which defaults to
`config.home.opencode.activeProviderName` and is shared by every native town.
There is no per-campaign chain and no silent failover: change the option, run
`nixos-build switch`, and `gt-bridge status` reports `profile pending restart`
until you restart the town yourself.

The legacy campaigns (`maquilinux`, `reimbursement`) still work the old way: their
chains are rendered from the active OpenCode profile by
`linux/home/gastown-campaigns.nix` (`chainsFromProfile`, `mayorTier`), with the
Mayor on the mid tier (or the big tier with `mayorTier = "big"`) and the polecats
on the low tier. A provider limit moves the polecats to the next provider on the
same tier. Every legacy Gas Town agent runs through OpenCode
(`opencode:openai/...`, `opencode:ollama-cloud/...`), except Anthropic, which runs
through Claude Code (`claude:opus`, `claude:sonnet`, `claude:haiku`) because the
stored subscription token only works as a Bearer token that Claude Code sends and
the swarm's OpenCode agents do not. That whole path is transitional and goes away
with the legacy campaigns; the declarative profile is the one that stays.

## Status

Active on `rog` after `nixos-build switch`:

| Part | Where |
| --- | --- |
| Orchestrator rule: hand-off announcements, log before switching | `shared/rules/tiered-orchestration.md` |
| New sessions start on the profile orchestrator | root `model` in `shared/opencode/runtime-config.nix` |
| Compaction near 200k on 1M-window models | `home.opencode.compactionBuffer = "80%"` in `hosts/rog/home/default.nix` |
| Haiku worker and fix agent | `personal-degraded` in `shared/opencode/providers-base.nix` |
| Gas Town model and provider for the native towns | `home.gastown.providerProfile` in `linux/home/gastown-native.nix` (not written yet) |
| Legacy Gas Town chains from the profile (transitional) | `linux/home/gastown-campaigns.nix` |

Profiles are per environment: `personal` (Anthropic, OpenAI, Ollama) on t14,
samsung and thinkcentre; `personal-degraded` (Anthropic only) on rog while the
other quotas are exhausted; `work` (Anthropic orchestrator, Copilot subagents)
on macm5. Every host gets the rule and the root `model`; only rog sets the
compaction buffer.
