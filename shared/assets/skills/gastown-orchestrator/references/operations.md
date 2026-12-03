# Operations

## Native towns (primary)

A native town lives in `~/.local/state/gastown/towns/<name>/`: `town/` (the Gas Town
workspace), `origin.git` (the bare mirror of your repository), `tmux/` (the per-town
socket directory), `home/` (the isolated agent home) and `applied-spec.json` (the
provider profile the town started with). The unit is `gastown-town-<name>.service`.

### Commands

| Goal | Command |
|---|---|
| Hand a finished base over to Gas Town | `gt-bridge dispatch --state <town-state> --repo <repo> --doc <feature-doc> --base <branch>`; add `--dry-run` to read the plan first |
| Read the whole town health | `gt-bridge status --state <town-state>` |
| Convoys | `gt convoy list --json` |
| Town status | `gt status --json` |
| Polecats of a rig | `gt polecat list <rig> --json` |
| Town messages | `gt mail inbox`; answer with `gt mail send <address> -s "<subject>" -m "<text>"` |
| Read a worker pane | `gt peek <rig>/<polecat> --lines 40` |
| Protected paths touched by a change | `gt-bridge protect --base <branch> --protect <path>...` |
| Pull verified results back | `git -C <repo> fetch ~/.local/state/gastown/towns/<name>/origin.git <base>` and `git -C <repo> log HEAD..FETCH_HEAD` |

`gt-bridge dispatch` fast-forwards the mirror, creates one bead per unchecked task,
wires the dependencies, opens the convoy with every bead and slings only the ready
tasks. It reads the `## Tasks` section of the feature document and only its explicit
`Depends:` field: a checkbox outside that section, a fenced example and free-form
`Status:` prose are ignored, while an unchecked task without `Depends:` and a
dependency that names no task both stop the hand-off before anything changes. A
retried hand-off reuses the beads it already created, so a partial failure never
duplicates work.

`gt-bridge protect` is the `post-squash` gate of the native refinery. It is strictly
read-only: it compares `git diff --name-only --no-renames -z origin/<base>..HEAD`,
so a renamed protected file and a protected path with non-ASCII characters are both
caught, and it never resets anything. The rollback belongs to the refinery itself.

`gt-bridge status` is read-only too. It prints `profile pending restart` while the
applied profile differs from the declared one, and it names the provider quota or
authentication error it finds in the town panes, the town event log or the journal.
A probe that fails is named in the report with its cause. The event log and the
journal are only read from the current start of the unit, so an error of a run that
already ended does not fail the status forever.

### Known traps

- The mirror only moves forward. If `origin.git` holds commits your repository does not
  have, the dispatch refuses and prints the exact `git fetch` and `git log` to review.
  Never force it: accepted work would be overwritten.
- A dispatched task needs a `Depends:` field. A missing one stops the whole dispatch;
  a `Status:` line written as prose is fine and never parsed, and a dependency that
  names no task of the `## Tasks` section stops the dispatch too.
- `gt` is excluded from RTK on Linux, so `gt` is never rewritten into Graphite's
  `rtk gt`. If a command behaves like Graphite, RTK is back in the path: check
  `~/.config/rtk/config.toml`.
- A staged provider profile shows `profile pending restart` until the town unit
  restarts. `nixos-build switch` never kills running polecats; the user restarts the
  unit when ready.
- The town runs under its own unit. A town started by hand dies with the shell and
  leaves its state behind.
