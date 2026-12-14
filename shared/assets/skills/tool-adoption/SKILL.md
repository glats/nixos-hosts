---
name: tool-adoption
description: "Trigger: new tool, CLI, MCP, worth it, tool exploration, try tools, coexist, replace, consolidate. Evaluate fit and evolution without status-quo or novelty bias."
license: MIT
metadata:
  author: "glats"
  version: "1.6"
---

## Activation Contract

Use for external tools, repositories, CLIs, MCPs, skills, apps, viewers, or
services: evaluating adoption, exploring capabilities, or coexisting with
current tools. Explore before proposing or installing.

## Hard Rules

- Follow the user's goal: replace, consolidate, add capability, learn, or
  coexist. The user's standing preference is to evolve the stack rather than
  preserve it; when no goal is stated, ask whether the candidate moves the stack
  forward, not whether today's workflow needs it. Ask only when an unresolved
  choice changes the next safe step.
- Judge baseline and candidate symmetrically. The incumbent earns no default
  win: familiarity, sunk configuration, and existing integration are switching
  costs to weigh, not evidence of fit. Novelty is not evidence either.
- Staying has costs too. Name the cost of `keep`: missed capability, upstream
  trajectory and maintenance health, ecosystem momentum, and accumulated glue.
  Mark unmeasured costs unknown on both sides.
- Value learning and user-accepted parallel maintenance. Retiring assets is a
  benefit, not a prerequisite. `keep` is a verdict that needs evidence like any
  other, not the default when evidence is incomplete.
- Distinguish isolated or complementary stacks from overlapping tools sharing
  state or authority. Name ownership, recurring costs, permissions, and exit;
  do not veto coexistence solely because it adds maintenance.
- Enforce a recurring context-tax gate for AI tooling: measure exact tool count
  and raw schema or skill-frontmatter bytes before recommending any MCP server
  or skill pack. Prefer zero-tax CLIs (such as `gh`, `ast-grep`, `rg`, `rtk`)
  plus a narrow skill over an always-on MCP when both solve the task; default
  niche or heavy MCPs (>10 tools or domain-specific) to opt-in, project scope,
  or `--only-mcp`, and niche skills to `manualSkills`.
- Research before repository code: Context7, GitHub, Exa, and `nix_versions`
  from the nixos MCP. Missing evidence is unknown, not inferred support or safety.
- Keep initial evaluation read-only: no upstream `init`, installers,
  `curl | sh`, or `npx @latest`. Review generated instructions before copying.
  Require explicit trial or implementation approval; activation stays separate.

## Decision Gates

| Finding | Decision |
| --- | --- |
| Replacement goal; candidate matches required workflow and is ahead on capability or trajectory, switching cost accepted | `replace`, reversibly and pinned; a staged migration is fine. |
| Heavy or domain-specific MCP/skill (>10 tools or non-coding scope) with no session-wide need | Scope as opt-in (`--only-mcp`, project config, or `manualSkills`), or prefer zero-tax CLI; never enable globally by default. |
| Baseline is stagnating, losing upstream momentum, or accumulating glue | Propose a migration trial of the strongest candidate, even without a request to replace. |
| Consolidation goal; retires multiple assets without losing required capability | `consolidate`; report savings. |
| New capability or intentional coexistence serves the goal | Propose `hybrid`; name each role, isolation or shared boundary, owner, cost, and exit. |
| User wants exploration, or value/composition is unmeasured | Propose an isolated trial, even with documentation or overlapping features; do not demand proven superiority first. |
| Evidence meets only the learning goal, or added cost has no value toward the goal | `keep` with findings, or `reject` with reasons; no adoption required. |
| Security, target-platform, or ownership blocker | `defer` the affected scope; offer a narrower trial only if it avoids the blocker. |
| Independent lifecycle or risk profile | Separate change, not automatic rejection. |

## Execution Steps

1. Establish intent and canonical upstream, release, license, and install
   surface. Separate marketing, source evidence, and runtime observations.
2. Inspect pinning, updates, telemetry, processes, listeners, GUI needs, network,
   local state, recurring prompt/tool-schema token tax, filesystem access, secrets, and open security issues.
3. Map distinct integration classes: skills, MCPs, Home Manager packages,
   services, and Go-only helpers under `pkgs/nixos-scripts/`. Check target hosts
   first; report Linux and arm64-darwin coverage without requiring every host
   for a deliberately host-scoped pilot.
4. Compare workflow, capability, learning, maintenance, trajectory, and exit
   costs for both sides. State where the baseline wins and where the candidate
   wins, and the cost of staying. Use `references/isolated-trial.md` for approved
   experiments; findings never authorize adoption.
5. Delegate a read-only explorer only beyond the bounded mapping budget.
   Compare package-only, isolated pilot, managed integration, and no change
   proportionately; include target evaluation and rollback when proposing changes.
6. Edit skill sources only in `shared/assets/skills/`, never installed copies:
   `ai-assets-reconcile` refuses modified collisions. Use each target's separately
   authorized activation workflow; Linux `nixos-build test` is not universal.

## Output Contract

Return the user's goal, canonical source, baseline, evidence and unknowns,
and one provisional or supported verdict: `replace`, `consolidate`, `hybrid`,
`keep`, `defer`, or `reject`. Include benefits, costs, boundaries, integration
class, affected paths/hosts, and the smallest next step with required approval.
For `keep`, name the cost of staying and the re-entry conditions that would
flip the verdict; give re-entry conditions for blocked `defer` decisions too.
A trial is an instrument, not adoption; name its learning question and exit.

## References

Paths are relative to the repository root unless noted.

- `AGENTS.md` — repository architecture, Go-only policy, and Nix verification.
- `docs/rtk-pilot.md` — runtime-output and local-state risk analysis.
- `docs/browser-mcp-setup.md` — MCP and browser boundary example.
- `shared/ai-mcps.nix` — shared MCP inventory source.
- `references/isolated-trial.md` — trial boundaries, probes, and examples;
  relative to this skill directory.
