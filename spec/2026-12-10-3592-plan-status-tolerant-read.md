---
status: draft
issue: 3592
intent: intent/2026-12-10-3592-plan-status-tolerant-read.md
---

# Spec: the Herdr plan panel reads every repository's plans, not only ones that pass CI

## Design

One parser stays, with a loose mode used only by `--status-json`. Everything strict keeps today's code path.

### `scripts/check_plan_evidence.py`

- `parse_plan(source, strict=True)`. With `strict=False` it never raises for a field the panel can do
  without; it appends a short name to a `skipped` list instead and carries on:
  - **tiers**: the first word is read after stripping a trailing `:`, `,` or `—` (`"standard: …"` →
    `standard`). A word still outside light/standard/heavy, a bad entry or keys that do not match the
    steps give that step `tier: null` and add `tiers` to `skipped`.
  - **reviewers**: an entry that does not parse is ignored and adds `reviewers`.
  - **Done when**: a bad row makes `outcomes` null (unknown) and adds `done-when`.
  - **steps**: read in the first layout found under `## Steps`, in this order: top-level `N.` lines,
    `### N.`, `### Step N:` / `### Step N.`, `- **Step N`, `**Step N`. Each step is keyed by its own
    number; gaps and restarts are allowed (the first occurrence of a number wins). The step text is the
    rest of the marker line with `**`, `:` and leading punctuation trimmed. No step in any layout, or no
    `## Steps` section, gives `steps: null`.
- `plan_status(path, strict=True)` passes `strict` through. `--status-json` calls it with
  `strict=False`; `report()` (behind `--report` and `plan-report`), `--pr-body` and the CI path
  (`--event`) keep `strict=True` and do not change.
- Loose Evidence reading (only when `strict=False`), per step `n`:
  - `- n:` and `- n green:` count as done;
  - `- n (…):` counts as done unless the parenthesis starts with `failed`; `- n (not needed)` and
    `- n (passed …)` are done, `- n (failed, …)` is not;
  - `- n red:` stays the red list.
- When the plan has no `## Evidence` section at all, every step's state is `unknown` instead of the
  first one being `in-progress`: an older plan with no record says nothing about where it is.
- The JSON gains two fields, both present in every loose result: `skipped` (a list, empty when nothing
  was skipped) and `steps` / `outcomes` that may be `null`. A strict result is unchanged. `state` gains
  the value `unknown`.

### Panel: `home/development/herdr-app/mods/plan-progress/rows.js` and `main.js`

- `rowsOf`: `steps: null` → one row `steps could not be read` (dim) instead of step rows; `skipped`
  non-empty → one dim row `skipped: tiers, reviewers` (the names joined); `MARK.unknown` is `?`.
- `leftOf`: steps null or any `unknown` step → the step part reads `steps unknown`; outcomes null →
  the outcome part reads `outcomes unknown`. `nothing before merge` is shown only when both counts are
  known and zero.
- `main.js`: `plan-report` runs only when every step is `done` and `skipped` is empty, so a loose plan
  never gets the strict report's error as a second line.

### TUI plugin: `home/development/herdr-plugins/plan-progress/plan-pane.sh`

Its `jq` filters read `.steps[]`; they become `(.steps // [])[]`, and the all-done test also requires a
non-null array, so a null never breaks the pane.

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
- O3: fixtures for each older layout (`### N.`, `### Step N:`, `- **Step N:**`, `**Step N`) return
  their steps with `unknown` state when there is no Evidence; a plan without `## Steps` returns
  `steps: null`; `node test.mjs` shows `steps unknown` / `steps could not be read`, never `nothing
  before merge`. `home/development/herdr-plugins/plan-progress/test.sh` passes with a null-steps case.
  Rerunning the 40-checkout survey shows the `--status-json` error count fall to zero, or lists what
  remains.
- O4: the existing `scripts/test_check_plan_evidence.py` cases pass unchanged, and a new case asserts
  that `parse_plan(…, strict=True)` still raises the same error for every loose fixture; `--pr-body`
  and `--report` on this task's own plan give the same output before and after the change.
