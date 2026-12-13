# Roadmap

Parent map for this repository's active product lines. Direction, capabilities, dependencies and
delivery boundaries live here; each feature owns its own document under `odd/tasks/`.

## rom-catalog

Product: one web place to pick a game by platform, ordered, with good galleries, and to download
ROMs into the library that RomM already serves.

Feature owner: `odd/tasks/rom-catalog.md`

| Delivery | Scope | Host | URL | Status |
| --- | --- | --- | --- | --- |
| D1 | RomM gallery hardening: cover/metadata providers, artwork priority, filesystem watcher, scheduled rescan | `rog` | `https://roms.glats.org` | in progress |
| D2 | `romcatalog` Go service: Internet Archive catalog, platform picker, cover gallery, resumable verified downloads into the library | `rog` | `https://rom.glats.org` | pending (source policy decision open) |
| D3 | Platform to emulator/core map, optional MCP endpoint for assistants | `rog` | `https://rom.glats.org` | pending |

Boundaries: `rog` only, no new host. RomM stays the library (metadata, screenshots, in-browser
play); `romcatalog` is the discovery and acquisition front-end. Downloads land in the same library
disk that RomM scans, so a downloaded game shows up in RomM without a second copy.

Dependencies: D2 needs D1's scan pipeline (watcher plus scheduled rescan) to surface downloaded
ROMs, and D1's provider configuration for the gallery.

Standalone application: the user approved initializing [ROMHarbor](https://github.com/glats/romharbor)
as a separate public MIT-licensed repository, based on `glats/web-base`. The repository has been
created and the verified application foundation is published on `main` at `2e373abd425a`.
`make test` and `make lint` passed. Native review could not start because of its context budget;
the user authorized reporting the failure and continuing without review for that candidate.
Catalog extraction and migration have not started. This configuration repository keeps deployment wiring
and the library layout; do not duplicate the new application's task ledger here.

Destination planning: `docs/rom-destinations.md` maps all current catalog platforms to emulator
candidates and host/handheld folders. `rog` remains the source of truth. Selected games may later
be copied to playing hosts over SSH/HTTP or to the Powkiddy V90S over a supported network route
or SD card. This map does not authorize installs, transfers, SD changes or the separate app.
Runtime emulator inventory, device connectivity and per-game launch proof remain pending.

## Gas Town on rog

Status: retired 2026-12-10. Gas Town was removed from the configuration (packages, towns, `gt-bridge`, lint rules, skills); see `odd/tasks/rog-project-delivery-evolution.md` L18. The rest of this section is history.

Product: direct a new or existing project by conversation. Give OpenCode the intent and any base documentation, answer functional or architectural questions, and ask what was delivered, how to verify it, and what needs a decision. Today the operator dictates with Gboard into a terminal through Windows App, WireGuard and XRDP. The goal is to do the same by voice without opening a remote desktop.

| Delivery | Acceptance | Owner |
| --- | --- | --- |
| First: diagnose one delivery (read-only) | Tell the operator what was requested, what was delivered, which checks actually ran, what remains unverified and who needs to decide. Identify what OpenCode, Gas Town, Nix and local Go each contributed. | [Host foundation, T5](tasks/gastown-host-foundation.md) |
| D0: Go/Nix gate | Run the same offline check locally and before Gas Town accepts changes here. It must reject the historical Darwin host-entry bypass, accept the valid import and explain the fix. A lint pass is not a functional test. | [Host foundation, T1–T2](tasks/gastown-host-foundation.md) |
| D1: declarative host setup | Nix declares campaign settings. On a clean host, prepare missing state; on a used host, preserve progress, `STOP` and manual start. Verify the host configuration without activating it. | [Host foundation, T3–T4](tasks/gastown-host-foundation.md) |

The diagnosis sets the next improvement; it does not remove lint or Nix from the foundation. First prove the conversation works in text using the [existing campaign loop](tasks/swarm-campaigns.md). Mobile voice is a later interface to that same flow. The phone channel (campaign T7) stays on standby; no app or transport is selected. Provider chains and the [subscription study](tasks/subscription-plan-evaluation.md) stay in their existing ledgers. No campaign launch or host activation is part of this handoff.

## Personal project delivery evolution on rog

Product: ship personal projects on `rog` (`maquilinux`, `reimbursement-web`, and future repos) starting even from a rough title, involving the operator only in high-leverage decisions (architecture, UX/usage, data model), keeping unattended background progress available, and pooling multiple ~$20 subscriptions without manual rate-limit juggling—while preserving `opencode`/`agy` + `gentle-ai` for small and medium work.

Feature owner: `odd/tasks/rog-project-delivery-evolution.md`

| Track | Scope | Parallelism | Status |
| --- | --- | --- | --- |
| Track A (`T1`) | Low-ceremony title-to-delivery runbook (`agy` + `opencode`/`gentle-ai` + scoped background Gas Town) | Independent | done (runbook `docs/personal-project-delivery-workflow.md`) |
| Track B (`T2`, `T4`, `T5`) | Isolated `oh-my-pi` (`omp`) pilot (`retry.fallbackChains`, `ask`/`advisor`/`task`) and conditional hybrid Nix integration | `T2` parallel with `T1`/`T3` | done: pilot blueprint, live trial (provisional `hybrid`), module built, activation pending the user |
| Track C (`T3`) | Read-only `agy` ACP/MCP planning bridge check (extending Engram `#5799`) | Independent | done: conditional go, headless `agy -p` route only |
| Phase 2 (`T6`, `T7`) | Conditional subscription-capable local router study and final stack alignment with `rog-butler` | After `T1`, `T3`, `T4` | done: router `defer`, stack roles below |

Boundaries: `rog` is the primary host (check `macm5` compatibility if `T5` adopts `omp` declaratively). `odd/tasks/rog-butler.md` (`opencode serve` desktop butler) stays in its own ledger. Autolith (`lambda-symbolics/autolith` v0.75.0) is deferred with no trial until Anthropic OAuth/ACP (`#257`/`#268`) and OpenAI-compatible compaction (`#279`) are resolved; Hermes Agent stays in its D2 butler slot (its official Google Neon OAuth requires Google AI Ultra, not $20 Pro, and it lacks Claude Pro OAuth).

### Final stack roles (plan closed 2026-12-08)

| Component | Role | State |
| --- | --- | --- |
| `agy` | Planning and architecture turns; headless `agy -p` as a subprocess is allowed by the primary-source ToS | Active, unchanged |
| `opencode` + `gentle-ai` (ODD, subagents, review, `judgment-day`) | Small and medium deliveries | Active, intact in parallel |
| `omp` (`home.omp`, `docs/omp.md`) | Hybrid harness for delivery from a rough title; declarative roles with cross-provider failover | Built, enabled for `rog` in the configuration, not activated |
| Gas Town | Pre-sliced, check-backed background work | Retired 2026-12-10 and removed from the configuration (L18); `omp` `/vibe` takes pre-sliced work |
| `rog-butler` | Independent on `opencode serve` ([ledger](tasks/rog-butler.md)) | Unchanged |
| Local subscription router, incl. `omp auth-gateway serve` | Shared quota across clients | `defer` |
| Autolith | Neurosymbolic agent | `defer`, no trial |
| Hermes Agent | `rog-butler` D2 option | Future only |

Re-entry criteria:

- Router or `omp auth-gateway serve`: a user-run probe shows cross-provider failover on a real usage-limit 429 for a role alias in `serve` mode; multi-client quota pain persists after weeks of `omp` use; Anthropic and Antigravity credentials stay outside any gateway.
- Autolith: native Anthropic OAuth/ACP (`#257`/`#268`) and the OpenAI-compatible compaction forced-tool-choice fix (`#279`).
- Hermes: Google AI Ultra eligibility for the official Google plugin and Claude Pro OAuth support (`#5814`).
