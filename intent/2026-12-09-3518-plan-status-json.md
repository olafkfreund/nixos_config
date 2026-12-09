---
status: approved
issue: 3518
author: olafkfreund
---

# Intent: plan step state as JSON

## Problem

While a task is being implemented, nothing reports which plan steps are done. The owner has to open the plan file
and read the Evidence lines. Tools that want to show progress (#3519, #3520) have nothing to read, and every
consumer would have to parse the plan again in its own way.

## Proposed outcome

- **O1.** `python3 -I scripts/check_plan_evidence.py --status-json plan/<slug>.md` prints one JSON document from
  the working-tree plan: its status, every step with its tier and state (`done`, `in-progress`, `left`), the
  step's evidence items, the deviations, the review-triage rounds and the Done-when rows.
- **O2.** A step is `done` when it has at least one non-red `- <n>:` Evidence line, `in-progress` when it is the
  first step that is not done, and `left` otherwise. A plan with no Done when table (older than #3517) still
  works, with an empty list of rows.
- **O3.** The artifact-workflow skill says to write a step's Evidence line in the commit that finishes the step,
  so the state is current during the work, not only at the end.
- **O4.** The JSON output is tested, and the gate's existing behaviour (`--base/--head`, `--pr-body`) is
  unchanged for every existing plan.

## Affected users and systems

- `scripts/check_plan_evidence.py` and its tests; the artifact-workflow skill.
- Every agent that writes plans (Claude, Codex, agy), through the skill.
- No host or service changes.

## Constraints

- Reuse `parse_plan`, `done_when` and the evidence grammar; no second parser.
- Read-only: `--status-json` never writes and needs no git history beyond the working tree.
- Python standard library only.

## Open questions

None.
