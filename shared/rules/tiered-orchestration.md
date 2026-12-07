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

## Gas Town hand-off

A base built for Gas Town carries an explicit dependency field on every
unchecked task:

    - [ ] T5 | S2, S3, S5 | Depends: T0 | Minimal Go bridge gt-bridge.

`Depends:` lists the task IDs that must land first, or `none`. It is the only
field `gt-bridge dispatch` reads: it reads the `## Tasks` section of the
document, so a checkbox in another section or inside a fenced example is prose.
Free-form prose in `Status:` (for example `pending (after T1-T4)`) is ignored.
A task without `Depends:`, and a dependency that names no task of that
section, both stop the hand-off before anything changes.

From "Base ready" there are two hand-offs:

- Short interactive work stays in this session: the mid tier executes it.
- Multi-day work goes to Gas Town:
  `gt-bridge dispatch --state <town-state> --repo <repo> --doc <feature-doc> --base <branch>`.
  Read the plan first with `--dry-run`. The bridge turns the unchecked tasks
  into beads, dependencies and a convoy, then exits. Gas Town never re-plans
  them, and the campaign keeps running after this session ends.

The big tier stays the inspector of a dispatched campaign: it compares the
finished work against the specs and the `## Log`, and corrects the document
when they drift.

Provider health of a native town is read with `gt-bridge status --state
<town-state>`. The declarative provider profile is
`home.gastown.providerProfile`; a staged profile shows up as
`profile pending restart` until the user restarts the town unit.
