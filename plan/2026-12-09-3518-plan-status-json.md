---
status: approved
issue: 3518
spec: spec/2026-12-09-3518-plan-status-json.md
tiers:
  1: "standard — new regression tests in one Python test file, checked by unittest"
  2: "standard — a new read-only mode in the CI plan gate, with the step 1 tests and the 206-plan comparison as checks"
  3: "light — documentation: one rule in the skill, checked by markdownlint"
reviewers:
  - codex (plan)  # steps 1 and 2 are standard, so the plan review runs
  - codex (diff)  # a different provider from the implementer (Claude, the manager)
files:
  - plan/2026-12-09-3518-plan-status-json.md
  - scripts/check_plan_evidence.py
  - scripts/test_check_plan_evidence.py
  - home/development/claude-code-skills/artifact-workflow/SKILL.md
dependencies: []
---

<!-- markdownlint-disable MD013 -->

# Plan: plan step state as JSON

All steps are done by Claude (the manager): they are sequential, small, and #3519 and #3520 build on the result.

## Decisions (from the approved spec)

- New mode `python3 -I scripts/check_plan_evidence.py --status-json plan/<slug>.md`. It reads the plan from the working tree (`Path.read_text`), runs no git command, and is dispatched in `main` right after `parse_args()`, before any git call.
- Parsing reuses `parse_plan` and `done_when` only. Evidence lines use the existing grammar (`- <n>: item`, `- <n> red: item`, `- O<n>: item`); items are not validated.
- Output: one JSON object `{"plan", "issue", "status", "steps": [{"n", "text", "tier", "state", "evidence", "red"}], "outcomes": [{"id", "text", "when", "evidence"}], "deviations", "triage"}`. `text` is the step line without `<n>.`; `tier` is `null` without `tiers:`; `issue` is an int from the file name; `status` is the frontmatter scalar.
- State: `done` with at least one non-red evidence line; the first step not done is `in-progress`; the rest `left`.
- An older plan without Done when gives `"outcomes": []`. `deviations` and `triage` are the non-blank section lines as written.
- A plan that does not parse (`ValueError`) prints `{"plan": <path>, "error": <message>}` and exits 2; success exits 0.
- The skill gains one rule: write a step's `- <n>:` Evidence line in the commit that finishes the step.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 --status-json prints the plan state as one JSON object | test_status_json | pre-merge |
| O2 step states and older plans handled | test_status_states, test_status_errors | pre-merge |
| O3 skill says to write Evidence with each step | SKILL.md diff, markdownlint | pre-merge |
| O4 gate behaviour unchanged | full unittest suite, every-plan --pr-body comparison | pre-merge |

## Steps

1. `scripts/test_check_plan_evidence.py`: add class `StatusJson(GateCase)` (the base class from #3517) → verify by running the suite and seeing the new tests fail (red).
   - `test_status_json`: write the #3517 fixture plan (`PLAN17`, with its `DONE` table and `- O1: code`) to the temp repo and run the checker with `--status-json PLAN17` (no `--base`); `json.loads` the stdout with `PATH` set to a directory without `git` (so any git call fails the test), and compare with the full expected object: steps 1-3 `done` with their evidence, outcomes O1 (evidence `["code"]`) and O2 (`[]`), `issue` 3517, `status` `approved`.
   - `test_status_states`: from the 3360 `TEMPLATE`: remove all `- <n>:` lines → states `in-progress, left, left`; keep only step 1's → `done, in-progress, left`; a step with only a `red` line is not done. The 3360 plan has `"outcomes": []`.
   - `test_status_errors`: a plan without frontmatter exits 2 with an `error` field naming `missing frontmatter`.
   Deps: none. Traps: tests use the existing `cli` helper and the temp repo; never touch the real `plan/`.
2. `scripts/check_plan_evidence.py`: add `status(path)` returning the dict above, and handle `--status-json` in `main` (add `"status-json"` to the option loop at the `parser.add_argument("--" + option)` line; dispatch on it right after `parse_args()`, before the branch and `revision` git calls) → verify by the suite passing, and by the old and new checker give byte-identical `--pr-body` output and the same exit code for every `plan/*.md` on main (the loop used in #3517, against `git show origin/main:scripts/check_plan_evidence.py`).
   Deps: 1. Traps: `ruff format` and `ruff check` must pass; do not change `parse_plan`'s return value (the gate and #3517's tests use it).
3. `home/development/claude-code-skills/artifact-workflow/SKILL.md`: in the Rules list next to "During implementation, cite the plan step being executed", add: write the step's `- <n>:` Evidence line in the commit that finishes the step, so `--status-json` shows progress during the work → verify by `npx --no-install markdownlint-cli2` on the file, then `just check-syntax` and `just validate`.
   Deps: none. Traps: lines under 120 characters (MD013).

## Post-merge

1. `git -C ~/.config/nixos pull` when no `nhs` is running; the skill reaches agents on the next p620/razer switch.

## Tests

- `cd scripts && python3 -m unittest test_check_plan_evidence` → all pass.
- The every-plan `--pr-body` and exit-code comparison → 0 differing.

## Rollback

Revert the PR; nothing else reads `--status-json` until #3519 lands.

## Deviations

- Step 2: the function is `plan_status`, not `status`, because `main` already has a local `status`. The step 1 tests were corrected in the same commit: the #3517 fixture moved into a shared `plan17()` helper (reusing `DoneWhen.setUp` across classes fails), and the states test replaces the evidence with its commit filled in.
- Codex diff review r1: `--status-json` takes the issue number from the file name, so `./plan/…` and absolute paths work, and step keys like `01` count as step 1, as in the gate (2c9810e8e). The parked #2974 intent, flipped to approved by a glob in the intent-approval command, is restored to draft (f79ee3131).

## Evidence

- 1: 63464a4b3
- 1: `python3 -m unittest test_check_plan_evidence` → 3 errors in StatusJson before the checker change (red)
- 2: 416dc41c9
- 2: 2c9810e8e
- 2: `python3 -m unittest test_check_plan_evidence` → Ran 21 tests, OK
- 2: `old vs new --pr-body and exit code for every plan/*.md` → compared 210, differing 0
- 3: 34ec6c0a8
- 3: `just check-syntax && just validate` → pass
- O1: `python3 -m unittest test_check_plan_evidence.StatusJson.test_status_json` → OK
- O2: `python3 -m unittest test_check_plan_evidence.StatusJson` → Ran 3 tests, OK
- O3: home/development/claude-code-skills/artifact-workflow/SKILL.md
- O4: `old vs new --pr-body and exit code for every plan/*.md` → compared 210, differing 0

## Review triage

- codex-plan r1: 2 findings
- codex-plan r1 F1 [blocker] --status-json dispatched after main's git calls; tests in a git repo would not notice => fixed (plan/2026-12-09-3518-plan-status-json.md)
- codex-plan r1 F2 the 206-plan count is stale (209) => fixed (plan/2026-12-09-3518-plan-status-json.md)
- codex-diff r1: 4 findings
- codex-diff r1 F1 [blocker] the parked #2974 intent was flipped to approved outside the plan => fixed (f79ee3131)
- codex-diff r1 F2 --status-json loses the issue for ./plan/ or absolute paths => fixed (2c9810e8e)
- codex-diff r1 F3 fenced lines in Deviations and Review triage are dropped => rejected: the gate reads those sections the same way (parse_plan skips fenced blocks); the view stays consistent with the gate
- codex-diff r1 F4 a step key like 01 is not counted as step 1 => fixed (2c9810e8e)
