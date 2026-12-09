# Oh My Pi: an isolated delivery pilot on `rog`

**Decision: defer adoption; prepare a separately approved parallel trial.** Keep OpenCode, Antigravity (`agy`), and `gentle-ai` as the working baseline. This blueprint performs no install, login, Nix evaluation, or runtime change. “Zero mutation” applies to this blueprint and to the incumbent stack during the trial, not to the trial's disposable workspace or provider usage.

`T2` · Covers `S4`, `S5`, `S7` · Depends: none · Edit surface: `docs/omp-pilot.md` only. `T4` depends on `T2` and requires explicit approval for the sandbox, source, account use, and spend limit. `T5` depends on a supported `hybrid` verdict and separate adoption approval. Any operator can pick up T4 without reproducing this research; Gemini via `agy`/ACP stays in T3, not in the OMP pool.

## Pin and Nix gates

| Check | Evidence as of 2026-12-08 |
| --- | --- |
| Latest release | GitHub's [latest release endpoint](https://api.github.com/repos/can1357/oh-my-pi/releases/latest) reported [`v19.4.9`](https://github.com/can1357/oh-my-pi/releases/tag/v19.4.9); [tag resolution](https://api.github.com/repos/can1357/oh-my-pi/commits/v19.4.9) yielded `67e3ac158b31c811b126d7e0e201ce62c60001b7`. Use that SHA, not a floating branch or tag. |
| Cache | [`nix-cache-info`](https://nix-community.cachix.org/nix-cache-info) returned HTTP 200, and the [pinned flake](https://github.com/can1357/oh-my-pi/blob/67e3ac158b31c811b126d7e0e201ce62c60001b7/flake.nix) advertises the cache and signing key. **An OMP output hit is unverified**; the endpoint and [green upstream CI](https://github.com/can1357/oh-my-pi/actions/runs/47971596283) do not prove that the output or its closure was published. The CI workflow evaluates all systems without building OMP and builds the Linux Bun lock check. |
| Home Manager on 26.05 | The flake exports `homeManagerModules.default`. The [module](https://github.com/can1357/oh-my-pi/blob/67e3ac158b31c811b126d7e0e201ce62c60001b7/nix/home-manager.nix) defaults to the upstream package keyed by the host system; the upstream check uses a minimal module harness, not this repository's Home Manager. Upstream uses its own `nixos-unstable` for `rog` and Apple Silicon; its separate 26.05 Darwin input is for Intel only. **Actual NixOS/Home Manager 26.05 integration is unverified.** Keep upstream's lock for the first compatibility check; forcing its nixpkgs to follow the host is a different test. |
| `macm5` | The flake exports the Apple Silicon package; [the package source](https://github.com/can1357/oh-my-pi/blob/67e3ac158b31c811b126d7e0e201ce62c60001b7/nix/package.nix#L33-L49) enables Apple Foundation Models by default there. For a separately approved integration, set `programs.omp.package` to `inputs.omp.packages.aarch64-darwin.omp.override { withAppleFm = false; }`. **The override's output/cache hit, host evaluation, and executable smoke test are unverified.** A cache hit for the default Darwin package does not cover the override. |

After T4 approval, run the cache preflight in the disposable `rog` environment. Evaluation may fetch flake inputs. Check the exact output against the remote cache, then inspect the closure's dry-run plan using only already-approved substituters:

```sh
ref=github:can1357/oh-my-pi/67e3ac158b31c811b126d7e0e201ce62c60001b7
pkg="$ref#packages.x86_64-linux.omp"
out=$(nix eval --no-write-lock-file --raw "$pkg.outPath") &&
  nix path-info --json --store https://nix-community.cachix.org "$out" &&
  nix build --no-write-lock-file --no-link --dry-run "$pkg"
```

A hit requires a successful lookup for `$out`; a usable cache path also requires that the dry run needs no builds with trusted substituters. Stop for a miss, network/trust error, or proposed build; do not change daemon trust or approve flake config in this pilot. In T5 only, evaluate `rog`, `t14`, and `macm5` with the repo's pinned inputs, including `programs.omp.package.drvPath` for the actual Home Manager users and each host's `system.build.toplevel.drvPath`; verify the Darwin override separately. Do not activate. Non-null `programs.omp.settings` writes `~/.omp/agent/config.yml` on activation, so do not use the module for T4.

## Isolate the trial before login

Run on `rog` inside a disposable VM or an equivalent filesystem-enforced sandbox approved by the owner. Give it only a sanitized independent checkout of one chosen project and the build inputs it needs. Do not mount the actual home, original checkout or its Git metadata, SSH agent, keyring, credential stores, browser profile, or incumbent sockets. Start with an allowlisted environment (only required `PATH`, terminal/locale, and the variables below); do not inherit provider keys, auth-broker variables, `OMP_PROFILE`/`PI_PROFILE`, `PI_CONFIG_FILES`, or Git credentials. Use a separate browser session for provider consent.

Set the following **inside the isolation boundary**. `$pilot` must be a new, private directory under `/tmp/opencode`; the approved checkout goes in `$pilot/work`, with a known base revision, no writable remotes, and no pre-existing `.env`, foreign agent config, MCP definitions, hooks, plugins, or symlinks to incumbent state.

```sh
umask 077
pilot=$(mktemp -d /tmp/opencode/omp-pilot.XXXXXXXX) || exit 1
export HOME="$pilot/home" PI_CONFIG_DIR=.omp-pilot
export PI_CODING_AGENT_DIR="$pilot/home/.omp-pilot/agent"
export XDG_CONFIG_HOME="$pilot/xdg/config" XDG_DATA_HOME="$pilot/xdg/data"
export XDG_STATE_HOME="$pilot/xdg/state" XDG_CACHE_HOME="$pilot/xdg/cache"
export XDG_RUNTIME_DIR="$pilot/run" TMPDIR="$pilot/tmp" OMP_WORKTREE_DIR="$pilot/wt"
mkdir -p "$PI_CODING_AGENT_DIR" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" \
  "$XDG_STATE_HOME" "$XDG_CACHE_HOME" "$XDG_RUNTIME_DIR" "$TMPDIR" "$OMP_WORKTREE_DIR"
printf 'Pilot root: %s\n' "$pilot"
```

[`PI_CONFIG_DIR`](https://github.com/can1357/oh-my-pi/blob/67e3ac158b31c811b126d7e0e201ce62c60001b7/packages/utils/src/dirs.ts#L372-L459) is a directory **name under `HOME`**, not an absolute path. With no named profile and the explicit agent directory, the expected auth DB is `$PI_CODING_AGENT_DIR/agent.db`. Set fresh XDG paths even though they do not relocate native agent state in this layout; do not migrate existing state. [`<cwd>/.omp`](https://github.com/can1357/oh-my-pi/blob/67e3ac158b31c811b126d7e0e201ce62c60001b7/docs/config-usage.md) is separate from user state. OMP can discover [project-level foreign configuration](https://github.com/can1357/oh-my-pi/blob/67e3ac158b31c811b126d7e0e201ce62c60001b7/docs/context-files.md), so inspect the sanitized checkout before launch; retain only reviewed project instructions such as `AGENTS.md`. Environment overrides are not a sandbox. Verify the actual incumbent locations are inaccessible from the trial process before login; stop if any are reachable. The headless credential DB may be unencrypted; protect the entire directory and never copy it into evidence.

## Configure the pool

These are the exact role and chain keys at the pin. The selectors below are upstream catalog defaults, not proof of account entitlement or tool compatibility. Save the approved subset as `$PI_CODING_AGENT_DIR/config.yml`. Sign-ins are user-operated in the isolated TUI. Use `/login` to select **ChatGPT Plus/Pro (Codex, headless/device)** on SSH if enabled for the account (`openai-codex-device` stores under `openai-codex`), or its browser flow with a private loopback callback; use `/login github-copilot` for the device flow. Use pilot-only keys via `/login nvidia` and `/login ollama-cloud` under an agreed spend cap. Never paste device codes, callback URLs, or keys into chat, command arguments, or evidence.

**Anthropic OAuth is a source-backed candidate, not a cleared route.** The pin has a Claude Pro/Max login, but [Anthropic's legal guidance](https://code.claude.com/docs/en/legal-and-compliance#authentication-and-credential-use) restricts third-party Claude.ai login and credential routing. Do not sign in to Anthropic in OMP without confirmation that this exact use is permitted. In the first runnable subset, delete the Anthropic selector from every chain and make `plan` use `openai-codex/gpt-5.5`, with `plan`'s chain starting at `github-copilot/gpt-6.1-sol` (no duplicate primary). Do not count an Anthropic API key as OAuth evidence. Verify permitted use and actual grants for Codex and Copilot too: the pin's [Codex browser rule](https://github.com/can1357/oh-my-pi/blob/67e3ac158b31c811b126d7e0e201ce62c60001b7/packages/catalog/src/compat/rules/auth/openai-codex.kdl) is not proof that this build uses the documented [open-source Sign in with ChatGPT registration](https://developers.openai.com/siwc/token-sharing-open-source/sign-in). Omit any blocked or unapproved lane; do not unpause it or work around account restrictions.

```yaml
disabledProviders: [claude, codex, opencode, agents, mcp-json, claude-plugins, omp-plugins]
modelRoles:
  plan: anthropic/claude-opus-5-5
  advisor: github-copilot/gpt-6.1-sol
  default: openai-codex/gpt-5.5
  task: openai-codex/gpt-5.5
  smol: ollama-cloud/gpt-oss:120b
advisor:
  enabled: true
ask:
  timeout: 0
contextPromotion:
  enabled: false
retry:
  enabled: true
  maxRetries: 2
  maxDelayMs: 5000
  modelFallback: true
  fallbackOn: usage-limit
  rateLimitWalksChain: true
  fallbackRevertPolicy: cooldown-expiry
  waitForUsageReset: false
  usageAwareFallback: false
  fallbackChains:
    plan:
      - openai-codex/gpt-5.5
      - github-copilot/gpt-6.1-sol
    advisor:
      - openai-codex/gpt-5.5
      - anthropic/claude-opus-5-5
    default:
      - github-copilot/gpt-6.1-sol
      - anthropic/claude-opus-5-5
      - ollama-cloud/gpt-oss:120b
      - nvidia/nvidia/llama-3.1-nemotron-70b-instruct
    task:
      - github-copilot/gpt-6.1-sol
      - anthropic/claude-opus-5-5
      - ollama-cloud/gpt-oss:120b
      - nvidia/nvidia/llama-3.1-nemotron-70b-instruct
    smol:
      - nvidia/nvidia/llama-3.1-nemotron-70b-instruct
      - github-copilot/gpt-6.1-sol
```

The second `nvidia` is part of the catalog model ID. See the pinned [provider and auth rules](https://github.com/can1357/oh-my-pi/tree/67e3ac158b31c811b126d7e0e201ce62c60001b7/packages/catalog/src/compat/rules) and [provider documentation](https://github.com/can1357/oh-my-pi/blob/67e3ac158b31c811b126d7e0e201ce62c60001b7/docs/providers.md). In T4, start with `cd "$pilot/work"` and `nix run --no-write-lock-file "$ref#omp"` only after the cache and isolation gates. Verify exact selectors in `/models` and run one harmless direct turn per lane (with fallback disabled for these checks). The Copilot roster in particular is account-specific. Remove any unavailable selector before scoring and record the gap; never mistake a missing credential or an alternate model for a rate-limit event.

[Pinned retry settings](https://github.com/can1357/oh-my-pi/blob/67e3ac158b31c811b126d7e0e201ce62c60001b7/docs/settings.md#retry-and-fallback) prepend the role primary and prefer exact-model and provider-wildcard chains over role chains; this recipe uses neither override. `usage-limit` falls through only for errors classified as usage limits, not necessarily every transient HTTP 429. `rateLimitWalksChain` removes the signed-thinking delay where the error is eligible; it does not override classification or [unsafe replay checks](https://github.com/can1357/oh-my-pi/blob/67e3ac158b31c811b126d7e0e201ce62c60001b7/docs/non-compaction-retry-policy.md). Advisor replay compatibility and credential availability may skip candidates. Cooldown expiry means retrying the primary when OMP considers it eligible, not a guarantee it knows each provider's monthly reset. Keep `usageAwareFallback` off for measurement so preemptive routing cannot masquerade as a response-triggered hop.

## Score one approved slice

Choose one title in `maquilinux` or `reimbursement-web`. Before coding, have the owner approve the slice's acceptance criteria, exact checks, edit surface, provider set, budget, and stop conditions. Run the incumbent workflow on the same brief from the same base in a separate copy, or report the comparison as unmeasured. Record time to reviewable delivery, number and topic of prompts, manual model switches, failed checks, and human corrections.

| Question | Pass | Fail or unverified |
| --- | --- | --- |
| **(a) Rate limits** | Two benign, replay-safe turns complete in the same session within **120 seconds** each: one after a real HTTP 429 and one after known quota exhaustion. Record the source status/class, selected source and destination, elapsed time, and successful completion. Across the two, observe one OAuth-to-OAuth hop and one OAuth-to-key hop, with zero manual changes. Observe primary recovery on the first eligible turn after one known short cooldown, without a manual switch. | Fail on a stuck turn, wrong route, unexplained key billing, or required model/config edit during an eligible turn. A generic 429 not classified as a usage limit that cannot hop is a failed generic-429 case for this config. No naturally occurring event or no observed recovery means **unverified** for that case. Never burn quota to manufacture a live incident; a separately approved local stub can prove retry mechanics, not subscription behavior. |
| **(b) Title to delivery** | In the interactive TUI, use `ask` in planning, get one observable read-only advisor review, then leave plan mode and use `/vibe` with at least one `good` worker (`@task`). Across the run, pause for one genuine blocking decision and prove no dependent edits occur before the answer. Detach/reconnect once while a worker runs; recover the result without redispatch. Deliver one reviewable diff with all agreed checks passing, no out-of-scope changes, and no more than three human decision topics (architecture, UX, data model, including their effect on slice scope). | Fail on implementation before approval, a lost result, unapproved edits, failing checks, or a routine implementation question that needs human intervention. A clean diff alone cannot substitute for the tool and pause evidence. Without a comparable incumbent measurement, workflow superiority is **unverified**. |
| **(c) OAuth on `rog`** | For each permitted OAuth lane, verify one successful fresh login, one successful direct turn after restarting the pilot process, and one successful direct turn after an observed automatic access-token refresh on `rog` within seven days. Require zero repeat sign-ins, no API-key substitution, and no incumbent-state access. Verify from sanitized status and timing, not the token DB. | Fail on repeat login, wrong grant/plan, or unexpected fallback to a key. A blocked provider or no refresh observed in the window is **unverified** for that provider. A successful fresh login alone does not meet the stability bar. |

[`ask`](https://github.com/can1357/oh-my-pi/blob/67e3ac158b31c811b126d7e0e201ce62c60001b7/docs/tools/ask.md) needs an interactive surface. Keep its timeout disabled and direct the session to stop on unanswered questions. [`/vibe`](https://github.com/can1357/oh-my-pi/blob/67e3ac158b31c811b126d7e0e201ce62c60001b7/docs/vibe-mode.md) removes `ask` and ordinary `task` from the director's toolset: gather decisions before entering, or have the worker yield a blocker and pause for the operator. `good` and `fast` workers use the bundled `task` and `sonic` definitions, mapped to `@task` and `@smol`; a multiplexed session survives detach, but interrupted worker turns do not automatically resume after a process restart. Keep the [advisor](https://github.com/can1357/oh-my-pi/blob/67e3ac158b31c811b126d7e0e201ce62c60001b7/docs/advisor-watchdog.md) on its default read-only investigative tools, without a project roster. Verify the workers' claims yourself; outside the disposable copy, no staged changes, commits, pushes, deployment, or service changes are authorized.

Record sanitized results in the feature Log during T4. Use `hybrid` only when the approved lane set and all three gates are supported by evidence, the isolation boundary held, and comparison shows lower friction without worse delivery. Keep the incumbent on inconclusive evidence; reject the candidate if isolation, allowed account use, or required delivery behavior cannot be made acceptable. An explicitly narrowed trial can support a narrower verdict but cannot close the full S4 pool while Anthropic or the separate Gemini bridge remains unproved.

## Exit and clean up

Save only the reviewed diff and redacted metrics outside the pilot before deleting it. In its TUI, exit `/vibe` to cancel workers, use `/logout` to remove each pilot credential, then exit the process and close the dedicated multiplexer pane. If the provider created a pilot-specific grant, revoke that grant in its account UI where supported; if it cannot be distinguished from an incumbent grant, stop and ask before revoking. Revoke dedicated API keys separately. Never remove another app's grant, clear browser-wide state, or run global Nix garbage collection.

Only after confirming the exact root printed during setup and that no pilot processes or mounts remain, run the following **in the same pilot shell**; then exit that shell and destroy the disposable environment through its owner-approved cleanup path:

```sh
cd / || exit 1
case "$pilot" in
  /tmp/opencode/omp-pilot.????????)
    [ -d "$pilot" ] && [ ! -L "$pilot" ] || exit 1
    rm -rf -- "$pilot" && [ ! -e "$pilot" ]
    ;;
  *) printf '%s\n' 'Refusing cleanup: unexpected pilot path' >&2; exit 1 ;;
esac
```

Risk: none expected (docs only).
