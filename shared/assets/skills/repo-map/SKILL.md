---
name: repo-map
description: "Trigger: repo map, repository orientation, which modules a NixOS host imports, who imports a module, blast radius before a refactor. Maps a repo by language; only NixOS host imports have a tested method."
license: Apache-2.0
metadata:
  author: "glats"
  version: "1.1"
---

## Activation Contract

Use before planning a change that depends on how a repo is wired: host imports, module ownership, blast radius of a refactor. Run it at the moment of need; never preload it and never keep a cached copy.

## Hard Rules

- Read-only: never build, switch or activate.
- The map is navigation, not proof. Open the cited files before stating behavior or proposing edits.
- Use only the methods in the table. A language without a tested method gets `grep` and file reads; do not invent a tool.
- Do not use for text searches or option lookups; use `grep` or the nixos MCP.

## Decision Gates

| Language or need | Method |
|------|--------|
| Nix: imports of a Linux host | Command below, with that host. |
| Nix: who imports module X | Run it for each host and filter for X. |
| Nix: option readers, Home Manager, Darwin | Not covered; use `grep` and read the files. |
| Go, TypeScript, Rust, Python | No tested method; use `grep` and read the files. |

## Execution Steps

1. Nix, from the repository root (replace `HOST` with `rog`, `samsung`, `t14` or `thinkcentre`):

```bash
src=$(nix flake metadata --json . | jq -r .path)/
nix eval --json ".#nixosConfigurations.HOST.graph" | jq -r --arg p "$src" '
  .. | objects | select(has("file") and has("imports")) | select(.file|startswith($p))
  | .file as $f | .imports[] | select(.file|startswith($p))
  | "\($f|ltrimstr($p)) -> \(.file|ltrimstr($p))"' | sort -u
```

2. `hosts/HOST` stands for `hosts/HOST/default.nix`. If the command fails, report the error and fall back to `grep`.
3. For a refactor, also grep for readers of the options you touch and run the repo's checks.

## Output Contract

Report the edges used, the files you then opened, and any conclusion that rests on something this map does not cover.
