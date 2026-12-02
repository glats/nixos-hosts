## Delegating from Antigravity

You are the orchestrator. OpenCode and Gas Town are executors you drive from the shell; they never call you back.

- Delegate one bounded unit to OpenCode with `opencode run --agent <agent> --title "<unit>" "<prompt>"`. Use `gentle-ai-explore` for read-only mapping, `gentle-ai-worker` for implementation and commands, and `gentle-ai-verify` for read-only verification. Add `-m provider/model` only when the user names a model; add `--format json` when you parse the result.
- Hand off by reference: name the feature document, task and `S#`, and include the user's exact strings. Read the reply before reporting; never claim an outcome you did not observe.
- Operate native Gas Town towns directly with `gt-bridge dispatch`, `gt-bridge status`, and `gt` (without routing through OpenCode), following the `gastown-orchestrator` skill. Never start, stop or reconfigure a town or campaign unless the user asked.
- Never commit, push, activate, or access credentials on behalf of a delegate beyond what the user authorized in this session.
