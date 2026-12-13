# oh-my-pi (`omp`) on rog

`home.omp.enable = true` (set for `rog` in `hosts/rog/home/default.nix`) installs the official
prebuilt `omp` v19.4.10 release binary (`pkgs/omp/package.nix`, SHA-256 pinned, updated by `nix-upgrade`, no source build)
next to the existing OpenCode, Antigravity, `gentle-ai` and Gas Town stack, which it does not touch.
The module is `shared/omp.nix`; it is registered in both shared module lists but only enabled on `rog`.

## What is declarative

- `~/.omp/agent/AGENTS.md`: shared rule sources and `agentsMdSources`, plus `shared/rules/omp-delegation.md`.
- `~/.omp/agent/RULES.md`: short sticky rules (`authorization.md`, `code-comments.md`) that task subagents also receive.
- `~/.omp/agent/mcp.json`: enabled `home.ai-assets` MCP servers (`{env:X}` rewritten to `${X}`) plus the pinned `browsermcp` server (`home.omp.browserMcp`).
- Skills: nothing to deploy; `omp` discovers `~/.agents/skills` natively (the `agents` provider).
- Model roles and fallback chains (`home.omp.settings`), including provider-wide chains
  (`ollama-cloud/*`, `anthropic/*`, `openai-codex/*`, `nvidia/*`, `mistral/*`, `google/*`, `openrouter/*`) so an
  exhausted provider hops to another one. Depth/efficacy roles stay on paid tiers first (`plan` on Anthropic Opus
  `:high`, `advisor` on Sonnet off by default via `/advisor`, `default` on OpenAI Codex `gpt-6.2-sol`), while
  apply/worker roles (`task` on `ollama-cloud/deepseek-v4-pro`, `smol` on `ollama-cloud/minimax-m3.1-flash`) draw
  from Ollama Cloud first and fall back to OpenAI Codex, Anthropic, curated NVIDIA NIM models
  (`nemotron-3-ultra-550b-a55b`, `kimi-k3.1-pro`, `minimax-m3.1-flash`), and finally verified
  free-tier models (`mistral/mistral-large-4`, `mistral/devstral-medium-latest`, `mistral/labs-devstral-small-2512`,
  `google/gemini-3-flash-preview`, `google/gemini-3.1-flash-lite`, `openrouter/openrouter/free`). Every role has a distinct
  primary selector so fallback chains stay unambiguous. `groq` stays in `disabledProviders`.
  `defaultThinkingLevel` is `medium` for every role; only `plan` on Opus overrides it with `:high`, and plan
  fallbacks run at the default. The bundled `task` agent (vibe's `good` worker) ships `thinkingLevel: auto`,
  which ignores `defaultThinkingLevel` and classifies up to `high`/`xhigh`; vibe tiers always select that
  bundled definition, so a user `agents/task.md` override does not reach them. The `task` role therefore
  carries an explicit `:medium` suffix on its primary and every fallback selector, which outranks the
  agent's `auto` in the executor's precedence (caller effort > `:level` suffix > agent definition). Neither
  `providers.autoThinkingMaxEffort` (only `xhigh|max`) nor `task.maxEffort` (only clamps the opt-in per-spawn
  `effort` hint) can clamp `auto` to `medium`.
- Commands `~/.omp/agent/commands/kickoff.md` (title to v1 slice via `ask`) and `deliver.md` (checks and review
  before any `omp commit`), from `shared/omp/commands/`. The shared rule `shared/rules/guided-delivery.md`
  (in `home.ai-assets.ruleSources`) applies to every harness that reads the shared rules.
- API keys: the wrapper exports `OLLAMA_API_KEY`, `OLLAMA_CLOUD_API_KEY`, `NVIDIA_API_KEY`, `MISTRAL_API_KEY`,
  `GEMINI_API_KEY`, `OPENROUTER_API_KEY` and `CONTEXT7_API_KEY` from the sops-nix secret files at launch. Sign in
  to OAuth providers with `/login`.

## Editing settings without a rebuild

The Nix store is read-only, so the wrapper sets `PI_CONFIG_FILES` to two overlays:

1. the declarative overlay from the store (roles and chains above);
2. `~/.omp/local.yml`, a normal file created on first launch.

Later overlays win and are watched, so editing `~/.omp/local.yml` changes roles or
`retry.fallbackChains` for new turns without restarting. Example, when a provider is exhausted:

```yaml
modelRoles:
  default: openai-codex/gpt-6.2-sol
retry:
  fallbackChains:
    ollama-cloud/*:
      - openai-codex/gpt-6.2-sol
```

`~/.omp/agent/config.yml` stays a mutable file owned by `omp` (`/settings`, `omp config set`).
Keys also set in an overlay are overridden by it, so change those keys in `local.yml`.
Ad hoc MCP servers belong in a project `.omp/mcp.json`, because the user `mcp.json` is read-only.

## Verified at the pin

Model IDs come from `omp models` in the pilot and live `omp` v19.4.10. A one-turn check on `ollama-cloud/deepseek-v4-pro`
with the monthly limit exhausted returned HTTP 429 and completed on `openai-codex/gpt-6.2-sol` in 34 s.
Live one-turn `read` tool-call probes also passed on `google/gemini-3-flash-preview`, `google/gemini-3.1-flash-lite`,
`mistral/mistral-large-4`, `mistral/devstral-medium-latest`, `mistral/labs-devstral-small-2512`, and
`openrouter/openrouter/free`. Fallback selectors must be the full `provider/model-id` (the OpenRouter model id is
`openrouter/free`; the short form triggers an unknown-model warning). `kilo` (`401 INVALID_TOKEN`) and `opencode-zen` (`401 Invalid credential`) failed auth and were
omitted (`KILO_API_KEY` removed from `secretEnvFiles`).

## TUI glitches inside herdr

No documented fix is confirmed. Candidate mitigations at the pinned commit, in the order to try them:

1. `PI_NO_SYNC_OUTPUT=1` disables DEC 2026 synchronized output (herdr issue #2968 reports torn frames).
2. `PI_MAX_FPS=15` or `--max-fps 15` lowers the repaint rate.
3. `PI_MOTION=reduced` (or `none`) removes shimmer and fast spinners; also `tui.spinnerInterval`.
4. `PI_TUI_RESIZE_IN_PLACE=0` forces the alt-screen path (it defaults on in herdr panes; omp issue #21559).
5. `PI_TUI_WRITE_LOG=<file>` logs terminal writes for a diagnosis.

The Kitty keyboard protocol and `TERM` have no documented omp switches. Make a working mitigation
permanent with `home.omp.environment = { PI_NO_SYNC_OUTPUT = "1"; };` (wrapper default, overridable per run).

## Not done here

No `nixos-build switch`, no activation, no `/login`, no commits. `macm5` has the module available but disabled;
the darwin package evaluates, but its binary has not been run.
