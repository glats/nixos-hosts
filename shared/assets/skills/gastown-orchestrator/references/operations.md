# Operations

Swarm state lives in `~/.local/state/gastown/swarm/<project>/`: `campaign.json` (memory), `notifications.jsonl`, `watch.json`, `ledger.jsonl` (tokens), `staging.git` (accepted branches), `gate-logs/`.

## Commands

| Goal | Command |
|---|---|
| Plan and run an intent (resumes if saved) | `gastown-run campaign start <p> "<intent>"`; a campaign declared in Nix starts only with `systemctl --user start gastown-campaign-<p>`, when the user asks |
| Pick items | `gastown-run campaign reply <p> "a c"` or `all` |
| Answer a Mayor question | `gastown-run campaign answer --question <id> <p> "<text>"` |
| Steer running work | `gastown-run campaign reply <p> "<instruction>"` |
| Status, tokens | `gastown-run campaign status <p>`, `gastown-run swarm usage <p>` |
| Approve an item you reviewed | `gastown-run campaign approve <p> <item> gastown/<bead>...` (refused unless the gate accepted every branch) |
| Add items for a new direction | `gastown-run campaign extend <p> "<direction>"` |
| Let it pick items that need no decision | `gastown-run campaign autopilot <p> on` (at most 3 active; `off` to stop) |
| Finish a blocked item whose branches the gate accepted | `gastown-run campaign retry <p> <item>` (mechanical; says so in the record) |
| Add accepted branches to the base by hand | `gastown-run campaign advance <p> gastown/<bead>...` |
| Stop (state kept) | `gastown-run campaign stop <p>` |
| One-off goal without a campaign | `gastown-run swarm run --goal "<text>" <p>` |
| Models alive before spending | `gastown-run swarm check <p>` |

Replies are queued as files and read by the supervisor on its next round (20 s plus the round itself); confirm in `campaign.json` instead of assuming.

## Notifications

| Title | Meaning |
|---|---|
| Campaign plan ready | Process, questions and items proposed; waits for the user. |
| Item started / verified | Goal sent / a gate-accepted branch exists. |
| Ready for review | A branch passed the checks; fetch it from `staging.git`. |
| Rejected `<bead>` | The gate refused the branch; logs in `gate-logs/<bead>`. |
| Item blocked | No verified result and no activity for 30 minutes, or a decision is missing. |
| Mayor (unverified) | A model claim, not a fact. |
| Accepted branches conflict | Parallel branches touch the same lines; merge by hand from staging. |
| Answer kept as a note | The answer matched no single question; resend with `--question`. |
| Provider limit on `<agent>` | The agent (or its one-word probe, every 30 min) hit a usage limit; it cools for 30 minutes. High severity: tell the user. |
| Agent unavailable: `<agent>` | The probe failed for another reason (end of life, 404, no login). |
| All providers are limited | Every worker agent is out; dispatch is paused. Critical: tell the user now. |
| Provider recovered on `<agent>` | The probe answers again; dispatch resumes when any agent is healthy. |

## Known traps

- `campaign start` and `swarm run` block until the unit ends (`--wait`); run them in the background and watch `notifications.jsonl`. Killing the client leaves the unit running.
- If every branch is rejected, suspect the gate environment before the workers: compare `gate-logs/<bead>/check-N.stdout` with the same check run in the gate's bwrap.
- To change checks of a campaign not declared in Nix, stop the swarm, edit `swarm.json`, reset blocked or running items to `selected` in `campaign.json`, remove stale failed entries from `watch.json`, and keep a backup.

- Boot dog and refinery escalations are Gas Town infrastructure noise.
- `swarm check` does not probe codex or claude agents (subscription quota).
- A monthly provider limit makes workers die right after launch with nothing in the pane, so the pane check never sees it. Only the probe does; the Mayor will blame the scheduler.
- `opencode:openai/<model>[:<effort>]` reads its login from the swarm's own agent home, never from the user's. Sign in once with `gastown-run swarm login <p> openai` (a browser step that belongs to the user), then `swarm check <p>`. Copying the user's credential would let two clients rotate one refresh token.
- A campaign declared in Nix (`home.gastown.campaigns.<p>`) is run only by `gastown-campaign-<p>.service`. Each start applies the chains of the active OpenCode profile and loads the provider tokens (sops keys, the Claude token from the OpenCode store). A hand start skips both: Claude then reports `Not logged in`, and the chains stay whatever `swarm.json` held. That is why `gastown-run` refuses `campaign start|exec`, `swarm run|up|chains` for it outside the service. Do not work around the refusal; tell the user what failed and propose a profile change. `docs/gastown.md` lists the mapping.
- The procedures below (changing chains, the Claude token by hand) apply only to campaigns not declared in Nix.
- Changing agent chains means editing `chains` in `swarm.json` with the supervisor stopped, then restarting it with a binary that knows the provider. Newer supervisors sync `town/settings/agents.json` each round and notify `Agent registry updated`. "Running" is proven by `swarm status` listing a working polecat, not by a live service.
- `opencode:anthropic/<model>` reads its login from the swarm's own agent home like `opencode:openai`: `gastown-run swarm login <p> anthropic` (a browser step that belongs to the user). Nix campaigns map Anthropic models to `claude:<opus|sonnet|haiku>` with the token the service supplies.
- A `claude:<model>` agent receives only `CLAUDE_CODE_OAUTH_TOKEN`, a subscription token (`sk-ant-oat...`), usually already in the OpenCode store (`~/.local/share/opencode/opencode.db`, table `credential`, label `Anthropic`, active). Never print, copy or commit it; check presence by length only. Without one anywhere, ask the user to run `claude setup-token`. For a campaign not declared in Nix, stop it (`campaign stop`, then wait until `systemctl --user list-units 'gts-<p>-*' --no-legend` is empty), back up `swarm.json`, change only `chains` (the user picks the models), remove `<state>/STOP`, and start it with the token only in the client environment: `CLAUDE_CODE_OAUTH_TOKEN="$(python3 - <<'EOF'` ... the sqlite read ... `EOF` `)" gastown-run campaign start --timeout 6h <p> '<resume text>'`. Then wait for `Agent registry updated`; proof of work is a working polecat in `swarm status`, a `ledger.jsonl` entry for the new agent and a new commit.
- A worker whose session died is recovered with `gt session start <rig>/<polecat> --issue <bead>` plus `gt nudge <rig>/<polecat> --mode=immediate --message '...'` (startup prompts are dropped, so the nudge is the real instruction), only when the user asks; never `gt polecat nuke`.
- An older `gastown-run` rewrites `campaign.json` without fields it does not know (for example `autopilot`); run the supervisor with the newest binary and check the flag after a handoff.
- `swarm init` cannot be repeated on an existing project; changing the Mayor means removing its state directory, only when nothing ran.
- A power loss mid-item leaves it `running` until it is marked blocked; resume with `campaign start` (a campaign declared in Nix: with its service, when the user asks), then reply to re-send it.
