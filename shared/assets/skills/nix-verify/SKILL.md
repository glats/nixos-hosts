---
name: nix-verify
description: >
  Verify packages, options, and Nix functions against the repository's pinned
  inputs before editing NixOS or Home Manager configuration. Never guess package
  names or option paths. Trigger: When editing `.nix` files only — adding packages
  to `home.packages`, configuring services, searching NixOS/Home Manager options,
  or looking up Nix library functions. Do NOT trigger for JSON, YAML, TOML, or
  other non-Nix files.
license: Apache-2.0
metadata:
  version: "2.0"
---

## When to Use

Use only when editing `.nix` files: adding packages to `environment.systemPackages`
or `home.packages`; verifying NixOS, Home Manager, or nix-darwin options; checking
Nix library functions; or inspecting pinned flake inputs.

## Hard Rules

- **Never guess package names or option paths.** Verify against the repository's
  pinned nixpkgs and home-manager before using them.
- A catalog hit is not proof of compatibility. The catalog lacks `nixos-26.05`,
  so use the pinned source and target evaluation.
- Format every touched Nix file.
- Run target-scoped evaluations and applicable repository checks.
- Never activate a configuration while verifying it.
- Report unavailable evidence as pending; never claim compatibility from an
  unrelated registry.

## Decision Table

| Need | Pinned CLI recipe |
|---|---|
| Package version | `nix eval .#nixosConfigurations.rog.pkgs.<name>.version` |
| Package exists | `p=$(nix eval --raw .#nixosConfigurations.rog.pkgs.path); nix search "$p#<name>" '^'` |
| Search package names | `p=$(nix eval --raw .#nixosConfigurations.rog.pkgs.path); nix search "$p#^" '<regex>'` |
| NixOS option | `nix eval .#nixosConfigurations.rog.options.<path>.type.description`; `nix eval .#nixosConfigurations.rog.options.<path>.default` |
| Home Manager option | `nix eval .#homeConfigurations.rog.options.<path>.type.description`; `nix eval .#homeConfigurations.rog.options.<path>.default` |
| Nix library function | `p=$(nix eval --raw .#nixosConfigurations.rog.pkgs.path); rg -n '<name>' "$p/lib"` |
| Pinned flake inputs | `nix flake metadata --json`; inspect `flake.lock` |

## Workflow

1. Identify the target configuration and exact package or option name.
2. Query the pinned CLI recipe. Successful evaluation proves the path exists in
   this repository's locked inputs.
3. Inspect pinned source when the CLI output does not establish semantics.
4. Edit only the authorized configuration.
5. Format touched files; run target-scoped evaluations and repository checks.
6. Report exact commands, results, and missing evidence. Never activate.

## Verified Examples

```bash
nix eval .#nixosConfigurations.rog.pkgs.ast-grep.version
p=$(nix eval --raw .#nixosConfigurations.rog.pkgs.path)
nix search "$p#gopls" '^'
nix eval .#nixosConfigurations.rog.options.services.nginx.enable.type.description
nix eval .#nixosConfigurations.rog.options.services.nginx.enable.default
nix eval .#homeConfigurations.rog.options.programs.git.enable.type.description
nix eval .#homeConfigurations.rog.options.programs.git.enable.default
rg -n 'mapAttrs' "$p/lib/attrsets.nix"
nix flake metadata --json
```

## Opt-in MCP Fallback

The `nixos` MCP is disabled by default because it consumes tokens. When CLI
verification is insufficient, opt in for one run with `--only-mcp nixos`. Its
catalog still lacks `nixos-26.05`, so pinned CLI checks remain authoritative.
