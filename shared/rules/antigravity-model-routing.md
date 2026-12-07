---
trigger: model_decision
description: "Antigravity model balance, subagent tier selection, and /swarm model routing; read before delegating subagents, launching /swarm, or recommending a model switch."
---

## Antigravity Model Balance & Routing

Default session baseline: `Orchestrator (Neon)` with Planner `Gemini 4 Neon (High)` and Executor `Gemini 4 Hydrogen (Medium)`. Keep `useG1Credits` disabled unless explicitly requested.

### Quota Pools

- **Gemini pool** (primary, high capacity): `gemini-4-neon-*`, `gemini-4-hydrogen-*`, `gemini-4-carbon-*`, and `Orchestrator`.
- **Claude partner pool** (separate, very small cap): `claude-opus-5-5-*` and `claude-sonnet-5-5-*`. Treat strictly as a one-shot second opinion when Gemini loops or for a single adversarial review; never run multi-turn workers or daily sessions on Antigravity's Claude pool. For sustained Claude/OpenAI/Ollama work, delegate through OpenCode (`opencode run --agent ...`).

### Gentle AI ODD Subagent Routing

Subagent invocation only supports coarse tiers (`inherit`, `flash_lite`, `flash`, `pro`). Keep Gentle AI's ODD delegation triggers unchanged and match tiers to role:

- **Mapping / exploration**: invoke `gentle-explore` (`flash`) or built-in `research` (`flash`).
- **Bounded parallel implementation (Writer trigger)**: invoke `gentle-worker` (`flash`) or a dynamically defined worker with `Model: "flash"`.
- **Independent high-risk verification (Verification trigger)**: invoke `gentle-verify` (`pro`).

### `/swarm` Exact Model Routing

When running `/swarm`, pin exact model IDs per role so parallel workers do not exhaust the 5-hour Gemini window:

- **Implementation workers**: `gemini-4-neon-low` (or `gemini-4-hydrogen-medium` for mechanical/high-volume edits).
- **Read-only investigators**: `gemini-4-hydrogen-medium`.
- **Verifier / deep security or concurrency audit**: `gemini-4-carbon-medium` (or `claude-opus-5-5-medium` for a single one-shot cross-family review).
- **Monitor**: `gemini-4-hydrogen-low`.

### Escalation Discipline

- Do not leave `xhigh` or `Carbon` pinned as the default daily session model.
- Escalate to `Gemini 4 Carbon (Medium)` only for deep architectural reviews, subtle state leaks, or concurrency bugs where Neon stalls.
