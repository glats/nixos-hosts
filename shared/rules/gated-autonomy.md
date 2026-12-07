## Gated autonomy for mid-size tasks

Use this workflow for an authorized interactive task that needs several implementation and verification steps but fits one local reviewable delivery. The scope, expected outcome, and runnable checks must be clear. Handle trivial edits directly; this rule does not dispatch a Gas Town campaign.

Before the first source edit, state the observable acceptance criteria and the exact commands for the applicable gates: focused tests, repository lint, and target-specific checks as relevant. Then implement, run the gates, and fix failures within scope. Continue without routine progress check-ins or requests for permission to continue. After a failure, diagnose it before trying again; do not rerun a gate blindly.

"Exploremos" means read-only collaborative discovery of goals, architecture, infrastructure and strategy; prototypes require explicit authorization.
"Ejecuta" starts execution of only the agreed scope, once no unresolved decision blocks the first deliverable and its checks are stated; exploration alone never authorizes implementation.
Keep decided and open questions in the active feature's `## Log`; exploration is judgment, not avoidable intervention.
If a new product or architecture decision blocks a requirement, reopen only that requirement and ask; continue independent work only when no user question is outstanding.

Never make a gate pass by changing its entry point, rules, fixtures, baseline, or linter configuration; never skip or downgrade a required check. If changing a gate is itself the authorized task, declare how you will verify the change, including that it still rejects the intended violations.

Stop affected work only when:

1. All declared gates pass. Return the final diff and observed gate results for the user's semantic review. A user-approved repository `Delivery:` line may authorize local commits of verified work units on approved feature branches; ask on master/main and preserve signing and runtime consent.
2. A real product decision needs the user. Ask one focused question and wait.
3. The same gate fails twice with the same cause and there is no new hypothesis. Report the command, observed failure, and remaining work. Missing or unavailable proof is not a pass.
4. The next step is outside the authorized scope or requires consent. Do not stage or commit without a standing `Delivery:` grant or explicit authorization. Push, PR, merge, activation, deployment and secret access each require separate authorization; never bypass runtime or review consent. An unavailable or denied gate blocks the affected work only when no permitted route remains.

Keep running independent authorized steps unless a user question or consent prompt is outstanding. Once you ask, stop and wait; do not run independent steps while waiting. Repository policy and runtime permissions still apply. Automated gates do not replace the user's review of scope, design, and whether the tests prove the intended behavior.
