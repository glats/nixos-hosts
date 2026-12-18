# oh-my-pi (`omp`) across hosts

`home.omp.enable = true` installs the official prebuilt `omp` v19.6.0 release binary (`pkgs/omp/package.nix`,
SHA-256 pinned, updated by `nix-upgrade`, no source build) next to the existing OpenCode, Antigravity and
`gentle-ai` stack, which it does not touch. The module is `shared/omp.nix` and is registered in both shared
module lists and enabled on all five hosts: `rog`, `t14`, `thinkcentre` and `samsung` use the default
`profile = "personal"`, while `macm5` sets `profile = "work"`.

[Interactive model routing diagram for `rog`](diagrams/omp-model-routing.html) — primary models and
ordered fallbacks by role, with Ollama Cloud, NVIDIA and AGX highlighted. This is a snapshot of the
configured routing, not a live availability check.

## What is declarative

- `~/.omp/agent/AGENTS.md`: shared rule sources and `agentsMdSources`, plus `shared/rules/omp-delegation.md`.
- `~/.omp/agent/RULES.md`: short sticky rules (`authorization.md`, `code-comments.md`) that task subagents also receive.
- `~/.omp/agent/mcp.json`: enabled `home.ai-assets` MCP servers (`{env:X}` rewritten to `${X}`) plus the pinned `browsermcp` server (`home.omp.browserMcp`).
- Skills: nothing to deploy; `omp` discovers `~/.agents/skills` natively (the `agents` provider).
- Model roles and fallback chains (`home.omp.settings`), including provider-wide chains
  (`ollama-cloud/*`, `anthropic/*`, `openai-codex/*`, `nvidia/*`, `mistral/*`, `google/*`, `openrouter/*`,
  `opencode-zen/*`) so an exhausted provider hops to another one.
  In the `personal` profile (`rog`, `t14`, `thinkcentre`, `samsung`),
  depth/efficacy roles stay on paid tiers first (`plan` on Anthropic Opus `:high` falling back to
  `openai-codex/gpt-6.3-astra` and `gpt-6.2-sol`, `advisor` on Sonnet off by
  default via `/advisor`, `default` on OpenAI Codex `gpt-6.2-sol`) and fall back through Ollama Cloud
  (`deepseek-v4-pro` on depth roles), curated
  NVIDIA NIM models (`nemotron-3-ultra-550b-a55b`, `stepfun-ai/step-5-preview`,
  `minimax-m3.1-flash`), and verified free-tier
  models (`mistral/mistral-large-4`, `mistral/devstral-medium-latest`, `mistral/labs-devstral-small-2512`,
  `google/gemini-3-flash-preview`, `google/gemini-3.1-flash-lite`, `openrouter/openrouter/free`). Workforce roles
  split by rewrite risk: `task` (`nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium`) falls through
  `step-5-preview` (via its exact-model key `"nvidia/nvidia/nemotron-3-ultra-550b-a55b"`)
  before escalating to `ollama-cloud/deepseek-v4.1-flash`, `openai-codex/gpt-6.2-sol`, and `anthropic/claude-sonnet-5-5`
  via both the `task` chain and `"nvidia/*"` before falling back to emergency free tiers, while `smol`
  (`nvidia/minimaxai/minimax-m3.1-flash`) stays free-first through its exact-model key
  `"nvidia/minimaxai/minimax-m3.1-flash"` (which outranks `"nvidia/*"`) before falling back to
  `ollama-cloud/deepseek-v4.1-flash`, `openai-codex/gpt-6-luna`, and `anthropic/claude-haiku-5-5`.
  `nvidia/moonshotai/kimi-k3.1-pro` was removed due to repeated >35 s NIM free-queue timeouts and 429/503
  instability. In the `work` profile (`macm5`), depth roles (`plan`, `advisor`, `default`) keep
  Anthropic and GitHub Copilot first, while workforce roles start on NVIDIA NIM (`task` on
  `nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium` escalating via its exact-model key and `"nvidia/*"` to Copilot and Anthropic;
  `smol` on `nvidia/minimaxai/minimax-m3.1-flash` via its exact-model key escalating to `nemotron`, Copilot
  Haiku and Anthropic Haiku before training-enabled free tiers), with `openai-codex` and `ollama-cloud`
  disabled. Every role has
  a distinct primary selector so fallback chains stay unambiguous, and `groq` stays in `disabledProviders`.
  Native harness balancing is enabled for all hosts: `retry.usageAwareFallback = true` with
  `retry.usageReservePct = 10` and `retry.usageReservePolicy = "confirm"` prompts before exhausting supported
  5-hour or weekly subscription windows, and `prewalk` (`enabled = false`, `into = "@smol"`) is wired for
  on-demand `/prewalk` or `--prewalk` handoff at the first edit/write. Approved plans autosave to
  `<project>/.omp/plans/` (`plan.autosave = true`, `plan.autosaveDir = ".omp/plans"`) while keeping the
  in-session copy, and `programs.git.ignores` adds `.omp/plans/` globally so autosaved plans do not clutter
  `git status`.
  `defaultThinkingLevel` is `medium` and `task.maxEffort` is `medium` for every role. `default`, `advisor`,
  `smol` (`:low` on `antigravity-shield`), and all provider wildcard fallback chains carry explicit `:medium`
  suffixes so provider-level fallbacks (which outrank the `task` role chain) cannot hand control back to the
  bundled `task` agent's `thinkingLevel: auto` and escalate to `high`. Explicit `:high` depth fallbacks are
  scoped to `plan` and the exact-model key `"anthropic/claude-opus-5-5"`. Neon uses
  `:high` in `plan` and `:medium` in `advisor`, with fallbacks selected by role.
  The bundled `task` agent (vibe's `good` worker) ships `thinkingLevel: auto`, which ignores
  `defaultThinkingLevel` and classifies up to `high`/`xhigh`; vibe tiers always select that bundled definition,
  so a user `agents/task.md` override does not reach them. Explicit `:level` suffixes outrank the agent's `auto`
  in the executor's precedence (caller effort > `:level` suffix > agent definition), and `task.maxEffort = "medium"`
  caps per-spawn effort hints and inherited levels.
  Stalled providers fail over instead of hanging: `providers.streamFirstEventTimeoutSeconds` and
  `providers.streamIdleTimeoutSeconds` are both `60` (global to `omp`, not per provider or role) and
  `retry.maxRetries = 1`, so a model that sends no first event or goes silent for 60 s is retried once and then walks
  its fallback chain. A provider that keeps trickling events never trips the idle watchdog. In the `personal` profile
  with `googleGateways.enable`, `agx/gemini-4-hydrogen` is fallback `#1` of `task` (`:medium`) and `smol` (`:low`)
  behind the NVIDIA primary; `plan`, `advisor` and `default` are unchanged, and `work` has no `agx`.
- Commands `~/.omp/agent/commands/kickoff.md` (title to v1 slice via `ask`), `deliver.md` (checks and review
  before any `omp commit`) and `agy-plan.md` (read-only Google AI Pro planning turn via direct
  `agy --mode plan -p`), from `shared/omp/commands/`. The `antigravity-cli` ACP provider in `omp` is intentionally
  omitted: its `agy acp --agent bridge` route returned `Unknown model ID` on `gemini-3.8-flash` and
  `gemini-4-argon`, and hit >75 s `HTTP 429 RESOURCE_EXHAUSTED` retry loops on `gemini-4-neon`,
  `gemini-4-hydrogen` and `gemini-4-carbon`, whereas direct `agy --mode plan -p` succeeded in ~2 s on the same
  account. The shared rule `shared/rules/guided-delivery.md` (in `home.ai-assets.ruleSources`) applies to every
  harness that reads the shared rules.
- API keys: the wrapper exports `OLLAMA_API_KEY`, `OLLAMA_CLOUD_API_KEY`, `NVIDIA_API_KEY`, `MISTRAL_API_KEY`,
  `GEMINI_API_KEY`, `OPENROUTER_API_KEY` and `CONTEXT7_API_KEY` from the sops-nix secret files at launch. Sign in
  to OAuth providers with `/login`.

## Editing settings without a rebuild

The Nix store is read-only, so the wrapper sets `PI_CONFIG_FILES` to two overlays:

1. `~/.omp/declarative.yml`, a stable symlink managed by Home Manager (falling back to the store derivation when absent), so `nixos-build switch` reloads running `omp` sessions and `__omp_worker_daemon` without restarting them;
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
`mistral/mistral-large-4`, `mistral/devstral-medium-latest`, `mistral/labs-devstral-small-2512`,
`openrouter/openrouter/free`, `openai-codex/gpt-6.3-astra`, `openai-codex/gpt-6-luna`,
`nvidia/minimaxai/minimax-m3.1-flash`, and `nvidia/stepfun-ai/step-5-preview` (37.6 s, 4.6 s TTFT). On NVIDIA NIM `/v1/models`, `nvidia/deepseek-ai/deepseek-v4.1-flash`,
`nvidia/deepseek-ai/deepseek-v4-pro`, `nvidia/z-ai/glm-5.3`, and `nvidia/mistralai/mistral-large-4-1t-a52b` (EOL `2026-12-15T09:00:00Z`) returned HTTP 410 Gone;
`nvidia/nvidia/nemotron-3.5-super-vl-120b-a12b` timed out after >60 s in thinking; and
`nvidia/moonshotai/kimi-k3.1-pro`, `nvidia/z-ai/glm-5.3-flash`, and `nvidia/nvidia/nemotron-3.5-lightning-30b-a3b`
timed out after >35 s, so they were omitted. Fallback selectors must be the full `provider/model-id` (the OpenRouter model id is
`openrouter/free`; the short form triggers an unknown-model warning). `kilo` (`401 INVALID_TOKEN`) and
`opencode-go` (`401 Invalid credential`) failed auth and were omitted (`KILO_API_KEY` removed from
`secretEnvFiles`). OpenCode Zen free models are not fallback targets in OMP. In a matched test,
`deepseek-v4.1-flash-free` responded in OpenCode but returned `429 FreeUsageLimitError` in OMP.

### Free hosted providers evaluated and not adopted

None of these is wired into any chain or exported by the `omp` wrapper. Probe a candidate with
`retry.modelFallback = false` (for example an overlay in `PI_CONFIG_FILES`): `omp` retries a `404` on an unknown model
through its fallback chain, and a text match on the answer then passes for a model that never ran.

- `kilo`: the gateway lists 12 free models, all with `mayTrainOnYourPrompts`; five are NVIDIA backends already reachable
  through `nvidia`, and `kilo/scaledown/toolcall:free` and `kilo/scaledown/toolcall-fast:free` timed out at 100 s.
  Selectors such as `kilo/deepseek/deepseek-v4-flash:free` or `kilo/moonshotai/kimi-k2.6:free` appear in the `omp`
  catalog but return `404 model does not exist` from the gateway. `kilo/kilo-auto/free` passed a one-turn `read` probe
  without fallback (2 of 2, 7 to 9 s) but adds no backend beyond NVIDIA and `openrouter/free`.
- `groq`: the free plan allows 8000 tokens per minute and the `omp` system prompt plus tool schemas alone request about
  23500, so every turn fails with HTTP 413. It stays in `disabledProviders`.
- `zai`: `glm-5.3-flash` returns `1113 Insufficient balance`. `glm-4.7-flash` and `glm-4.5-flash` ignored the `read` tool
  in a one-turn `omp` probe that ran with fallback enabled; that result was not re-run without fallback.
- `cloudflare-workers-ai`: lists no models in `omp` v19.6.1 and rejects `cloudflare-workers-ai/@cf/openai/gpt-oss-120b`
  as not found, although a direct API call to that model succeeds.

The shell dictation export uses `GROQ_DICTATION_API_KEY` so `omp` cannot inherit a Groq key from the shell.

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

No `nixos-build switch`, no activation, no `/login`, no commits or pushes. The Darwin `omp` package evaluates on
Linux, but its `aarch64-darwin` binary has not been run.
