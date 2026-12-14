---
name: repo-map
description: "Trigger: repo map, repository orientation, which modules a NixOS host imports, who imports a module, structural blast radius before a refactor. Zero-token structural mapping by language."
license: Apache-2.0
metadata:
  author: "glats"
  version: "2.0"
---

## Activation Contract

Use before planning a multi-file change or refactor when repository wiring or blast radius is genuinely unclear. Run on demand; never preload or keep a stale cached map.

Skip this skill for single-file edits, already-known paths, or exact string searches — use `rg` and bounded file reads directly.

## Hard Rules

- Read-only: never build, switch, or activate.
- A map is navigation, not proof. Open the cited files before stating behavior or proposing edits.
- Prefer zero-token native/AST CLI tools (`nix eval`, `ast-grep`, `rg`, `deadnix`, `statix`) over exploratory whole-file reads.
- Do not use for Nix option/package docs; use the `nixos` MCP (`nix-verify`).

## Decision Gates

| Language or need | Zero-token method |
| --- | --- |
| Nix: imports of a Linux host | Evaluated `.graph` command below for that host. |
| Nix: who imports module X | Run `.graph` per host and filter for `X`. |
| Nix: option readers (`config.my.*`), Home Manager, Darwin | `rg` on literal option segments + `ast-grep --lang nix -p '<pattern>'`. |
| Nix: dead bindings / anti-patterns | `deadnix` and `statix check`. |
| Go, TypeScript, Rust, Python: structural symbols, callers, imports | `ast-grep --lang <go\|ts\|tsx\|rust\|py> -p '<pattern>'`. |
| Any language: exact literals, comments, strings, multi-file rename check | `rg` (catches comments/strings that AST/LSP tools skip). |

## Execution Steps

1. **NixOS evaluated host imports** (from repo root; replace `HOST` with `rog`, `samsung`, `t14`, or `thinkcentre`):

```bash
src=$(nix flake metadata --json . | jq -r .path)/
nix eval --json ".#nixosConfigurations.HOST.graph" | jq -r --arg p "$src" '
  .. | objects | select(has("file") and has("imports")) | select(.file|startswith($p))
  | .file as $f | .imports[] | select(.file|startswith($p))
  | "\($f|ltrimstr($p)) -> \(.file|ltrimstr($p))"' | sort -u
```

2. **AST structural lookup** (Nix, Go, TS, Rust, Python):

```bash
ast-grep --lang nix -p 'import $PATH'
ast-grep --lang go -p 'func $NAME($$$ARGS) $RET'
```

3. For any refactor, always pair structural hits with `rg` for literal option/symbol strings and comments before editing.

## Output Contract

Report the exact commands run, the edges or structural matches used, the files opened to confirm behavior, and any boundary not covered by the map.
