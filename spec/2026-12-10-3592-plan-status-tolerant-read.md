---
status: approved
issue: 3592
intent: intent/2026-12-10-3592-plan-status-tolerant-read.md
---

# Spec: the Herdr plan panel reads every repository's plans, not only ones that pass CI

## Design

One parser stays, with a loose mode used only by `--status-json`. Everything strict keeps today's code path.

### `scripts/check_plan_evidence.py`

- `parse_plan(source, strict=True, skipped=None)`; its return shape is unchanged, and the loose mode
  appends to the `skipped` list it is given. With `strict=False` it never raises for a field the panel can do
  without; it appends a short name to a `skipped` list instead and carries on:
  - **tiers**: the first word is read after stripping a trailing `:`, `,` or `—` (`"standard: …"` →
    `standard`). A word still outside light/standard/heavy, a bad entry, a malformed quoted value
    (`scalar()` raising) or keys that do not match the steps give that step `tier: null` and add `tiers`
    to `skipped`.
  - **reviewers**: an entry that does not parse, or a malformed quoted value, is ignored and adds
    `reviewers`.
  - **Done when**: a bad row makes `outcomes` null (unknown) and adds `done-when`.
  - **steps**: read in the first layout found under `## Steps`, explicit headings first so a numbered
    list inside a step body is never taken for steps: `### Step N` (followed by `:`, `.` or a
    parenthesis), `### N.`, `- **Step N`, `**Step N`, then top-level `N.` lines. A marker may carry a
    label before its colon (`- **Step 3 (lead):**`). Each step is keyed by its own number, and gaps are
    allowed. A number seen a second time (a restart) ends the list there and adds `steps` to `skipped`,
    so the panel never counts a later phase as done. The step text is the rest of the marker line with
    the marker, `**` and the label's colon removed. No step in any layout, or no `## Steps` section,
    gives `steps: null`.
- `plan_status(path, loose=False)`: `report()` (behind `--report` and `plan-report`) keeps the
  default and reads exactly as today, Evidence included. `--pr-body` and the CI path (`--event`) do
  not call it and do not change.
- `--status-json` calls `plan_status(path, loose=True)`, which always reads with `strict=False` (a
  strict parse can succeed and still be wrong: a `### Step N:` plan with a numbered list in a step
  body parses strictly as that list). Its result carries `"strict": true` when the strict parse and
  `done_when` would also succeed on the same text, else `false`.
- Evidence as `--status-json` reads it (`loose=True` only), per step `n`:
  - `- n:` and `- n green:` count as done;
  - `- n (…):` counts as done only when the parenthesis starts with `not needed`, `passed` or `done`
    (agent-mcp writes `- 4 (not needed): …` and `- 3 (passed, …): …`); any other parenthesis
    (`failed, …`, `blocked`, `pending`) does not count;
  - `- n red:` stays the red list.

  A plan written in this repository's form reads exactly as today: these forms only add to it.
- When the plan has no `## Evidence` heading at all (tracked as a heading, not as an empty section),
  every step's state is `unknown` instead of the first one being `in-progress`: an older plan with no
  record says nothing about where it is.
- The JSON gains `strict` (bool) and `skipped` (a list, empty when nothing was skipped) in every
  result; in a loose result `steps` and `outcomes` may be `null`, and `state` gains the value
  `unknown`.

### Panel: `home/development/herdr-app/mods/plan-progress/rows.js` and `main.js`

- `rowsOf`: `steps: null` → one row `steps could not be read` (dim) instead of step rows; `skipped`
  non-empty → one dim row `skipped: tiers, reviewers` (the names joined); `MARK.unknown` is `?`.
- `leftOf`: steps null, any `unknown` step or `steps` in `skipped` → the step part reads
  `steps unknown`; outcomes null → the outcome part reads `outcomes unknown` and the `after merge`
  count is left out. `nothing before merge` is shown only when both counts are known and zero.
- `main.js`: `plan-report` runs only when every step is `done` and `strict` is true, so a plan read
  loosely never gets the strict report's error as a second line.

### TUI plugin: `home/development/herdr-plugins/plan-progress/plan-pane.sh`

Its `jq` filters read `.steps[]` and `.outcomes[]`; they become `(.steps // [])[]` and
`(.outcomes // [])[]`, with one `steps could not be read` line when steps is null. The all-done test
that runs `plan-report` also requires `.strict == true`, the same rule as the app.

## Decisions

- **D1.** Older-layout plans are read (owner, 2026-12-10, answering the intent's open question), with
  completion `unknown` when there is no Evidence.
- **D2.** Loose reading is a mode of the existing parser, not a second parser, so the two cannot drift
  on the parts they share.
- **D3.** Only `--status-json` is loose. Nothing that gates or reports changes.

## Alternatives rejected

- **Fix agent-mcp's and the other repositories' plans.** Those repositories follow their own
  conventions, and the intent rules out editing them.
- **A separate tolerant parser in the panel (JavaScript).** It would duplicate the step, tier and
  evidence rules and drift from the checker.
- **Relax the strict parser everywhere.** CI would accept plans it rejects today (O4).
- **Show the raw error with a hint.** The owner still could not see the steps.

## Risks

- The new JSON fields reach both consumers on p620 and razer: the app mod and the TUI plugin. A
  consumer that is not updated would break on `steps: null`; both are in this change, and a grep for
  `plan-status` finds no others.
- A loose layout guess can number steps wrongly in an unusual plan. The panel is read-only, so the worst
  case is a wrong row, not a wrong gate.
- `plan-status` is the store copy from main, so the change reaches the panel only after merge and a
  deploy of both hosts.

## Verification

- O1: new cases in `scripts/test_check_plan_evidence.py` with a fixture copying the agent-mcp tier and
  Evidence forms (`"standard: …"`, `- 1 green:`, `- 3 (failed, …)`, `- 4 (not needed)`): step 3 is
  the in-progress one, steps 1, 2 and 4 are done. After the deploy, the panel on agent-mcp's
  `2026-12-10-98-herdr-app-mode.md` shows its steps (post-merge).
- O2: fixtures with a bad reviewer, a bad tier word and a bad Done when row return the steps,
  `skipped` names the field, and `node test.mjs` shows the `skipped:` row.
- O3: fixtures for each older layout (`### N.`, `### Step N:`, `- **Step N:**`, `- **Step N (lead):**`,
  `**Step N`, and a `### Step N:` plan whose step body holds a numbered list) return
  their steps with `unknown` state when there is no Evidence; a plan without `## Steps` returns
  `steps: null`; `node test.mjs` shows `steps unknown` / `steps could not be read`, never `nothing
  before merge`. A restart fixture lists the steps before it and reports `steps unknown`.
  `home/development/herdr-plugins/plan-progress/test.sh` passes with null-steps and null-outcomes cases.
  Rerunning the 40-checkout survey shows the `--status-json` error count fall to zero, or lists what
  remains.
- O4: the existing `scripts/test_check_plan_evidence.py` cases pass (the `--status-json` expectation
  gains only `strict` and `skipped`). For every loose fixture, the strict functions (`parse_plan`,
  `done_when`) and `--report` give the same result or error as main's copy of the checker, including
  a plan with `- 1 green:` Evidence and one with no Evidence heading. `--pr-body` on this task's plan is
  byte-identical to main's.
