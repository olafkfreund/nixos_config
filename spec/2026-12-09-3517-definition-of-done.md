---
status: approved
issue: 3517
intent: intent/2026-12-09-3517-definition-of-done.md
---

# Spec: a checked definition of done for every task

## Design

Outcomes get ids in the intent, rows in the plan and evidence lines in the plan's Evidence section.
`scripts/check_plan_evidence.py` checks that the three line up.

- **Intent.** Each bullet of `## Proposed outcome` starts with its id: `- **O1.** <checkable
  statement>`, numbered from 1 with no gaps. The statement is observable ("a killed deploy's lock
  ends within 5 minutes"), not a task ("add a heartbeat").
- **Spec.** `## Verification

- O1 (intent outcomes have ids): a test intent with `- **O1.**`, `- **O2.**` parses; a gap or a
  repeat fails. This task's intent carries ids.
- O2 (the spec maps them): this spec's Verification is keyed by id; the skill's spec template says
  so. Reviewed, not machine-checked.
- O3 (plan has Done when): tests for a missing section, a missing row, an extra row and a bad
  `When`, each failing with a named error; a matching plan passes.
- O4 (CI enforces it): a plan implementing code without `- O<n>:` for a pre-merge outcome fails;
  with it, passes; a post-merge outcome without evidence passes. The checker passes on every
  committed plan below 3517 (`for p in plan/*.md`), so old plans keep passing.
- O5 (post-merge tracked): `--pr-body` output holds the unticked post-merge checklist line; the
  skill states the `Refs` and issue-checklist rule.
- O6 (shared key): the `Done when` ids are in the parsed plan the checker returns, for #3518 to
  emit; checked by a test on `parse_plan`'s result.
- `python3 -m unittest scripts/test_check_plan_evidence.py`, `just check-syntax`, `just validate`;
  this task's own plan passes the new rules in CI.
