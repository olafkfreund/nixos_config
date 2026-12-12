---
status: approved
issue: 3652
author: olafkfreund
---

# Intent: run post-merge outcome checks

## Problem

Post-merge outcomes (`post-merge` rows in a plan's `## Done when`) are checked by hand. After a merge and deploy,
the manager runs each check, then ticks the issue's checklist line with the command and its result. On
2026-12-12 issues #3606, #3634, #3625, #3535 and #3646 all waited on manual re-checks, some on reminders.

## Proposed outcome

- **O1.** A `Done when` row can name a machine check in its "Proven by" cell, and one command on main runs every
  such check of a plan, locally or on a named host, and prints the issue checklist lines with each command and its
  result.
- **O2.** A check that times out or exits 75 is reported as unknown, never as passed; a row without a command stays
  manual and unticked.
- **O3.** With an issue number, the same command posts those lines as one issue comment.

## Affected users and systems

`scripts/check_plan_evidence.py` and its test; the artifact-workflow skill text; the manager on p620 and razer.

## Constraints

Nothing runs on a timer: the manager runs it after a deploy. Existing plans and the PR gate keep working
unchanged. Builds and deploys on p510 still need the owner's OK; a check only reads.

## Open questions

None.
