---
status: approved
issue: 3913
tiers:
  1: "standard — deletes a script, its test and the test's recipe line; three files, no new logic"
  2: "light — one skill paragraph and one documentation sentence, checked by markdownlint and a search"
reviewers:
  - codex (plan) # agent-team mode, step 1 is standard
  - codex (diff) # agent-team mode; Claude implements
files:
  - home/development/claude-code-skills/handoff/route-outcomes.py
  - home/development/claude-code-skills/handoff/route-outcomes.test.py
  - home/development/claude-code-skills/handoff/SKILL.md
  - Justfile
  - docs/tooling/token-budget.md
  - plan/2026-12-23-3913-retire-route-outcomes.md
dependencies: []
---

# Plan: retire route-outcomes.py

## Why

The handoff skill records every tiered step twice: with `agent-mcp runs label` and with `route-outcomes.py record`.
Issue 3703 retires the second one when both records agree, planned for 2027-01-14. This plan does it now; it has its own
issue because the plan checker accepts single-file plans only from issue 3767 on.

They were compared run by run on 2026-12-23, over 2026-12-14 to 2026-12-23. The old record has 205 steps. For 163 of
them agent-mcp has a label for the same last run, and all 163 agree (160 passes, 3 failures). The other 42 are all from
14 to 16 December, when labelling was new; none is missing since 17 December. The owner approved retiring it now, on
2026-12-23, with the merge and the deploy to p620 and razer.

## Proposed outcome

- **O1.** The script and its test are gone, and nothing in the repository outside the artifact folders names them.
- **O2.** The handoff skill still tells the manager to label every finished attempt with `agent-mcp runs label`.
- **O3.** After the deploy, the handoff skill on p620 and razer has no script and no `record` instruction, and neither
  host has a failed unit.

## Design

Delete both files, the recipe line that runs the test, and the skill paragraph with the `record` command. The labelling
paragraph above it stays unchanged. `docs/tooling/token-budget.md` names agent-mcp's own report instead.

Rejected: waiting for 14 January (the last week has no gap and no mismatch), and importing the old lines into agent-mcp
(its picks use its own labels, and the 42 extra lines are from the first three days).

Risk: a session that loaded the skill before the deploy may still call the script and get "No such file". It loses only
the duplicate record. The data file `~/.local/state/route-outcomes/outcomes.jsonl` stays where it is.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the script and its test are gone and nothing names them | `git ls-files` finds neither file, and a search without `intent/`, `spec/` and `plan/` finds no mention | pre-merge |
| O2 the skill still asks for a label on every attempt | the labelling paragraph of `SKILL.md` is unchanged: every finished attempt, a pass included, with the command | pre-merge |
| O3 the deployed skill has no script and no `record` instruction, and no unit failed | on p620 and razer: both installed skill folders hold only `SKILL.md`, it has no `record` instruction, and `systemctl --failed` is empty for system and user | post-merge |

## Steps

1. Delete `home/development/claude-code-skills/handoff/route-outcomes.py` and `route-outcomes.test.py`, and the line in
   `Justfile` (198) that runs the test → verify by `just --list` and by building the p620 and razer configurations
   Deps: none
   Traps: build on p620 only, and do not deploy from the branch
   Skills: none
2. `home/development/claude-code-skills/handoff/SKILL.md` (149-153): delete the paragraph about recording the outcome.
   `docs/tooling/token-budget.md` (37-38): name `agent-mcp runs report --since <UTC time> --by route` as the source of
   passes and escalations, and say that it counts every attempt after the first on a task as an escalation, also on the
   same rung (the old report counted a step once, and only when it reached a higher tier) → verify by markdownlint and
   the search for O1
   Deps: 1
   Traps: never start a markdown line with an issue number
   Skills: none

## Post-merge

1. Deploy p620 and razer, then check O3. p510 gets the change with its next approved deploy.

## Tests

- `git grep -n route-outcomes -- . ':!plan' ':!spec' ':!intent'` prints nothing.
- `just test-guards` passes without the removed line.

## Rollback

Revert the PR and deploy again. The old data file is untouched, so recording would continue where it stopped.

## Deviations

None yet.

## Evidence

None yet.

## Review triage

None yet.
