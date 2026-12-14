---
description: Run a read-only planning or second-opinion turn through Antigravity CLI (Google AI Pro)
argument-hint: <planning question or scope>
---

Run a read-only planning turn through the official Antigravity CLI (`agy`) for: $ARGUMENTS

1. Invoke `agy` headlessly in read-only plan mode with a 120s timeout and JSON output:
   `agy --mode plan --sandbox --output-format json --print-timeout 120s -p="<focused prompt with exact repo paths and constraints>"`
2. Never pass secrets, credentials, or requests to edit files; `agy` stays strictly read-only.
3. Inspect the returned JSON (`status`, `response`), verify every file path or claim against the local repository, and present a concise synthesis before deciding next steps in `omp`.
