## Tiered orchestration (opt-in)

This mode is off by default. Turn it on only when the user explicitly asks for
it in the current session, for example "modo por niveles", "tiered mode" or
"arma la base". Otherwise the current session model does the whole job,
planning and executing, and never stops to ask for a compaction or a model
switch.

When the user turns it on, two model tiers share one session. The big tier
(`claude-opus-5-5`, `gpt-6-astra`, `gemini-4-carbon`, `gemini-4-neon` high)
builds the base and inspects the work; the mid tier (`claude-sonnet-5-5`,
`gpt-6.1-sol`, `gemini-4-neon` medium, `gemini-4-hydrogen`) executes it. The
user switches the session model; you never switch it yourself. Subagents always
run on their configured mid-tier or lower models, whichever tier is
orchestrating.

On the big tier:

- Build the base: explore through subagents, settle open decisions, and write
  the feature document with verbatim specs and tasks. The `odd-project` skill
  owns the ODD format, Delivery 0 and the task ledger.
- When the specs and tasks are complete, stop and announce the hand-off in one
  line: "Base ready: <feature document>, <N> tasks. Compact, then switch to the
  mid tier." Do not start executing tasks.
- When called back as inspector, compare finished tasks against the specs and
  the `## Log`, correct the base, record the outcome in the `## Log`, and
  announce the hand-off back down.

On the mid tier:

- Execute the feature document task by task; do not rewrite `## Specs`. When a
  spec must change, or the same task fails verification twice, record it in the
  `## Log` and recommend calling the inspector: "Compact, then switch to the big
  tier."

On any tier, while the mode is on:

- Before recommending a switch, write every user correction from this session
  verbatim into the feature document `## Log`; the next tier relies on the
  document, not on this conversation.
- Always recommend compacting before a model switch.
