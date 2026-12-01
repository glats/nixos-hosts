---
name: gastown-orchestrator
description: "Trigger: gastown, gastown-run, gt-bridge, native town, convoy, swarm, campaign, Mayor, polecat, orchestrate the swarm. Operate a running campaign for the user: read the status, answer what is already decided, ask only what is theirs."
license: Apache-2.0
metadata:
  author: "glats"
  version: "1.3"
---

## Activation Contract

Load when the user asks to start, steer, monitor, stop or resume a Gas Town campaign, or asks what one of its notifications means. A native town (the primary path) is driven with `gt-bridge` and `gt`; a legacy `gastown-run` campaign is driven with the transitional commands of `references/operations.md`. For a new project use `gastown-kickoff` first.

## Hard Rules

- Models are never authorities. An item is done only with a branch the trusted gate accepted after its goal was sent. Mail is labelled unverified; never report it as a result.
- Never print, copy or commit credentials; pass them by environment only.
- One campaign at a time per machine (about 5 GB peak). Never `pkill -f` a pattern that appears in your own command line.
- Never push, deploy, sign, spend or pick hardware: those decisions belong to the user.
- A native town is run only by its own unit (`gastown-town-<name>.service`). Never start the daemon by hand, never `gt up`, never `gt config`, never `gt polecat nuke`, never `gt sling --agent`, never edit the town state directory. Start, stop or restart it only when the user asks, with `systemctl --user start|stop|restart gastown-town-<name>`. The provider profile changes only through `home.gastown.providerProfile`, which the user decides; `nixos-build switch` stages it and the town keeps running until the user restarts it.
- A dispatched campaign is never re-planned. The tasks come from the ODD feature document through `gt-bridge dispatch`; the Mayor executes them as written.
- "Running" is not "progressing". Never say the workers are taking items without evidence of progress: a new bead status, a changed item count, a new accepted branch. A live unit with identical digests is idle.

Legacy campaigns (transitional, removed with the legacy code) keep their own rules: flags go before the project (`campaign answer --question ID <project> TEXT`; after the project they become part of the text and the answer is silently kept as a note), and a campaign declared in Nix (`home.gastown.campaigns.<p>`, unit `gastown-campaign-<p>.service`) is run only by that service: never `campaign start`, `campaign exec`, `swarm run`, `swarm up` or `swarm chains` for it, never edit `swarm.json` or `campaign.json`, never delete anything under its state directory, never `gt polecat nuke`.

## Provider Health (check on every observation)

For a native town run `gt-bridge status --state <town-state>`. It reads the systemd unit state, the applied provider profile against the declared one, the `gt` JSON and the town panes, and it names the provider error it finds (`usage limit`, `rate limit`, `429`, `Missing bearer`, `expired or was revoked`, `Not logged in`, `invalid x-api-key`). Report it in the first sentence, with the exact polecat and message. A `profile pending restart` line means the declarative profile is staged but not applied: the user restarts the town unit when ready. There is no silent failover, and you never change the profile yourself.

For a legacy campaign, compare the last two `Campaign digest` token totals and the `at` field of the last `ledger.jsonl` entry; the file modification time proves nothing because the file is rewritten without new usage. A worker marked `working` with no new commit is not progress: read its pane with `gt peek <rig>/<polecat> --lines 40`, where a quota shows as `Error: The usage limit has been reached`. If nothing moved while items are `running` or `selected`, or a notification says workers "die right after launch", run `gastown-run swarm check <p>` before anything else. A line `UNAVAILABLE ... usage limit` is a provider quota, not a scheduler fault. A `Provider limit on <agent>`, `Agent unavailable` or `All providers are limited` notification is the same alert. Do not wait for the user to notice, and do not accept a Mayor's explanation that blames the scheduler until `swarm check` is clean.

When a provider is out, report it and offer the choices; the user picks. For a native town the choices are: wait for the renewal, or change `home.gastown.providerProfile` in `hosts/<host>/home/default.nix` (profiles in `shared/opencode/providers-base.nix`), rebuild and restart the town unit. For a legacy campaign declared in Nix they are: wait for the renewal, or switch the host profile (`home.opencode.activeProviderName`), rebuild and restart the service. Propose; never change the profile, the chains or the campaign yourself. A worker without a login (`Missing bearer or basic authentication`, `Not logged in`) needs the user: the login is a browser step that belongs to them.

## Decision Gates

| Situation | Action |
|---|---|
| `Base ready` on a feature document | Hand it over with `gt-bridge dispatch --dry-run` first, then without it. The bridge creates the beads, the dependencies and the convoy; it never re-plans. |
| Convoy open, items still running | Report the convoy state and the polecat states. Nothing to decide. |
| Item `blocked` | Read the bead and its dependencies; answer with the missing decision instead of reselecting. |
| Repeated `Rejected <bead>` | Read the gate logs. The same mistake twice becomes a proposed rule (`odd-project` `references/correction-to-rule.md`), not a steering reply. |
| Branch edits a check, rule or tool configuration | Reject it and report it; never accept relaxed rules. The protected paths are the Delivery 0 list that `gt-bridge protect` enforces. |
| Provider limit or missing login | Report it at once, with the exact agent and message, then offer the choices above. |
| Question about custody, cost, hardware, publishing, release policy | Ask the user, one question at a time. |
| Campaign plan ready (legacy) | Read `campaign.json`: explain process, questions, items; the user chooses. |
| Question the user already answered (legacy) | Send it with `campaign answer --question`, quoting their words. |
| Item `blocked` (legacy) | Reply with the missing decision using `campaign reply`; do not reselect. |
| Items that depend on earlier code (legacy) | Warn: every item starts from the rig's main; accepted branches are not chained. |

## Execution Steps

1. Observe a native town: `gt-bridge status --state <town-state>`, `gt convoy list --json`, `gt mail inbox`.
2. Act with the native commands in `references/operations.md`.
3. Report phase, items by status, the provider errors found, and the one thing the user must decide.

## Output Contract

Lead with the state and the next action. Name every unverified claim as unverified. List only decisions that are the user's.

## References

- `references/operations.md` — native commands, state files and known traps, plus the transitional legacy `gastown-run` commands.
