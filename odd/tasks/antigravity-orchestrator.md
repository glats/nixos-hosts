# Antigravity CLI as main orchestrator

Objective: make Google Antigravity CLI (`agy`, Gemini 4 Hydrogen today, Neon after an AI Pro upgrade) the main orchestrator on `rog`, with the same skills, Gentle AI rules and MCP servers OpenCode uses, able to drive OpenCode and Gas Town.
Branch: `feat/model` (worktree `~/.herdr/worktrees/.nixos/feat-model`), then merged into local `master` on 2026-11-30 (L5). Delivery: `ask-on-risk`, local commits only, no push. Checks: `nix build .#checks.x86_64-linux.lint`, `nix eval` of rog and macm5, user-owned activation and `agy` login.

## Specs

- S1. `agy` is installed declaratively on `rog`. Assumption: the nixpkgs-unstable `antigravity-cli` 1.5.13 derivation is vendored under `pkgs/antigravity-cli/` because nixos-26.05 lacks it.
- S2. "skills": `agy` sees the same skills as OpenCode, through `~/.gemini/config/skills.json` pointing at `~/.agents/skills`.
- S3. "supongo que gnetle-ai": `agy` loads the Gentle AI orchestrator rules (the shipped `gemini/orchestrator.md`) plus the shared `ruleSources` and `agentsMdSources`, through `~/.gemini/AGENTS.md`.
- S4. "mcp": `agy` gets the same MCP servers as OpenCode, generated from `home.ai-assets.mcps` into `~/.gemini/config/mcp_config.json`. Headers with OpenCode `{env:...}` placeholders are dropped.
- S5. "mcp par manejar opencode desde agy": `agy` can delegate work to OpenCode agents (`gentle-ai-worker`, `gentle-ai-explore`, `gentle-ai-verify`) and read back the result. Mechanism decided in L3.
- S6. "y tambien gastwon o que oipencode mantenga gastown no se me da un pooc igual": `agy` can operate Gas Town campaigns, directly or through OpenCode; the user has no preference.
- S7. "que googl agy hydrogen/neon sea como el nuevo orcquesador major": `agy` is the main orchestrator; OpenCode and Gas Town become its executors. Updated 2026-12-08 (L6) per primary-source `https://antigravity.google/terms` Section 6: invoking the unmodified `agy` harness via supported interfaces (ACP, headless CLI `agy -p`, or as a tool/subagent from OpenCode, Gas Town, or `omp`) is permitted; extracting OAuth tokens outside the official runtime, modifying/bypassing the runtime, raw model proxying, and sharing/pooling entitlements across users remain forbidden.

## Tasks

- [x] T1 (S1, S2, S4) inline: package `agy`, module `shared/antigravity.nix`, enable on `rog`. Lint, rog build and macm5 eval recorded in L5.
- [x] T2 (S3) inline: render the Antigravity orchestrator and routing through Gentle AI's own `antigravityrules.Render` (build-only exporter) and link the files under `~/.gemini/config/rules/`.
- [x] T3 (S5, S7) inline: shell delegation `opencode run --agent <a>` documented in `shared/rules/antigravity-delegation.md`, appended to `~/.gemini/AGENTS.md`.
- [x] T4 (S6) inline: Gas Town operation from `agy` via `gastown-run` and the shared `gastown-orchestrator` skill, same rule file as T3.
- [ ] T5 (S1-S7) user: activation, `agy` login, smoke test of skills, MCP, OpenCode and Gas Town delegation.

## Log

- L1 (2026-11-28) user: "dale. quiero configurar antigrativy entonces vamos con eos que conversamos ocn hydrogen que tengo configurado" / "tengo herdr asi que imagino que podemos usar cli" / "no estes haciendo cambios en master solo en la rama worktree que estamos aprados" / "y obten lo ultimo de master para este worktree"
- L2 (2026-11-29) user: "espera in poco hagamos un odd de esto. la idea es que agy tenga todo lo mismo que uso para opencode: skills, supongo que gnetle-ai, mcp (mcp par manejar opencode desde agy y tambien gastwon o que oipencode mantenga gastown no se me da un pooc igual. peroq ue googl agy hydrogen/neon sea como el nuevo orcquesador major entinedes"
- L3 evidence: `feat/model` fast-forwarded to master `1578559a`. Plan is Google AI Plus, so Hydrogen only. `agy` 1.5.13 builds and runs. Docs: MCP `~/.gemini/config/mcp_config.json` (`command`/`args`/`env`, `serverUrl`/`headers`); skills manifest `~/.gemini/config/skills.json` takes absolute paths; rules `~/.gemini/AGENTS.md`; custom subagents only pick `model` tier `inherit|flash|pro`, so cross-provider work must go through OpenCode. OpenCode delegation options: shell `opencode run --agent <a> -m <model>` (no new server) or an MCP wrapper over `opencode serve` (third-party `sandraschi/opencode-cli-mcp`, unaudited). Pending user decision.
- L4 (2026-11-29) user: "lo otro que le dije es que el 2 de diciembre van a habilitar una opcin de suscripcin para ocupar con otro harnes". Evidence: only Logan Kilpatrick's reply "December 2nd we take the first step" (X, 2026-11-20); no plans, harnesses or terms change announced; Antigravity FAQ still forbids third-party use as of 2026-11-27 (testingcatalog.com, enjoy.dev, codetoolpicker.com). Decision: keep `agy` as orchestrator; re-check on 2026-12-02 whether OpenCode or Gas Town may use the Gemini subscription officially, and only then add a `google` provider or profile.
- L5 (2026-11-30) user: "dejar listo antigrativy cli para poder usarlo y probarlo. en el worktree y luego en master". Evidence: agy loads global rules from `~/.gemini/AGENTS.md` and `~/.gemini/config/rules/*.md` (docs antigravity.google/docs/rules); each rule file is capped at 24,000 bytes and always-on rules share a 20,000-token budget, so the shipped `gemini/orchestrator.md` (unrendered placeholders) was rejected and Gentle AI's own `antigravityrules.Render` is used: 4 files, largest 21,972 bytes, always-on about 45.5 KB, last routing part `model_decision`. `context7` loses its `{env:CONTEXT7_API_KEY}` header in the agy MCP config (runs keyless).
- L6 (2026-12-08) user: "esa regla vieja tnemos que cambiarla entonces. y si claro uso neon pues." Primary-source verification of `https://antigravity.google/terms` Section 6 confirmed that running the unmodified Antigravity harness via ACP, calling it as a tool/subagent from another harness, or using `agy` in headless mode is explicitly permitted (while OAuth extraction outside the runtime, runtime modification/bypass, raw model proxying, and multi-user pooling stay prohibited). Updated S7 accordingly and noted that the user runs Gemini 4 Neon (superseding the 2026-11-29 L3 "Hydrogen only" note).
