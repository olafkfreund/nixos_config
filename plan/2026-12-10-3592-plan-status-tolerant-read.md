---
status: draft
issue: 3592
spec: spec/2026-12-10-3592-plan-status-tolerant-read.md
coders:
  1: codex   # another provider named: the owner asked for Codex and agy to implement (2026-12-10); small tricky parsing logic
  3: agy     # another provider named (same request); light, its Deps step 1 is done first
tiers:
  1: "standard — new loose-parse logic in check_plan_evidence.py with regression tests in test_check_plan_evidence.py"
  2: "standard — local new logic in rows.js and main.js, checked by node test.mjs and herdr-app check"
  3: "light — two jq filters in plan-pane.sh and two fixture cases in test.sh, which is the check"
  4: "light — two sentences in docs/applications/herdr.md; the check is markdownlint"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "agy (plan) — the owner asked for agy reviews on this task"
  - "claude (diff) — agent-team diff review; Codex and agy implement steps, so a fresh Claude reviews the diff"
files:
  - scripts/check_plan_evidence.py
  - scripts/test_check_plan_evidence.py
  - home/development/herdr-app/mods/plan-progress/rows.js
  - home/development/herdr-app/mods/plan-progress/main.js
  - home/development/herdr-app/mods/plan-progress/test.mjs
  - home/development/herdr-plugins/plan-progress/plan-pane.sh
  - home/development/herdr-plugins/plan-progress/test.sh
  - docs/applications/herdr.md
  - plan/2026-12-10-3592-plan-status-tolerant-read.md
dependencies: []
---

# Plan: the Herdr plan panel reads every repository's plans, not only ones that pass CI

Approved decisions, carried from the spec:

- **D1.** Older-layout plans are read, with completion `unknown` when there is no Evidence (owner, 2026-12-10).
- **D2.** Loose reading is a `strict=False` mode of the existing `parse_plan`, not a second parser.
- **D3.** Only `--status-json` is loose. `--event` (CI), `--pr-body` and `--report` / `plan-report` keep
  `strict=True` and do not change.
- `--status-json` parses strictly first; only on a `ValueError` does it parse again loosely. Every result
  carries `"strict": true|false` (which parse succeeded) and `"skipped": [...]` (names of parts left out,
  empty when none). In a loose result `steps` and `outcomes` may be `null`, and a step `state` may be
  `unknown`.
- Loose field rules: a tier word is read after stripping a trailing `:`, `,` or `—`; a still-invalid word, a bad
  entry, a malformed quoted value (`scalar()` raising) or tier keys that do not match the steps give `tier: null`
  and add `tiers`. A bad reviewer entry or malformed quote is ignored and adds `reviewers`. A bad Done when row
  makes `outcomes` null and adds `done-when`.
- Loose step layouts, explicit headings first: `### Step N` (then `:`, `.` or `(`), `### N.`, `- **Step N`,
  `**Step N`, then top-level `N.` lines. A label may sit before the colon (`- **Step 3 (lead):**`). Steps are keyed
  by their own number; gaps are allowed; a number seen again ends the list there and adds `steps`. Text is the
  line with the marker, `**` and the label's colon removed. No step found, or no `## Steps`, gives `steps: null`.
- Evidence as `--status-json` reads it (both parses): `- n:` and `- n green:` are done; `- n (…):` is done only
  when the parenthesis starts with `not needed`, `passed` or `done`; any other parenthesis is not; `- n red:` stays
  the red list. A plan in this repository's own form reads exactly as today.
- No `## Evidence` heading at all (tracked as a heading, not an empty section): every step is `unknown`.
- Panel: `steps: null` → a dim row `steps could not be read`; non-empty `skipped` → a dim row
  `skipped: <names joined by ", ">`; `unknown` is marked `?`. The left line: steps null, any `unknown` step or
  `steps` in `skipped` → `steps unknown`; outcomes null → `outcomes unknown` with the `after merge` count left
  out; `nothing before merge` only when both counts are known and zero. `plan-report` runs only when every step is
  `done` and `strict` is true.
- TUI plugin: `(.steps // [])[]` and `(.outcomes // [])[]`, one `steps could not be read` line when steps is
  null, and `plan-report` only when every step is done and `.strict == true`.
- Rejected: editing other repositories' plans; a tolerant parser in JavaScript; relaxing the strict parser.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a plan with "standard: …" tiers shows its steps, each state agreeing with its Evidence | fixture tests in step 1, then on p620 after the deploy plan-status on agent-mcp's 2026-12-10-98-herdr-app-mode.md and the panel on that worktree | post-merge |
| O2 a plan breaking a rule the panel does not need still shows its steps and outcomes, with one skipped line | test_check_plan_evidence.py LooseStatus cases and node test.mjs skipped row | pre-merge |
| O3 an unreadable count says unknown; unreadable steps say so instead of the raw error | test_check_plan_evidence.py layout cases, node test.mjs left-line cases, test.sh null cases | pre-merge |
| O4 CI, --pr-body and --report accept and reject exactly as today | the strict-still-raises test, the existing suite, and --pr-body / --report on this plan matching main's output | pre-merge |

## Steps

1. `scripts/check_plan_evidence.py` `parse_plan` (lines 130-180), `done_when` (183-196), `plan_status` (233-268)
   and the `--status-json` branch of `main` (line 518); tests in `scripts/test_check_plan_evidence.py`:
   - `parse_plan(source, strict=True)` and `done_when(sections, strict=True)`: with `strict=False`, apply the loose
     field and step rules above, collecting `skipped`; return it as a sixth value (strict callers ignore it). Track
     whether an `## Evidence` heading was seen.
   - `plan_status(path, strict=True)`: apply the Evidence rules above in both modes; add `strict` and `skipped`;
     allow `steps` / `outcomes` null; `unknown` state when there is no Evidence heading.
   - `--status-json`: call `plan_status(p)`; on `ValueError` call `plan_status(p, strict=False)`. `report()` stays
     on the strict default.
   - Tests: a new `LooseStatus(GateCase)` class beside `StatusJson` (line 534) with fixtures for the agent-mcp tier
     and Evidence forms (`"standard: …"`, `- 1 green:`, `- 3 (failed, …):`, `- 4 (not needed):`, `- 5 (passed, …):`,
     `- 6 (blocked):`), a bad reviewer, a bad Done when row, each older layout including `- **Step 3 (lead):**` and
     a `### Step N:` step whose body holds a numbered list, a numbering restart, no Evidence heading, and no
     `## Steps`. For every loose fixture, assert `parse_plan(source)` still raises the same error it raises on main.
     Update `test_status_json`'s expected dict with `"strict": True, "skipped": []` and nothing else.
   - Verify: `python3 -I scripts/test_check_plan_evidence.py` → OK; `python3 -I scripts/check_plan_evidence.py
     --pr-body plan/2026-12-10-3592-plan-status-tolerant-read.md` and `--report` of the same plan are byte-identical
     to main's checker output (run main's copy from `git show origin/main:scripts/check_plan_evidence.py`).
   Deps: none
   Traps: the checker runs as `python3 -I`, standard library only; plain `#` comments end a scalar (`scalar()`);
   keep the strict path's error strings unchanged, the PR gate prints them.
2. `home/development/herdr-app/mods/plan-progress/rows.js` (`MARK` line 2, `rowsOf` 6-21, `leftOf` 83-91),
   `main.js` (lines 66-69) and `test.mjs`:
   - `MARK.unknown = "?"`; `rowsOf`: `steps === null` → dim `steps could not be read`; non-empty `skipped` → dim
     `skipped: …`; `leftOf` per the left-line rules above.
   - `main.js`: run `plan-report` only when the parsed status has `strict === true` and every step is `done`.
   - `test.mjs`: cases for null steps, an unknown step, `steps` in skipped, null outcomes (no `after merge`), a
     skipped row, and the report guard's condition if it is factored into `rows.js`.
   - Verify: `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok; `herdr-app check
     home/development/herdr-app/mods/plan-progress` passes.
   Deps: 1 (the JSON shape)
   Traps: the mod runs in the app's JS, no Node APIs in `rows.js` or `main.js`; `checking()` must keep skipping
   `refresh`.
3. `home/development/herdr-plugins/plan-progress/plan-pane.sh` (lines 23-32) and `test.sh`:
   - `(.steps // [])[]`, `(.outcomes // [])[]`, a `steps could not be read` line when `.steps == null`, and the
     all-done test becomes `.strict == true and (.steps | length) > 0 and all(.steps[]; .state == "done")`.
   - `test.sh`: a plan without `## Steps` and a plan with a bad Done when row, each printing without a jq error
     and without the report line.
   - Verify: `bash home/development/herdr-plugins/plan-progress/test.sh` → ok.
   Deps: 1
   Traps: `test.sh` runs the worktree's checker, so step 1 must be in place; `@path@` is substituted by the test.
4. `docs/applications/herdr.md` `## Plan progress` (line 66): two sentences saying the panel reads any
   repository's plan loosely (steps, `?` for unknown, a `skipped:` line) while CI stays strict.
   - Verify: `npx -y markdownlint-cli2 docs/applications/herdr.md` → 0 issues.
   Deps: 2
   Traps: the docs nav is unchanged, so `mkdocs.yml` and `mkdocs-full.yml` need no edit.

## Post-merge

1. `just validate`, `just test-host p620`, `just test-host razer`; announce on `#agents:freundcloud.org.uk`, then
   `just p620` and `just deploy-via-p620 razer`.
2. O1: on p620, `plan-status plan/2026-12-10-98-herdr-app-mode.md` in agent-mcp's checkout shows its steps with
   step states matching its Evidence and `"strict": false`; focus an agent-mcp pane and `herdr-app shot` the panel.
3. Rerun the 40-checkout survey with `--status-json` and post the remaining error count on the issue.

## Tests

- `python3 -I scripts/test_check_plan_evidence.py` → OK
- `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok
- `bash home/development/herdr-plugins/plan-progress/test.sh` → ok
- `herdr-app check home/development/herdr-app/mods/plan-progress` → passes

## Rollback

Revert the merge commit and redeploy p620 and razer. No state is stored; the panel goes back to the raw error.

## Deviations

None yet.

## Evidence

## Review triage
