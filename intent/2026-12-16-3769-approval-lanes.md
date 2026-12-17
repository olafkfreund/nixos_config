---
status: approved
issue: 3769
author: olafkfreund
---

# Intent: two approval lanes, one session per batch, and hooks that log instead of failing closed on a timeout

## Problem

A review of the month to 2026-12-16 on nixarchy (#2298 to #2302 came from the
same review) found three costs in how agent work is run. All three are set
by this repository: the managed policy
(`modules/programs/claude-code-managed-claude.md`), the `artifact-workflow`
skill, and the Claude Code hooks.

**The three gates have stopped working as review.** Every task that touches
more than one file needs an intent, a spec and a plan, each approved in its
own commit. Of 29 nixarchy tasks with both an intent and a plan approval on
`main`, the median time from one to the other was 20 minutes (75% within 72
minutes). "approved" was the owner's single commonest prompt. The defects
were found by the cross-provider plan and diff reviews (Codex and agy: 49
findings confirmed, 3 refuted), not at the gates. The fixed cost falls
hardest on small, reversible work: 108 approval commits in the month, many
for changes of a few lines.

**Sessions run for weeks.** 113 of the 120 context compactions in the month
happened in three sessions, some open for 22 days. A compacted session works
from a summary, re-reads what it lost, and is where lessons get relearned.
"status" and "continue" were among the owner's commonest prompts.

**Hooks fail closed on their own errors.** The digest counted 152 hook blocks.
They include hook *timeouts* that block the command being checked ("timed out;
blocking because onFailure is block") and two context-mode rules that
contradict each other. A block from a slow hook stops work for no reason. A
block that should not have fired cannot be told from one that should,
because nothing records why each block fired.

## Proposed outcome

- **O1.** The managed policy and the `artifact-workflow` skill define two
  lanes. **Light and standard** tasks (by the existing tier rubric) get one
  file, a combined intent and plan with scope, acceptance check and
  rollback, and one approval. **Heavy** tasks (security, secrets, money,
  migration, concurrency, deployment, CI gates) keep intent, spec and plan
  with their three approvals.
- **O2.** Both lanes keep the cross-provider plan review and diff review
  under agent-team mode, and "never self-approve". The plan-evidence checks
  (`scripts/check_plan_evidence.py`) accept the one-file form for the light
  lane and still enforce the three for heavy.
- **O3.** The policy says a session covers one batch of work. When the batch
  merges, the session writes a short handoff note (what is done, what is
  open, where) and the next batch starts fresh from it. A command or skill
  produces the note.
- **O4.** Every hook block is logged with the hook, the rule and the command
  (redacted). A hook that times out lets the command through and logs the
  timeout. Hooks that guard secrets or destructive actions are the exception:
  they keep failing closed.
- **O5.** After a week of the log, the rules that blocked wrongly are fixed or
  removed, and the two contradicting context-mode rules are reconciled.

## Affected users and systems

- `modules/programs/claude-code-managed-claude.md` and the module that
  installs it; the `artifact-workflow` skill; `scripts/check_plan_evidence.py`
  and its CI; the Claude Code hook configuration and the context-mode guard.
- Every repository that follows the managed policy (nixarchy first), every
  agent session, and the owner.
- p620 and razer after a deploy.

## Constraints

- Approvals stay the owner's, in both lanes. Nothing self-approves, and
  review output never approves.
- Plans already approved under the three-gate form stay valid; the checks
  must accept both forms.
- Secret- and destruction-guarding hooks keep failing closed (O4); the log
  holds no secret values.
- A deploy to p620 needs the runner queue clear and a bus announcement; p510
  needs the owner's OK.

## Open questions

- **Which lane is the default when a task's tier is unclear?** The
  recommendation is heavy: a task can be moved down after a look, and the
  cost of a wrong light lane is a skipped design review.
  Decided by the owner (2026-12-16): heavy.
- **The session cap:** one batch, or also a time limit (one day)? The
  recommendation is one batch, with a day as the outer limit.
  Decided by the owner (2026-12-16): one batch per session, with a day as the outer limit.
