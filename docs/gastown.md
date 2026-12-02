# Gas Town on rog

Gas Town runs natively, with one owner per decision: OpenCode builds the base,
Gas Town executes it, Nix owns the declarative configuration. The legacy
`gastown-run` campaigns still run on this host and stay untouched until they are
retired.

**The native path described below is the target, not the running system.** Apart
from the pinned packages and the legacy GC roots, none of it exists on this host
yet. Treat it as a design until the end-to-end smoke run passes.

## Status

| Piece | State |
| --- | --- |
| `gt` 1.2.1 pinned at `466aa41c` (`gastownhall/gastown`), `bd` 1.0.5, `dolt` 2.6.0 | Available today (`pkgs/gastown`, `pkgs/beads`, `pkgs/dolt`); the `gt` wrapper puts `bd`, `dolt`, `git` and `tmux` on `PATH` |
| Legacy campaigns `maquilinux` and `reimbursement` | Declared in Nix for `rog` (`maquilinux` autostarts, `reimbursement` has `autostart = false`); untouched until the legacy path is retired |
| Legacy GC roots under `~/.local/state/gastown/legacy-gc-roots/` | Registered (T0); refresh them before any manual `nix-collect-garbage -d` |
| OpenCode `deny` guardrails and the RTK `gt` exclusion | T4 — not in place yet |
| `gt-bridge` (`protect`, `dispatch`, `status`) | T5 — not written yet |
| `home.gastown.providerProfile`, `home.gastown.towns.*`, `gastown-town-<name>.service`, `gt-bwrap-exec` | T6 — not written yet |
| Live end-to-end smoke run | T6b — needs T4 + T5 + T6 and your explicit quota approval |
| Legacy removal, `gt` in `nixos-build upgrade` | T7 / T8 |

## Target architecture

### One owner per responsibility

| Responsibility | Single owner | Mechanism |
| --- | --- | --- |
| Planning ("base ready") | OpenCode (big model) | Writes the ODD feature document (`## Specs`, `## Tasks` with an explicit `Depends:` field, Delivery 0 `check` + protected paths) and hands off to `mid tier` or `gt-bridge dispatch`; the Mayor never re-plans |
| Handoff OpenCode → Gas Town | `gt-bridge dispatch` + OpenCode skills | Fast-forwards `origin.git` from `repo` (fails closed on divergence), reads only the explicit `Depends:` field, creates `bd` beads + `bd dep add` + `gt convoy create --merge mr` + `gt sling --no-convoy` for ready beads, then exits |
| Execution and dependency order | Native `gt` daemon + polecats | One foreground `gt daemon run`; its heartbeat keeps Deacon, Witness, Refinery and Mayor alive (`internal/daemon/daemon.go:853-946`). `gt up` is not used, so there is no dual-daemon race |
| Merge gate and protected paths | Native `gt` refinery + read-only `gt-bridge protect` | Refinery reads `merge_queue` from `<rig>/config.json` and runs the declared `checks` (`pre-merge`) and `gt-bridge protect` (`post-squash`) |
| Sandbox isolation | `gt-bwrap-exec` (wrapper on `PATH`) | Wraps every role in `bwrap` without `TMUX`, `SSH_AUTH_SOCK` or the host `$HOME`; pins `HOME` and all `XDG_*`; mounts `polecat-odd.md` read-only |
| Tmux socket and cgroup lifecycle | systemd unit (`TMUX_TMPDIR`) + native socket derivation | Each town sets `TMUX_TMPDIR=<state>/tmux` and leaves `GT_TMUX_SOCKET` unset, so `gt` derives a unique per-town socket from the town path (`internal/session/registry.go:125-133`); `KillMode = "control-group"` keeps the server inside the unit |
| Model and provider selection | Nix (`home.gastown.providerProfile`) | Synced on every start, after `gt doctor --fix`, into `town/settings/config.json` (`role_agents`, `disabled_patrols`) and `agents.json` (`env.OPENCODE_CONFIG_CONTENT`); `Unit.X-RestartIfChanged = false` keeps running polecats alive across `switch` |
| Credentials and secrets | systemd + sops + the shared `agent-home` | `OLLAMA_API_KEY` and `NVIDIA_API_KEY` from sops; `CLAUDE_CODE_OAUTH_TOKEN` only for an `anthropic/*` profile; OpenAI OAuth lives in the isolated `agent-home`; missing required auth exits 78 |
| Observability and failure surfacing | `gt-bridge status` (read-only) | systemd state plus `applied-spec.json`, `gt` JSON, and per-town tmux pane capture plus `.events.jsonl` / journal |
| Lifecycle and town hygiene | systemd (`gastown-town-<name>.service`) | Strict order: init if missing → `gt doctor --fix` → Nix declarative sync (Nix wins) → credential preflight and `applied-spec.json` → `gt dolt start` → `exec gt daemon run`; `gt down --quiet` on stop |
| Agent guardrails | OpenCode permissions + RTK exclusion + launcher cgroup check | `deny` rules, `exclude_commands = ["gt"]` in `~/.config/rtk/config.toml`, and a `/proc/self/cgroup` unit-name check |

### Two stages: OpenCode builds the base, Gas Town executes it

The first stage is the existing `Base ready` workflow: a big-tier model explores,
settles the open decisions and writes the feature document with verbatim specs,
tasks and checks. Delivery 0 contributes the `check` entry point and the
protected paths that the native refinery later enforces. `/goal` is optional here
and scoped to this interactive stage — it is never expected to stay alive for
days.

From `Base ready` there are exactly two hand-offs:

- **mid tier** — short interactive work that finishes inside the session;
- **`gt-bridge dispatch`** — a multi-day Gas Town campaign. The hand-off is
  deterministic: the bridge syncs the mirror, turns the unchecked tasks into
  beads with their dependencies and a convoy, and exits.

The big tier comes back as **inspector** when the specs drift or a convoy
stalls. It corrects the document and hands back down; it does not re-plan the
campaign.

### The ODD task syntax the bridge reads

Every unchecked task carries an explicit dependency field:

```text
- [ ] T3 | S1, S2 | Depends: T1, T2 | Document the target architecture
- [ ] T4 | S2 | Depends: none | Add the OpenCode deny rules
```

`gt-bridge dispatch` reads **only** the `Depends:` field. If an unchecked task
omits it, the dispatch fails closed. Free-form `Status:` prose (for example
`pending (after T1-T4)`) is not parsed and never causes a failure. `Depends: none`
means the task has no predecessor.

### The bare mirror: how work leaves and comes back

`~/.local/state/gastown/towns/<name>/origin.git` is a bare mirror of your
repository. `gt rig add` points at `file://<state>/origin.git`, so the refinery
never touches your live checkout.

Before a new convoy, the dispatch compares `repo` with `origin.git`:

- if `origin.git` is an ancestor of `repo`'s base branch, it fast-forwards the
  mirror, so the new convoy sees your latest "base ready" commits;
- if `origin.git` holds unpulled Gas Town commits, it fails closed and prints the
  exact `git fetch` / review command, so accepted work is never overwritten.

Pulling verified results back is manual and explicit:

```sh
git -C <repo> fetch ~/.local/state/gastown/towns/<name>/origin.git <baseBranch>
git -C <repo> log HEAD..FETCH_HEAD
```

### The shared agent home

All native towns share one isolated home, `~/.local/state/gastown/agent-home`.
`HOME`, `XDG_DATA_HOME`, `XDG_CONFIG_HOME`, `XDG_STATE_HOME` and
`XDG_CACHE_HOME` are pinned inside it, in the sandbox wrapper and in the
one-time login, so a host `XDG_*` override can never leak in and the desktop
OpenCode database (`~/.local/share/opencode/`) is never touched. The OpenAI
sign-in happens once, through that pinned environment; the launcher command for
it is still to be named in T6.

The smoke run exercises two concurrent polecats against the same `agent-home` to
catch OAuth or SQLite refresh races. If a race appears, the fallback is a
per-town `agent-home`.

### Model and provider selection

`home.gastown.providerProfile` is the single knob. It defaults to
`config.home.opencode.activeProviderName` and every native town inherits it. You
change it in one line, run `nixos-build switch`, and:

- running polecats are **not** killed: the unit sets `Unit.X-RestartIfChanged =
  false`, which Home Manager's `sd-switch` reads in `[Unit]` (in `sd-switch`,
  `src/unit_file.rs:121-130`, where `false` keeps the old unit running);
- the new profile is staged but not applied: startup writes
  `<state>/applied-spec.json`, and `gt-bridge status` prints `profile pending
  restart` while it differs from the declared unit spec;
- you restart the town yourself when you are ready:
  `systemctl --user restart gastown-town-<name>`.

There is no silent runtime failover. A missing credential or auth fails fast at
startup with `exit 78` and no systemd retry loop. A runtime quota or worker
failure is surfaced explicitly by `gt-bridge status`.

### Guardrails, and what they really stop

Open the application repository in OpenCode, not a location inside
`~/.local/state/gastown/`. From inside that state directory, OpenCode can pass
project-relative edit paths that do not carry the Gastown prefix, so the static
edit rules cannot identify them.

| Mechanism | What it stops | What it does not stop |
| --- | --- | --- |
| OpenCode `deny` rules (`shared/opencode/permissions.nix`, T4) | Ordinary agent mistakes: `gt sling *--agent*`, `gt config *`, `gt up*`, `gt daemon` / `down`, `gt polecat nuke`, mutating `gastown-run`, mutating `systemctl --user` on `gastown-*` / `gts-*`, `systemd-run *gastown*`, and `edit` on `**/.local/state/gastown/**` | The same command reached through `bash -c`; command-text matching is not a kernel boundary |
| RTK exclusion (`shared/ai-tools.nix`, T4) | RTK rewriting `gt` into Graphite's `rtk gt`. `shared/opencode/rtk-v2.ts` runs `rtk rewrite` on every shell command, and `rtk rewrite 'gt status --json'` really does produce `rtk gt status --json` | Anything on its own; it only stops the rewrite |
| Launcher cgroup check (T6) | `systemd-run` and hand-started daemons: the launcher requires `gastown-town-<name>.service` in `/proc/self/cgroup` and `GASTOWN_NATIVE_SERVICE=1` in the environment | A process that deliberately edits its own unit |

Towns run as `glats` on purpose: minimal layers and zero cross-user friction
were preferred over a dedicated Linux UID. This is defense in depth, not
isolation.

### Patrols: everything on by default

`town/settings/config.json` ships `disabled_patrols = []`. `gt` reads that field
from the town settings (`internal/daemon/daemon.go:289`), so `wisp_reaper` and
`witness` stay enabled unless something proves otherwise. A patrol is disabled
only with evidence observed in the smoke run.

This is a different knob from the legacy `home.gastown.campaigns.<project>.disabledPatrols`,
which the legacy supervisor writes into the town's `daemon.json`. Both legacy
campaigns currently disable `wisp_reaper` that way.

### Tmux socket and cgroup lifecycle

Each town sets `TMUX_TMPDIR=<state>/tmux` in the unit environment and leaves
`GT_TMUX_SOCKET` unset: `gt` then derives a unique per-town socket from the
town path (`internal/session/registry.go:125-133`), so two towns never share a
tmux server. `KillMode = "control-group"` keeps that server inside the unit's
cgroup, and `gt down --quiet` on stop tears down only that town's server.

### No store paths in town state

The rendered `town/settings/agents.json` contains zero `/nix/store/` paths. Every
agent invokes a stable wrapper command on `PATH` (`gt-bwrap-exec`) and bare
runtime names (`opencode`, `claude`), so `nix-upgrade` and `nix-collect-garbage`
never break an existing town.

### The merge gate and protected paths

The native refinery reads `merge_queue` from `<rig>/config.json` and runs two
gates: the declared `checks` before the squash merge (`pre-merge`), and
`gt-bridge protect` after it (`post-squash`). `gt-bridge protect` is strictly
read-only — it compares `git diff --name-only origin/<base>..HEAD` and never
resets anything. The rollback belongs to the refinery's own
`git reset --hard origin/<base>` when a gate fails
(`internal/refinery/engineer.go:679-683`).

### Observability

`gt-bridge status` reads three explicit sources and never guesses:

1. the systemd unit state plus `<state>/applied-spec.json` against the declared
   unit spec, which yields `profile pending restart`;
2. `gt convoy list --json`, `gt status --json` and `gt polecat list <rig> --json`
   (all three exist in `gt` 1.2.1);
3. the per-town tmux pane capture (`TMUX_TMPDIR=<state>/tmux`,
   `capture-pane -p -S -40`) plus `.events.jsonl` and `journalctl --user`,
   matched against known quota and auth errors (`usage limit`, `rate limit`,
   `429`, `Missing bearer`, `expired or was revoked`, `Not logged in`,
   `invalid x-api-key`).

Notifications are on demand in phase 1: `gt-bridge status`, `gt convoy list`,
`gt mail inbox`. An `.events.jsonl` → `notify-send` / Telegram bridge is deferred
until after the smoke run.

### Coexistence with the legacy campaigns

Native towns live in their own namespace and share no state with the legacy
campaigns.

| | Native town | Legacy campaign |
| --- | --- | --- |
| Nix namespace | `home.gastown.towns.*` | `home.gastown.campaigns.*` |
| State | `~/.local/state/gastown/towns/<name>/` | `~/.local/state/gastown/swarm/<project>/` |
| Unit | `gastown-town-<name>.service` | `gastown-campaign-<project>.service` |
| Dolt port | asserted disjoint from the legacy ports | `maquilinux` 45900, `reimbursement` 45911 |

Legacy `gastown-run` and its services stay untouched until you finish, export
or retire both campaigns. The port assertion fails the evaluation if a native
town would collide with a legacy one.

### Legacy GC roots

`nix.gc.automatic = false` (`linux/system/base/nix.nix:10`), so garbage
collection only happens when you ask for it. Until the legacy campaigns are
retired, the exact store closures they still reference are pinned as indirect
roots under `~/.local/state/gastown/legacy-gc-roots/` with `nix-store --add-root`,
on the paths named by `~/.local/state/gastown/swarm/*/town/settings/agents.json`
and by `readlink -f /run/current-system/sw/bin/gastown-run`.

The roots are not built from `/etc/nixos`: `nix build /etc/nixos#gastown-run`
would build `master`, not the generation that is actually running.

**Refresh the roots immediately before any manual `nix-collect-garbage -d`, until
the legacy campaigns are retired.** The legacy supervisor rewrites
`agents.json` on every service start
(`pkgs/nixos-scripts/internal/gastown/swarm.go:250`), so the store paths move.
A root set that was correct yesterday can be stale today. The retirement task
deletes the directory.

### The `gt` upgrade channel

`gt` stays pinned at `466aa41c` and deliberately stays out of
`nixos-build upgrade`. It joins the upgrade channel only when both gates hold:
the legacy `gastown-run` path has been retired, and upstream
`gastownhall/gastown` has published a release tag that actually contains
`466aa41c` (`git merge-base --is-ancestor 466aa41c <tag>`) — a semver
comparison alone is not enough, because a backport tag cut from an older branch
would look newer and would downgrade the pin.

Known trade-off while frozen: the pin stays five security and dependency commits
behind the upstream HEAD. Watch the upstream releases on `gastownhall/gastown`
(GitHub Watch → Releases only, no extra code) to know when a tag contains the
pin.

### Locked decisions

| ID | Decision |
| --- | --- |
| D1 | 100% declarative Nix profile (`home.gastown.providerProfile`, defaulting to `config.home.opencode.activeProviderName`), shared by every native town; no silent runtime failover; missing credentials exit 78; runtime failures surface in `gt-bridge status` |
| D1b | `Unit.X-RestartIfChanged = false` so `switch` never kills in-flight polecats; `applied-spec.json` plus `profile pending restart` |
| D2 | `gt` pinned at `466aa41c` and out of `nixos-build upgrade` until the legacy path is retired and an upstream tag contains that commit |
| D3 | One shared isolated `~/.local/state/gastown/agent-home` with `HOME` and all `XDG_*` pinned |
| D4 | Phase 1 notifications are on demand; no notification daemon until after the smoke run |
| D5 | Two-stage flow: OpenCode builds the base, `gt-bridge dispatch` hands multi-day work to Gas Town |
| D6 | Guardrails under `glats`: OpenCode `deny` rules, the RTK `gt` exclusion and the launcher cgroup check — protection against agent mistakes, not a kernel boundary |
| D7 | Legacy GC roots through `nix-store --add-root`, refreshed before every manual `nix-collect-garbage -d` until the legacy campaigns are retired |

### What is not built yet

- `gt-bridge` (`protect`, `dispatch`, `status`) does not exist yet.
- `home.gastown.providerProfile`, `home.gastown.towns.*`,
  `gastown-town-<name>.service` and `gt-bwrap-exec` do not exist yet.
- The OpenCode `deny` rules and the RTK `gt` exclusion are not in place yet.
- The `Depends:` hand-off, the `Base ready` bridge in the OpenCode rules and the
  `odd-project` changes land with the bridge work.
- No native town has ever run on this host. The evidence so far is a source
  spike against the pinned `gt` and a zero-quota live spike in a scratch town.

Everything above the legacy section describes the target. Until the end-to-end
smoke run passes, treat it as a design and not as behaviour.

## Legacy campaigns: `gastown-run` (until retired)

`gastown-run` runs project tasks through the pinned Gas Town toolchain with a
sandboxed native Codex executor. Nothing runs in the background: every command
starts what it needs and stops it again.

Enable it per host with `gastown.enable = true;` (see `hosts/rog/default.nix`).
`gastown.toolPackages` adds the toolchain your projects need (for example
`pkgs.go`) to the executor and to the trusted checks. bash, coreutils, git,
grep, sed, awk, find, diff and make are always present.

Pinned versions: `gt` 1.2.1 (gastown commit `466aa41`), `bd` 1.0.5, `dolt`
2.6.0 (`pkgs/gastown`, `pkgs/beads`, `pkgs/dolt`). Codex uses your existing
ChatGPT login with `gpt-5.6-luna` at low reasoning; override with
`GASTOWN_MODEL` and `GASTOWN_EFFORT`. State lives in `~/.local/state/gastown`
(`GASTOWN_STATE` to move it).

## Use

Project and worker names use lowercase letters and hyphens only: Gas Town derives task ids from the project name and rejects ids whose prefix contains a digit.

```sh
gastown-run setup                      # once: create the Gas Town workspace
gastown-run add myproj ~/code/myproj   # register a local git repository
gastown-run doctor myproj              # prove the sandbox boundary (no model)
gastown-run run --task "Add a --json flag" \
  --check "go vet ./..." --check "go test ./..." myproj
gastown-run run --tasks tasks.json myproj   # several tasks, one at a time
gastown-run status myproj
```

The executor and your checks run with a clean environment: only `PATH`, `HOME`,
`TMPDIR` and the Go variables are set. A command that needs anything else must set
it inline, for example `--check 'USER=gastown ./mql lint spec'`.

`tasks.json` is a list of `{"title", "prompt", "checks": ["cmd", ...]}`. A task
without checks is rejected, because only checks can close a task.

The executor and the checks run offline (`GOPROXY=off`, `GOSUMDB=off`) with a
worker-local module cache, so a Go project with external dependencies fails
unless they are vendored. Run `go mod vendor` in your repository and commit
`vendor/` before `add`. The same applies to any ecosystem that needs the
network at build or test time: its dependencies must already be in the
repository.

## What a run guarantees

1. The task is created and assigned to the worker before the executor starts,
   and the exact task id must appear in the executor's context.
2. The executor edits only the worker clone. It cannot write `.git` or task
   metadata, use the network, or read your home directory and other user data
   (`/home`, `/root`, `/tmp`, `/var`, `/run`, `/mnt`, `/media`, `/proc`); system
   paths such as `/nix/store` and `/etc` stay readable. `run` first executes
   `doctor` and refuses to start if the boundary does not hold.
3. Your checks run in isolation after the executor stops. The task is closed
   and committed in the worker clone only if every check passes.
4. Your own repository is never touched. Merge a result with
   `git pull ~/.local/state/gastown/town/myproj/crew/worker <branch>`, where
   `<branch>` is your repository's own default branch (`add` prints the exact
   command).
5. Each run executes in a `systemd --user` unit with memory, CPU and task
   limits. `systemctl --user stop gastown-<project>-<id>` cancels it; the task
   stays hooked and `report.json` records the checkpoint.

A failed or cancelled task stays hooked and the next `run` refuses to start.
Release it with `gastown-run abandon myproj`: partial work is saved in a
`git stash` of the worker clone and the task returns to `open`. Abandoning
never closes a task.

Reports, streams and per-step output are under
`~/.local/state/gastown/runs/<project>/<timestamp>-NN/`.

## Swarm: state a goal, get notified, answer when asked

`gastown-run swarm` runs a whole goal instead of pre-split tasks. A Mayor agent
plans and dispatches, workers code in parallel, and a trusted gate (plain code,
not a model) verifies every result before you see it. You are told what is
happening and asked when a decision is needed.

```sh
# once per project: a private town, a staging repository, your trusted checks
gastown-run swarm init \
  --check 'test -z "$(gofmt -l .)"' --check 'go vet ./...' --check 'go test ./...' \
  --polecat-agent opencode:nvidia/nvidia/nemotron-3-ultra-550b-a55b \
  --polecat-agent opencode:nvidia/google/gemma-4-31b-it \
  --polecat-agent codex:gpt-5.6-luna:low \
  --protect main.go --protect cmd/ \
  --notify-cmd 'notify-send "$GASTOWN_NOTIFY_TITLE" "$GASTOWN_NOTIFY_BODY"' \
  myproj ~/code/myproj
gastown-run swarm check myproj      # probes each opencode model: alive, key valid
gastown-run swarm run --goal "Add a --json flag to the export command" myproj
gastown-run swarm reply myproj "Use the second option"   # when it asked you something
gastown-run swarm status myproj
gastown-run swarm stop myproj       # or: systemctl --user stop gts-myproj-*
```

`run` starts Dolt, the daemon, tmux, the Mayor and the workers inside one
`systemd --user` unit with memory, CPU and task limits, works until the goal is
verified, and shuts everything down. Expect several GB of memory and about half
a core while it runs. Nothing stays running afterwards.

What you receive, in `~/.local/state/gastown/swarm/<project>/notifications.jsonl`
and through `--notify-cmd` (it gets `GASTOWN_NOTIFY_SEVERITY`, `_TITLE` and
`_BODY`): questions the Mayor escalated ("Needs you"), the Mayor's mail, the
gate's verdict for every branch ("Ready for review: git fetch <staging> gastown/<bead>"),
provider limits and agent switches, and the final result. Point `--notify-cmd` at
`notify-send`, `ntfy`, a Telegram bot script or anything else that takes a message.

Campaigns: `gastown-run campaign start <project> "<intent>"` asks the Mayor which
capabilities the intent needs. The plan always includes the delivery process (how the
result is tested, built and shipped) and the questions the Mayor needs answered, such as
which build machines, accounts or sites exist; it is told what workers cannot do (root,
VMs, devices, downloads, publishing) so it asks instead of assuming. You get the process,
the questions and the numbered items in one notification. Answer with
`campaign answer <project> --question <id> "..."` (no id answers the only open
question); answers are saved and travel with every later goal. Pick with
`campaign reply <project> "a c"` (ids, `all`, or free text the Mayor interprets);
items marked as needing your decision wait for a `campaign reply`. Selected items run
one at a time in dependency order through the same gate; an item is done only with a
verified branch, and an item that shows no progress for 30 minutes becomes blocked until
you reply. Everything is kept in `campaign.json` (decisions, learnings, results) and
published as `CAMPAIGN.md` on branch `gastown/campaign` of the staging repository;
`campaign start` on an existing campaign resumes it: interrupted items are sent again to a fresh Mayor. The supervisor runs detached in a systemd user unit and writes to the journal, so closing the terminal does not stop it. Flags such as `--question` work before or after the project name. `campaign status` and
`campaign stop` do what they say, and a digest notification arrives every four hours.
Items build on each other: when an item is verified, its accepted branches are merged
into the swarm's own base, the trusted checks run on the combined result, and only then
does the base move (staging `main` and the rig's `main`), so the next item starts from the
work already accepted. If branches conflict or the combined checks fail, the item is
blocked instead of done. Your own repository is never touched. `campaign advance <project>
gastown/<bead>...` adds accepted branches to the base by hand.

Reviewing and growing the plan: `campaign approve <project> <item> gastown/<bead>...` records
that you reviewed an item's branches and marks it done, but only when the trusted gate accepted
every branch (the supervisor re-checks it and adds the branches to the base). `campaign extend
<project> "<direction>"` records a new direction and has the Mayor propose additional items
(new ids, dependencies on existing ones); they wait as proposed until you select them.

Recovery: a failed base advance is retried once before the item is blocked, the failing run's
logs are kept under `gate-logs/advance-failed-*`, and a blocked item remembers the branches the
gate accepted. `campaign retry <project> <item>` re-runs the advance for such an item and, if it
passes, marks it done (it records a mechanical retry, never a user review).

Autopilot: `campaign autopilot <project> on` makes the supervisor select, by itself, every
proposed item that needs no decision from you and whose dependencies are done or already
queued, keeping at most 3 items active so spending stays bounded. Items that need your
decision are never picked; they wait for you, and `off` returns to selecting by hand. A reply
that is just a list of item ids selects them in any phase.

A campaign with `autostart = false` (for example `reimbursement` on `rog`) keeps the service and
the chains from the OpenCode profile but does not start at boot; start it with
`systemctl --user start gastown-campaign-<project>` so the chains are applied from Nix.

Starting at boot: with `home.gastown.campaigns.<project> = { }` (enabled for `maquilinux` on
`rog`) a systemd user service `gastown-campaign-<project>` starts the supervisor when the
machine boots (`users.users.glats.linger` makes user services start without a login),
resumes interrupted items and stops the swarm cleanly at shutdown. It does nothing until the
swarm exists (`swarm init`), does not start after `campaign stop` (the STOP file) and
refuses to start while a manually launched supervisor runs. Only one supervisor can hold a
project: a lock the kernel releases on any exit, including power loss. Provider keys come
from your sops secrets; the Claude token comes from `claudeTokenFile` when set, otherwise
from the OpenCode credential store, and a campaign with a claude agent and no token refuses
to start (exit 78, not retried). Before each start the service sets the Mayor and polecat
chains from the active OpenCode profile (`chainsFromProfile`, on by default): the profile
decides. A profile with `tiers` (`personal`) gives the Mayor the mid tier by default
(`mayorTier = "mid"`: the big tier builds the plan in OpenCode, so the Mayor only dispatches;
`mayorTier = "big"` puts it on the big tier), and the polecats the low tier of every provider, in the order of the
list, so a limit on one provider moves work to the next. A profile without `tiers` takes the
Mayor from `gentle-orchestrator` (or `gentle-ai-verify` with `mayorTier = "mid"`) and the
polecats from `gentle-ai-verify` then `gentle-ai-worker`. OpenAI, Ollama and NVIDIA agents run through OpenCode:
`opencode:<provider>/<model>`, with no effort suffix, so OpenAI models run at their own default effort. OpenAI agents read a login from the swarm's own agent home (see `opencode:openai`
above). Anthropic models become `claude:<opus|sonnet|haiku>` and use the subscription token the
campaign launcher reads from your OpenCode store. It runs `gastown-run swarm chains <project> <file>`, which
keeps every other setting, saves the previous file as `swarm.json.before-profile` and refuses
an invalid chain without touching swarm.json. Any failure of this step stops the start with
exit 78, which is not retried: fix the cause, then start the service again.

A campaign declared in Nix runs only through its service. Outside it, `campaign start`,
`campaign exec`, `swarm run`, `swarm up` and `swarm chains` refuse that project with exit 1
and print the `systemctl --user start gastown-campaign-<project>` command, because a hand
start skips the profile chains and the provider tokens the service supplies. The service marks
its own commands with `GASTOWN_MANAGED_SERVICE=1`; `gastown-run` recognises a declared campaign
by its unit file in `~/.config/systemd/user`. `campaign stop`, `status`, `reply` and the other
commands keep working. To change models, change the profile and rebuild.

When a provider runs out of quota, switch every campaign and your OpenCode roles at once by
setting `home.opencode.activeProviderName` in `hosts/<host>/home/default.nix` to another
profile from `shared/opencode/providers-base.nix`: `personal` (Anthropic, OpenAI and Ollama),
`anthropic-ollama` (OpenAI out) or `openai-ollama` (Anthropic out). Then run the Home Manager
switch, restart OpenCode and restart each campaign with
`systemctl --user restart gastown-campaign-<project>`. Check it without starting or changing anything:
`GASTOWN_CAMPAIGN_DRYRUN=1 gastown-campaign-start <project> 720h`.

Worker contract: every agent starts with a short read-only worker contract mounted
into its home (`~/.codex/AGENTS.md`, `~/.claude/CLAUDE.md`,
`~/.config/opencode/AGENTS.md`). It is the ODD discipline for a polecat: work the
hooked bead inline, never orchestrate, test first when a runnable test exists, change
only what the bead needs, ask with `gt escalate` instead of guessing, and finish with
`gt done` listing the checks run and their real results. Other roles ignore it. Your
own gentle-ai files are never copied in, so no second orchestrator runs inside a
worker. The text lives in `pkgs/nixos-scripts/internal/gastown/polecat-odd.md`.

Token usage: the supervisor records every agent session's tokens (Codex rollouts,
Claude transcripts, OpenCode's session store) in `ledger.jsonl` inside the swarm
directory. `gastown-run swarm usage [--since goal|all] <project>` prints totals by
role and model (input excludes cached tokens), and the "Swarm finished" notification
carries the same totals. Subscriptions are shown as tokens only, never as money.

Agents and providers:

- `codex:<model>:<effort>` uses your ChatGPT login (only `auth.json` is exposed to
  the agent) with the model and reasoning effort you name.
- `claude:<model>` (`sonnet`, `opus`, `haiku` or a full id) runs Claude Code on your
  Claude subscription. Run `claude setup-token` once and export the printed token as
  `CLAUDE_CODE_OAUTH_TOKEN` where you start the swarm; it is the only credential the
  agent receives. `ANTHROPIC_API_KEY` is never forwarded, and `~/.claude` is never
  mounted, so nothing inside the sandbox can rotate your own login away.
- `opencode:ollama-cloud/<model>` uses your Ollama Cloud subscription through OpenCode
  with the `OLLAMA_API_KEY` from your environment (base URL `https://ollama.com/v1`;
  e.g. `opencode:ollama-cloud/minimax-m3.1-flash`). It works as worker and as Mayor
  (`--mayor-agent opencode:ollama-cloud/deepseek-v4-pro`).
- `opencode:anthropic/<model>` (for example `opencode:anthropic/claude-haiku-5-5`) uses your
  Claude subscription through OpenCode, with the same separate agent-home login as OpenAI:
  `gastown-run swarm login <project> anthropic`. The stored subscription token is a Bearer token
  that OpenCode only sends correctly with the `opencode-claude-subscription` plugin, which the
  swarm's agents do not load: the probe reports `invalid x-api-key`. Use `claude:<model>` for
  Anthropic in swarms.
- `opencode:openai/<model>[:<effort>]` (for example `opencode:openai/gpt-6.1-sol:high`)
  uses your ChatGPT subscription through OpenCode. The agent reads its login from its
  own home (`<state>/swarm/<project>/town/.agent-home`), never from your OpenCode
  database. Sign in once with
  `gastown-run swarm login <project> openai`; this
  keeps a separate grant, so the agent refreshing its token cannot log you out.
- `opencode:nvidia/<model id>` uses NVIDIA NIM through OpenCode with a minimal
  inline configuration and the `NVIDIA_API_KEY` from your environment. Your own
  OpenCode configuration, sessions and database are never mounted. The model id
  is NVIDIA's full id, which usually repeats the organization
  (`nvidia/nvidia/nemotron-3-ultra-550b-a55b`, `nvidia/google/gemma-4-31b-it`).
  Several models in `providers-base.nix` have reached end of life; use
  `swarm check` to find out which still answer.
- Workers use the first agent in the order given. When a worker pane shows a usage
  or rate limit, that agent cools down for 30 minutes and new workers use the next
  one; if every agent is limited, dispatch pauses until one recovers.
- OpenCode agents are also probed with a one-word request at most every 30 minutes,
  because a monthly limit kills workers at launch and never shows in a pane. A
  limit, an unavailable agent, a recovery and a full pause each raise one
  notification (`Provider limit on`, `Agent unavailable`, `Provider recovered on`,
  `All providers are limited`), once per change.
- The Mayor defaults to the Codex model at medium effort. Cheap workers confabulate
  less when the coordinator is stronger.

Safety model:

- Agents run inside `bwrap`: they can write only the swarm's own town directory,
  cannot see your home, SSH or GPG keys, and receive only the environment variables
  the chosen agents need. Network stays on because the model APIs need it.
- Agents never get the tmux socket and cannot start other agents; a deferred
  scheduler inside the trusted side starts workers, so a compromised agent cannot
  ask tmux to run something outside the sandbox.
- The gate rebuilds each branch on the base, removes Gas Town's own files, the
  ignore entries workers add to hide them and any new binary file, rejects a branch
  that changes a `--protect` path (a file, or a `dir/`), flags edits to files that
  already existed, runs your checks in isolation, and only then publishes
  `gastown/<bead>` in the swarm's staging repository.
- When the goal is verified, the accepted branches are merged into
  `gastown/integrated` and your checks run on the combination. A conflict between
  branches, or checks that fail only together, is reported instead of hidden. Your repository
  is not touched. A model saying "done" counts for nothing: a goal is complete only
  if at least one branch passed the gate after the goal was sent.
- Mayor mail is shown as unverified claims. A "goal complete" with nothing verified
  is rejected with a high alert.

## Limits

- Prompt rules are not enforcement: a model may still try forbidden commands.
  The sandbox and the post-run checks are the boundary, not the prompt.
- Cancelling stops processes in the unit; it does not cancel a model request
  already in flight on the provider side.
- Token usage is recorded per run; subscription quota cost is not measured.
- `run` executes tasks one at a time; `swarm` runs workers in parallel. There is no mobile client yet.
- Dependencies must be vendored or otherwise committed; the executor and the
  checks cannot download them.
- `doctor` proves the boundary on the worker clone at the time it runs.
- Swarm: workers and the Mayor are language models and can ask for the wrong thing,
  stall or invent a result; the gate and your checks are the only authority, so write
  checks that actually express "done". The Mayor's answer to your reply is not
  instant. Replies are not delivered to a phone yet; answer with `swarm reply`.
- Swarm: `codex:` agents are not probed by `swarm check` because they spend quota.
- Swarm: tasks stay in the swarm's town until you delete `~/.local/state/gastown/swarm/<project>`.
