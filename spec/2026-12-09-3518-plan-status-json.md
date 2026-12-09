---
status: approved
issue: 3518
intent: intent/2026-12-09-3518-plan-status-json.md
---

# Spec: plan step state as JSON

## Design

A new read-only mode in `scripts/check_plan_evidence.py`:

```text
python3 -I scripts/check_plan_evidence.py --status-json plan/<slug>.md
```

- It reads the plan from the working tree (`Path.read_text`), not from a git revision, so it shows work that is
  not yet committed. It runs no git command.
- It parses with the existing `parse_plan` and `done_when`; nothing else parses the plan.
- Evidence lines are read with the existing line grammar (`- <n>: item`, `- <n> red: item`, `- O<n>: item`), but
  items are not validated against git: status is a view, the gate stays the judge.
- Output, one JSON object on stdout:

```json
{
  "plan": "plan/<slug>.md",
  "issue": 3518,
  "status": "approved",
  "steps": [{"n": 1, "text": "…", "tier": "standard", "state": "done", "evidence": ["…"], "red": ["…"]}],
  "outcomes": [{"id": "O1", "text": "…", "when": "pre-merge", "evidence": ["…"]}],
  "deviations": ["…"],
  "triage": ["…"]
}
```

- `text` is the step line without its number. `tier` is `null` when the plan has no `tiers:`.
- State: a step with at least one non-red evidence line is `done`; the first step that is not done is
  `in-progress`; the rest are `left`. An older plan without a Done when table gives `"outcomes": []`.
- `deviations` and `triage` are the non-blank lines of those sections, as written.
- A plan that does not parse prints `{"plan": …, "error": "<message>"}` and exits 2, so a consumer can show the
  message. Success exits 0.
- `--status-json` is handled before the gate's `--base/--head` argument check, and does not change any other mode.

The artifact-workflow skill (`home/development/claude-code-skills/artifact-workflow/SKILL.md`) gains one rule:
write a step's `- <n>:` Evidence line in the commit that finishes the step, so `--status-json` is current while
the work goes on. The approval digest already ignores `## Evidence`, so this needs no re-approval.

## Alternatives rejected

- **A separate `plan_status.py`.** It would import or copy the parser; one script with one parser is simpler, and
  the gate and the view cannot drift apart.
- **Validating evidence items in the status.** It needs git and a head revision, and duplicates the gate. The
  view shows what the plan says; CI says whether it holds.
- **State from commits** (step mentioned in a commit message). Commit messages are free text; the Evidence line
  is the existing, checked record.

## Risks

- A plan whose Evidence lines are only written at the end shows every step `left` until then. The skill rule
  addresses this; nothing enforces it.
- Adding the mode to `main` could change the gate's argument handling. Covered by the existing tests and the
  206-plan byte-identical comparison used in #3517.

## Verification

- O1: a test runs `--status-json` on the #3517 fixture and compares the parsed JSON with the expected object.
- O2: tests for the three states (none done, some done, all done), a red-only line not counting as done, and an
  older plan with no Done when table giving `outcomes: []`; a malformed plan exits 2 with an `error` field.
- O3: the skill diff, reviewed; `markdownlint` passes.
- O4: the full `test_check_plan_evidence` suite passes, and the old and new checker give byte-identical
  `--pr-body` output for every existing plan.
