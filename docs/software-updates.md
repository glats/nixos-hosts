# Update, validate, then activate

`nix-upgrade` changes source versions, hashes and locks only. `nix-switch` builds and activates the selected configuration without updating its sources. Both aliases still delegate to `nixos-build`; no per-language commands are required.

## Workflow

From the selected repository worktree:

```console
nix-upgrade
git diff -- flake.lock pkgs/opencode pkgs/opencode-npm-packages-v2 pkgs/browsermcp-v2
nixos-build check
nix-switch
```

`nixos-build` hands the selected repository or worktree and the host name to `nh` explicitly, so an exported `NH_FLAKE` pointing elsewhere cannot activate a different configuration than the one you built.

Run the last command only when ready to activate. `nixos-build build` builds without activation. Existing `boot`, `test`, `dry`, and `safe` retain their behavior; `safe` includes activation.

Upgrade runs, in order:

1. The OpenCode release update, then `npm install --package-lock-only --save-exact` for OpenCode's closure.
2. `npm install --package-lock-only --save-exact @browsermcp/mcp@latest` for BrowserMCP.
   The patched quota plugin follows the newest release of its current major (lock and `npmDepsHash` included) and reports a newer major without moving to it.
3. The GitHub release binary updater (`leaf`, `relay-transport`, `findersearch`).
4. The Gentle AI, Engram, and Ponytail pinning (`gentle-ai-src`, `engram-src`, and `ponytail-src` in `flake.nix`, plus the coupled version literals).
5. `nix flake update --flake <selected-worktree>` for every input (including `llm-agents` for `antigravity-cli`, `herdr`, and `claude-code`, served from `cache.numtide.com`).
6. `nix-update --flake` from the repository root for `archify-skill`, plus `openfang` and `mcp-supermercados-cl` on Linux, and `--version=skip` (vendor hash only) for `gentle-ai` and `engram`.
7. On Linux, a passive check for newer stable `gastownhall/gastown` releases (advisory notice only; `gastown` remains pinned until `T8`).

It never builds derivations (beyond the fixed-output fetches `nix-update` needs to compute hashes), activates configurations, or pushes the Darwin system cache. A failed step reports its error and stops the following steps. The steps are not a transaction: after a failure, inspect `git diff` for already-updated files before retrying.

## What updates automatically

OpenCode's executable and its coupled npm closure advance together to the registry `latest` release of `@opencode/plugin`. The updater reads the registry (`NPM_CONFIG_REGISTRY` overrides it) and rewrites:

- `pkgs/opencode/default.nix`: `version` and each platform tarball `hash`, taken from the registry's integrity for that exact tarball.
- `pkgs/opencode-npm-packages-v2/package.json`: every `@opencode/*` pin to the release, `effect` and `@ai-sdk/provider` to the versions that release declares, and `@standard-schema/spec` to the version `@opencode/schema` declares. Other pins, such as `zod`, are independent and unchanged.

GitHub release binaries use the latest stable (non-prerelease) release from the GitHub API (`GITHUB_API_URL` overrides the base). Unauthenticated calls are limited to 60 per hour, so `nix-upgrade` takes `GITHUB_TOKEN`, `GH_TOKEN` or the login of `gh auth token` and passes it only to its child processes, including Nix's own input fetching through `NIX_CONFIG`; nothing is written to disk. Without any of them the run still works but can fall back to cached input revisions. Every platform hash is recomputed from the downloaded asset, in the representation the file already uses.

Gentle AI, Engram, and Ponytail inputs are pinned to the immutable commit of their latest stable release with a version tag (other tags such as Engram's `pi-v*` are skipped), never to a moving branch. The version literals that ship with Gentle AI are rewritten together. Gentle AI and Engram vendor hashes are recomputed afterwards. A newer release can require a newer Go toolchain or renderer changes than the pinned nixpkgs provides; the build then fails at validation, not at update time.

`antigravity-cli` (`agy`), `herdr`, and `claude-code` (unwrapped) come from the `llm-agents` flake input (`github:numtide/llm-agents.nix`, without `nixpkgs.follows` so `cache.numtide.com` binary cache hits are preserved) and advance with `nix flake update`.

`gastown`, `beads`, and `dolt` stay pinned locally until a stable `gastownhall/gastown` release tag contains `466aa41c` (`T8` in `odd/tasks/gastown-native-architecture.md`); on Linux, `nix-upgrade` prints a passive notice if a newer stable `gastown` release is published.

BrowserMCP follows the latest `@browsermcp/mcp` release, because the Chrome extension updates itself and rejects an older server. Its transitive dependencies come from the package's own ranges through the lock. The 2.x server needs no patches: it advertises only tools, shares one per-user daemon between sessions, and uses ports 9010 to 9012. OpenCode starts `mcp-server-browsermcp` as a plain local MCP; the detached daemon outlives the sessions and exits when idle, so no broker or service is needed. Floating flake inputs move to their latest revision.

Not updated by `nix-upgrade`: a new major release of the quota plugin (the local `enterprise-spend-limit` and `response-headers` patches do not apply to 6.x and must be rebased first; the plugin is vendored with the host's `@opencode/plugin` runtime), `tinkertool` (the vendor serves its DMG from a form that needs a POST request, so it has no stable URL to follow), `rog-efi-poweroff` (local code with no upstream source), and the deliberate nixpkgs overrides in `overlays/` (`teams-for-linux`, `symbola`, `afdko`, and the Darwin patches). A refreshed `nixpkgs` can retire pinned choices (for example a kernel marked end of life), so run `nixos-build check` and a build before activating; Gentle AI is certified against a specific OpenCode release in `docs/gentle-ai-update.md`.

## Packaging and validation

The shared `socratic-tutor` skill comes from `janestreet/agent_skills` through the
`socratic-tutor-src` flake input. `nix-upgrade` refreshes it to the latest `master`
revision; `flake.lock` keeps builds reproducible between upgrades. Activation
deploys the skill through the existing shared AI assets mechanism. Upgrades do
not activate it or download changes continuously.

Both packages use `package.json` and `package-lock.json` with `buildNpmPackage` and `importNpmLock`. Each tarball's integrity comes from the standard lock: no separate hash manifest or `npmDepsHash` update is necessary. The pinned Nix hook installs offline, then runs `npm rebuild` for lifecycle scripts; it temporarily defers scripts during installation rather than disabling them globally.

The first migration preserved the 22 original package versions and tarball integrities. Standard dependency resolution expanded OpenCode's lock from 10 curated entries to 273 entries. These counts include nested and optional/platform entries, not just modules installed on one machine. This expansion was explicitly approved; future lock diffs still require inspection.

The installed `lib/node_modules` tree remains compatible with the existing Home Manager copy operation. OpenCode retains its dependency-map `package.json` output. BrowserMCP keeps its executable wrapper.

```console
go -C pkgs/nixos-scripts test ./...
nix build 'path:.#opencode-npm-packages-v2' 'path:.#browsermcp-v2' --no-link
nix flake check path:. --no-build
```

Package builds run `check.mjs` against installed outputs, checking direct pins, integrity presence, layout, representative imports, and, for BrowserMCP, an MCP handshake that must advertise tools only. These checks do not replace a live browser-extension session. `path:.` includes new files without staging; ordinary Git-flake commands omit untracked files. Before normal deployment, ensure the package manifests, locks, and tests are included in the repository through the separately authorized Git workflow.

Shared changes also require explicit evaluation of Darwin and standalone Home Manager targets; `flake check` alone does not cover them. No activation is part of validation. The four unpinned Darwin `npx` servers are follow-up work, not migrated here.
