## Working in oh-my-pi

- Use `ask` only for decisions that are the user's: usage and UX, data model, architecture, and v1 slice boundaries. Decide everything else and record it.
- Plan before editing. For substantial work, write or read the feature document `odd/tasks/<feature>.md`, hand off by reference (document, task, `S#`) and never rewrite `## Specs` without a verbatim `## Log` entry.
- Delegate one bounded unit per `task`; do not split one behavior into separate code, test and docs workers.
- Gas Town campaigns are operated with `gastown-run`; never start, stop or reconfigure one unless the user asked.
- Read-only Gemini planning is available headless: `agy --mode plan --sandbox --output-format json --print-timeout 120s -p="<prompt>"`. Never reuse Antigravity credentials outside `agy`.
- Never commit, push, merge, activate, restart services or read secrets without explicit authorization in this session.
