---
status: approved
issue: 3592
spec: spec/2026-12-10-3592-plan-status-tolerant-read.md
coders:
  1: codex   # another provider named: the owner asked for Codex and agy to implement (2026-12-10); small tricky parsing logic
  3: agy     # another provider named (same request); light; its Deps step 1 is done first
tiers:
  1: "standard — new loose-parse logic in check_plan_evidence.py with regression tests in test_check_plan_evidence.py"
  2: "standard — local new logic in rows.js and main.js, checked by node test.mjs and herdr-app check"
  3: "light — two jq filters in plan-pane.sh and two fixture cases in test.sh, which is the check"
  4: "light — a few sentences in two sections of docs/applications/herdr.md; the check is markdownlint"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "agy (plan) — the owner asked for agy reviews on this task"
  - "claude (diff) — agent-team diff review of the Codex and agy steps (1, 3) by a fresh Claude"
  - "codex (diff) — agent-team diff review of the manager's steps (2, 4), a provider other than Claude"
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
- `--status-json` always reads loosely: `plan_status(path, loose=True)`. A strict parse can succeed and
  still be wrong (a `### Step N:` plan with a numbered list in a step body parses strictly as that list).
  Every result carries `"strict": true` when the strict `parse_plan` and `done_when` would also succeed on
  the same text, else `false`, and `"skipped": [...]` (names of parts left out, empty when none). `steps`
  and `outcomes` may be `null`, and a step `state` may be `unknown`.
- `parse_plan(source, strict=True, skipped=None)` keeps its return shape; the loose mode appends to the
  `skipped` list it is given. `report()` keeps `plan_status(path)` with `loose=False` and reads exactly as
  today, Evidence included; `--pr-body` and `--event` do not call `plan_status` and do not change.
- Loose field rules: a tier word is read after stripping a trailing `:`, `,` or `—`; a still-invalid word, a bad
  entry, a malformed quoted value (`scalar()` raising) or tier keys that do not match the steps give `tier: null`
  and add `tiers`. A bad reviewer entry or malformed quote is ignored and adds `reviewers`. A bad Done when row
  makes `outcomes` null and adds `done-when`.
- Loose step layouts, explicit headings first: `### Step N` (then `:`, `.` or `(`), `### N.`, `- **Step N`,
  `**Step N`, then top-level `N.` lines. A label may sit before the colon (`- **Step 3 (lead):**`). Steps are keyed
  by their own number; gaps are allowed; a number seen again ends the list there and adds `steps`. Text is the
  line with the marker, `**` and the label's colon removed. No step found, or no `## Steps`, gives `steps: null`.
- Evidence as `--status-json` reads it (`loose=True` only): `- n:` and `- n green:` are done; `- n (…):` is done only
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
| O1 a plan with "standard: …" tiers shows its steps, each state agreeing with its Evidence | step 1 fixtures; after the deploy, plan-status and the panel on agent-mcp's #98 plan | post-merge |
| O2 a plan breaking an unneeded rule still shows its steps and outcomes, with one skipped line | LooseStatus cases; test.mjs skipped row | pre-merge |
| O3 an unreadable count says unknown; unreadable steps say so instead of the raw error | layout cases; test.mjs left line; test.sh nulls | pre-merge |
| O4 CI, --pr-body and --report accept and reject exactly as today | main-parity test; existing suite; --pr-body equal to main | pre-merge |

## Steps

1. `scripts/check_plan_evidence.py` `parse_plan` (lines 130-180), `done_when` (183-196), `plan_status` (233-268)
   and the `--status-json` branch of `main` (line 518); tests in `scripts/test_check_plan_evidence.py`:
   - `parse_plan(source, strict=True, skipped=None)` and `done_when(sections, strict=True, skipped=None)`: with
     `strict=False`, apply the loose field and step rules above, appending to `skipped`. The return shape does not
     change, so the caller at line 577 and `report()` need no edit. Record whether an `## Evidence` heading was
     seen in a way strict callers ignore (for example a key in `sections` that cannot be a heading).
   - `plan_status(path, loose=False)`: `loose=False` is today's code, unchanged. `loose=True` parses with
     `strict=False`, applies the Evidence rules above, allows `steps` / `outcomes` null, marks steps `unknown`
     when there is no Evidence heading, and adds `strict` (try the strict `parse_plan` and `done_when` on the same
     text; true when neither raises) and `skipped`.
   - `--status-json`: call `plan_status(p, loose=True)`. `report()` keeps `plan_status(path)`.
   - Tests: a new `LooseStatus(GateCase)` class beside `StatusJson` (line 534) with fixtures for the agent-mcp tier
     and Evidence forms (`"standard: …"`, `- 1 green:`, `- 3 (failed, …):`, `- 4 (not needed):`, `- 5 (passed, …):`,
     `- 6 (blocked):`), a bad tier word (`"fast — …"`: that step's `tier` null, the steps and outcomes kept,
     `tiers` in `skipped`), a bad reviewer, a bad Done when row, each older layout including
     `- **Step 3 (lead):**`, a `### Step N:` plan whose step body holds a numbered list and has no other fault
     (the two heading texts and numbers come back through `--status-json`), a numbering restart, no Evidence
     heading, no `## Steps`, an all-done loose plan (`strict` false) and an all-done strict plan (`strict` true).
   - Main parity (O4): a test loads main's checker (`git show origin/main:scripts/check_plan_evidence.py`, skipped
     with a message when that ref is missing) and, for every fixture, asserts the strict `parse_plan` +
     `done_when` give the same value or the same error in both copies, and `--report` gives the same output,
     including a plan with `- 1 green:` Evidence and one with no Evidence heading.
     Update `test_status_json`'s expected dict with `"strict": True, "skipped": []` and nothing else.
   - Verify: `python3 -I scripts/test_check_plan_evidence.py` → OK; `python3 -I scripts/check_plan_evidence.py
     --pr-body plan/2026-12-10-3592-plan-status-tolerant-read.md` is byte-identical to main's copy's output.
   Deps: none
   Traps: the checker runs as `python3 -I`, standard library only; plain `#` comments end a scalar (`scalar()`);
   keep the strict path's error strings unchanged, the PR gate prints them.
2. `home/development/herdr-app/mods/plan-progress/rows.js` (`MARK` line 2, `rowsOf` 6-21, `leftOf` 83-92),
   `main.js` (lines 66-69) and `test.mjs`:
   - `MARK.unknown = "?"`; `rowsOf`: `steps === null` → dim `steps could not be read`; non-empty `skipped` → dim
     `skipped: …`; `leftOf` per the left-line rules above.
   - `main.js` (line 69, the call at 71): the report condition moves into an exported `rows.js` helper,
     `wantsReport(status)`: true only when `strict === true`, steps is a non-empty array and every step is `done`.
     `main.js` calls it instead of its inline test.
   - `test.mjs`: cases for null steps, an unknown step, `steps` in skipped, null outcomes (no `after merge`), a
     skipped row, and `wantsReport` false for an all-done loose status and true for an all-done strict one.
   - Verify: `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok; `herdr-app check
     home/development/herdr-app/mods/plan-progress` passes.
   Deps: 1 (the JSON shape)
   Traps: the mod runs in the app's JS, no Node APIs in `rows.js` or `main.js`; `checking()` must keep skipping
   `refresh`.
3. `home/development/herdr-plugins/plan-progress/plan-pane.sh` (lines 23-32) and `test.sh`:
   - `(.steps // [])[]`, `(.outcomes // [])[]`, a `steps could not be read` line when `.steps == null`, and the
     all-done test becomes `.strict == true and (.steps | length) > 0 and all(.steps[]; .state == "done")`.
   - `test.sh`: a plan without `## Steps` and a plan with a bad Done when row, each printing without a jq error;
     an all-done loose plan (a bad reviewer, every step with Evidence) whose pane has no report line (the fake
     `plan-report` records its calls, and the record stays empty); the existing all-done strict case still shows
     the report line.
   - Verify: `bash home/development/herdr-plugins/plan-progress/test.sh` → ok.
   Deps: 1
   Traps: `test.sh` runs the worktree's checker, so step 1 must be in place; `@path@` is substituted by the test.
4. `docs/applications/herdr.md`:
   - the herdr-app `plan-progress` paragraph (lines 417-421): one or two sentences saying it reads any
     repository's plan loosely (steps, `?` for unknown, a `skipped:` line, `steps unknown` in the left line) while
     CI stays strict, and that the gap count appears only for a plan that passes the strict check;
   - `## Plan progress (nixos.plan-progress)` (lines 66-70): qualify the gap-count sentence the same way and say
     a plan whose steps cannot be read shows `steps could not be read`.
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

- Step 1 (manager, after the Codex run): a plan with no steps no longer also adds `steps` to `skipped` (the spec adds it
  only on a restart), and the loose Evidence match reads only the parenthesis's opening word, because agent-mcp wraps
  `- 3 (passed, …` onto the next line; a wrapped fixture was added.

## Evidence

- 1: `python3 -I scripts/test_check_plan_evidence.py` → Ran 31 tests, OK (manager rerun; includes LooseStatus and the
  main-parity test). Implemented by Codex (gpt-6.2-sol, medium, tier standard), run 8ff6bed9.
- 1: `--pr-body` on this plan, new checker vs main's copy → cmp identical (manager rerun)
- 1: `plan-status` on agent-mcp's 2026-12-10-98-herdr-app-mode.md → strict false, skipped tiers, steps 1-6 done
- 2: `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok (manager)
- 2: `herdr-app check home/development/herdr-app/mods/plan-progress` → check passed
- 3: `bash home/development/herdr-plugins/plan-progress/test.sh` → ok (manager rerun; no-steps, bad Done when and
  loose all-done cases, strict all-done still shows Gaps). Implemented by agy (gemini-4-hydrogen-low, tier light),
  run 59f4186a.
- 4: `npx -y markdownlint-cli2 docs/applications/herdr.md` → 0 issues (manager)
- 3: `bash home/development/herdr-plugins/plan-progress/test.sh` with `.outcomes[]` or `.steps[]` restored → FAIL
  bad_dw / no_steps stderr "Cannot iterate over null"; with the guards → ok (manager, after claude-diff r1 F1)
- O2: `python3 -I scripts/test_check_plan_evidence.py` → OK (LooseStatus bad reviewer, bad tier and bad Done when
  cases keep their steps and name the part in skipped)
- O2: `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok (skipped row)
- O3: `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok (steps unknown, outcomes unknown, steps
  could not be read)
- O3: `bash home/development/herdr-plugins/plan-progress/test.sh` → ok (null steps and outcomes, no jq error)
- O4: `python3 -I scripts/test_check_plan_evidence.py` → OK (test_strict_main_parity against origin/main)
- O4: `--pr-body` on this plan, new checker vs main's copy → cmp identical

## Review triage

- codex-plan r1: 8 findings
- codex-plan r1 F1 [blocker] strict-first never falls back on a wrongly parsed nested list => fixed (always loose)
- codex-plan r1 F2 the new Evidence rules change report() output => fixed (rules apply with loose=True only)
- codex-plan r1 F3 strict parse_plan does not raise on every loose fixture => fixed (main-parity test instead)
- codex-plan r1 F4 no bad-tier-word fixture => fixed (fixture added to step 1)
- codex-plan r1 F5 the report-guard checks could pass with the old guard => fixed (wantsReport and test.sh cases)
- codex-plan r1 F6 a sixth return value breaks the caller at line 577 => fixed (return shape unchanged)
- codex-plan r1 F7 the manager's step 2 has no different-provider diff review => fixed (codex (diff) added)
- codex-plan r1 F8 the docs step names the TUI section for app-only rows => fixed (step 4 names both)
- agy-plan r1: 6 findings
- agy-plan r1 F1 the Evidence rules in plan_status change report() => fixed (as codex-plan r1 F2)
- agy-plan r1 F2 the docs step targets the TUI section => fixed (as codex-plan r1 F8)
- agy-plan r1 F3 a sixth return value breaks line 577 => fixed (as codex-plan r1 F6)
- agy-plan r1 F4 the manager's steps lack a non-Claude diff reviewer => fixed (as codex-plan r1 F7)
- agy-plan r1 F5 no bad-tier fixture => fixed (as codex-plan r1 F4)
- agy-plan r1 F6 leftOf ends at line 92, not 91 => fixed (step 2 cites 83-92)
- codex-diff r1: 1 finding
- codex-diff r1 F1 docs: ? shows only with no Evidence heading => fixed (docs/applications/herdr.md)
- claude-diff r1: 3 findings
- claude-diff r1 F1 test.sh passes without the null guards => fixed (home/development/herdr-plugins/plan-progress/test.sh)
- claude-diff r1 F2 a strict heading plan with a body list gets plan-report => rejected: the approved strict rule
- claude-diff r1 F3 a duplicate loose tier key nulls a valid tier => rejected: a bad entry gives tier null
