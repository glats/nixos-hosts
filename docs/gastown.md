# Gas Town on rog

Gas Town runs natively, with one owner per decision: OpenCode builds the base,
Gas Town executes it, Nix owns the declarative configuration. The native path is
the running system on this host.

## Status

| Piece | State |
| --- | --- |
| `gt` 1.2.1 pinned at `466aa41c` (`gastownhall/gastown`), `bd` 1.0.5, `dolt` 2.6.0 | Available today (`pkgs/gastown`, `pkgs/beads`, `pkgs/dolt`); the `gt` wrapper puts `bd`, `dolt`, `git` and `tmux` on `PATH` |
| OpenCode `deny` guardrails and the RTK `gt` exclusion | In place (T4) |
| `gt-bridge` (`protect`, `dispatch`, `status`, `preflight`) | In place (T5); `preflight` added with the town runtime environment |
| `home.gastown.providerProfile`, `home.gastown.towns.*`, `gastown-town-<name>.service`, `gt-bwrap-exec` | In place (T6) |
| End-to-end smoke run | Passed 7/7 on a disposable town (T6b, T6c) |
| Former campaigns `maquilinux` and `reimbursement` | Migrated to native towns under `home.gastown.towns.*` (autostart off); the retired code path is gone |
| Legacy GC roots under `~/.local/state/gastown/legacy-gc-roots/` | Registered (T0); delete them, and the legacy state directory, after `nixos-build switch` |
| `gt` in `nixos-build upgrade` | T8 — still waiting on an upstream release tag that contains `466aa41c` |

## Architecture

### One owner per responsibility

| Responsibility | Single owner | Mechanism |
| --- | --- | --- |
| Planning ("base ready") | OpenCode (big model) | Writes the ODD feature document (`## Specs`, `## Tasks` with an explicit `Depends:` field, Delivery 0 `check` + protected paths) and hands off to `mid tier` or `gt-bridge dispatch`; the Mayor never re-plans |
| Handoff OpenCode → Gas Town | `gt-bridge dispatch` + OpenCode skills | Fast-forwards `origin.git` from `repo` (fails closed on divergence), reads only the explicit `Depends:` field, creates `bd` beads + `bd dep add` + `gt convoy create --merge mr` + `gt sling --no-convoy` for ready beads, then exits |
| Execution and dependency order | Native `gt` daemon + polecats | One foreground `gt daemon run`; its heartbeat keeps Deacon, Witness, Refinery and Mayor alive (`internal/daemon/daemon.go:853-946`). `gt up` is not used, so there is no dual-daemon race |
| Merge gate and protected paths | Native `gt` refinery + read-only `gt-bridge protect` | Refinery reads `merge_queue` from `<rig>/config.json` and runs the declared `checks` (`pre-merge`) and `gt-bridge protect` (`post-squash`) |
| Gate readiness before a restart | Read-only `gt-bridge preflight` | Runs every merge-queue gate in the daemon context and in the sandbox context, in a scratch clone of the mirror, and reports every missing command at once |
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
OpenCode database (`~/.local/share/opencode/`) is never mounted inside polecat
sandboxes. When a profile uses `openai`, the town launcher syncs the active
OpenAI credential from desktop OpenCode into `agent-home` on startup (without
overwriting a fresher token already in `agent-home`); if desktop OpenCode is not
signed in, run `gastown-agent-login openai` once.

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
| OpenCode `deny` rules (`shared/opencode/permissions.nix`, T4) | Ordinary agent mistakes: `gt sling *--agent*`, `gt config *`, `gt up*`, `gt daemon` / `down`, `gt polecat nuke`, the retired legacy command, mutating `systemctl --user` on `gastown-*` / `gts-*`, `systemd-run *gastown*`, and `edit` on `**/.local/state/gastown/**` | The same command reached through `bash -c`; command-text matching is not a kernel boundary |
| RTK exclusion (`shared/ai-tools.nix`, T4) | RTK rewriting `gt` into Graphite's `rtk gt`. `shared/opencode/rtk-v2.ts` runs `rtk rewrite` on every shell command, and `rtk rewrite 'gt status --json'` really does produce `rtk gt status --json` | Anything on its own; it only stops the rewrite |
| Launcher cgroup check (T6) | `systemd-run` and hand-started daemons: the launcher requires `gastown-town-<name>.service` in `/proc/self/cgroup` and `GASTOWN_NATIVE_SERVICE=1` in the environment | A process that deliberately edits its own unit |

Towns run as `glats` on purpose: minimal layers and zero cross-user friction
were preferred over a dedicated Linux UID. This is defense in depth, not
isolation.

### Patrols: everything on by default

`town/settings/config.json` ships `disabled_patrols = []`. `gt` reads that field
from the town settings (`internal/daemon/daemon.go:289`), so `wisp_reaper` and
`witness` stay enabled unless something proves otherwise. A patrol is disabled
only with evidence observed in the smoke run, and that setting is the only patrol
knob of a native town.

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

### The preflight: prove the gates before the town runs them

`gt-bridge preflight` runs the real merge-queue gates of a town before the
town runs them. It reads the gates of the rig from
`<state>/town/<rig>/config.json` (`merge_queue.gates`), reads the environment
the unit declares (`systemctl --user show -p Environment
gastown-town-<name>`, which answers the environment after a `switch` and
before a restart), clones the mirror `<state>/origin.git` branch `main` into a
scratch directory outside every repository and runs every gate there in both
execution contexts:

- **daemon** — the environment of the unit, `CI=true` and the real `HOME`,
  unsandboxed, exactly like the daemon runs them;
- **sandbox** — the same environment through `gt-bwrap-exec`, exactly like the
  agents and the refinery run them.

The scratch directory lives under the root of the town
(`GASTOWN_ROOT`), because `gt-bwrap-exec` binds that root into the sandbox and
hides the rest of the file system: a clone outside it would not exist for the
sandbox context. It never lands in the state of the town
(`GASTOWN_ROOT/towns/<name>`) and it is removed on every exit.

```sh
gt-bridge preflight --state ~/.local/state/gastown/towns/reimbursement
```

Every gate runs with its own timeout (10 minutes by default,
`--timeout <dur>`). The preflight continues after a failure and prints one
line per gate and context (`pass`, `fail exit=<n>` or `timeout`), every
missing command the output reports (`command not found`, `executable file not
found in $PATH`) and the last 20 output lines of each failure. It exits 0 only
when every gate passed in both contexts, 1 otherwise and 64 on a usage error.

Run it **after every `nixos-build switch` that touches a town, before
restarting the town**. It turns "the town failed again, one tool at a time"
into one report of everything that is missing. It never writes to the town
state, to `origin.git`, to beads or to a project checkout.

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

### Legacy GC roots

`nix.gc.automatic = false` (`linux/system/base/nix.nix:10`), so garbage
collection only happens when you ask for it. The roots registered under
`~/.local/state/gastown/legacy-gc-roots/` (T0) and the legacy state directory
`~/.local/state/gastown/swarm` are to be deleted after `nixos-build switch`, the
host action that retires the legacy units. They are still there until you run
it.

### The `gt` upgrade channel

`gt` stays pinned at `466aa41c` and deliberately stays out of
`nixos-build upgrade`. It joins the upgrade channel only when both gates hold:
the legacy path is retired, and upstream `gastownhall/gastown` has published a
release tag that actually contains `466aa41c`
(`git merge-base --is-ancestor 466aa41c <tag>`) — a semver comparison alone is
not enough, because a backport tag cut from an older branch would look newer and
would downgrade the pin. The first gate is satisfied; the second one is still
open.

Known trade-off while frozen: the pin stays five security and dependency commits
behind the upstream HEAD. Watch the upstream releases on `gastownhall/gastown`
(GitHub Watch → Releases only, no extra code) to know when a tag contains the
pin.

### Locked decisions

| ID | Decision |
| --- | --- |
| D1 | 100% declarative Nix profile (`home.gastown.providerProfile`, defaulting to `config.home.opencode.activeProviderName`), shared by every native town; no silent runtime failover; missing credentials exit 78; runtime failures surface in `gt-bridge status` |
| D1b | `Unit.X-RestartIfChanged = false` so `switch` never kills in-flight polecats; `applied-spec.json` plus `profile pending restart` |
| D2 | `gt` pinned at `466aa41c` and out of `nixos-build upgrade` until an upstream tag contains that commit |
| D3 | One shared isolated `~/.local/state/gastown/agent-home` with `HOME` and all `XDG_*` pinned |
| D4 | Phase 1 notifications are on demand; no notification daemon until after the smoke run |
| D5 | Two-stage flow: OpenCode builds the base, `gt-bridge dispatch` hands multi-day work to Gas Town |
| D6 | Guardrails under `glats`: OpenCode `deny` rules, the RTK `gt` exclusion and the launcher cgroup check — protection against agent mistakes, not a kernel boundary |
| D7 | Legacy GC roots through `nix-store --add-root`, refreshed before every manual `nix-collect-garbage -d` and deleted together with the legacy state |
