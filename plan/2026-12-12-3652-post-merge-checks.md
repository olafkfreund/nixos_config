---
status: approved
issue: 3652
spec: spec/2026-12-12-3652-post-merge-checks.md
tiers:
  1: "heavy — runs commands from a plan file with the manager's login (security), with unit tests"
  2: "light — skill documentation; check is markdownlint"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review, a provider other than Claude, which implements every step"
files:
  - scripts/check_plan_evidence.py
  - scripts/test_check_plan_evidence.py
  - home/development/claude-code-skills/artifact-workflow/SKILL.md
  - plan/2026-12-12-3652-post-merge-checks.md
dependencies: []
---

# Plan: run post-merge outcome checks

Approved decisions, from craicoverflow/herdr-spec-kit's `verify cmd:` gates (MIT):

- A `post-merge` row's "Proven by" cell may hold `` `cmd: <command>` `` (this host) or `` `cmd@<host>: <command>` ``
  (`ssh -o BatchMode=yes -- <host> bash -c <shell-quoted command>`, the host starting with a letter or digit).
- `check_plan_evidence.py --post-merge <plan>` reads the plan as merged, from `git show <base>:<plan>` (`--base`,
  default `origin/main`), never from the working tree, so a local edit never runs. It validates the whole Done when
  table first and runs nothing if a row is malformed. A command cannot contain `|` (the table's cell rule).
- It runs each command with `bash -c`, a 300 s timeout and stdin from `/dev/null`. Exit 0 passes; a timeout or
  exit 75 is unknown; any other exit fails. Rows without a command stay manual.
- It prints one checklist line per post-merge row and exits 0 only when every one passed.
- `--tick <issue>` posts the lines as one comment through `gh issue comment <issue> --body-file -`.
- No timer and no CI job; no in-place checklist edit; no separate script.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a Done when row names a machine check and one command runs them and prints checklist lines | unit test with a passing cmd row and a cmd@host row; one real run on a merged plan | pre-merge |
| O2 a timeout or exit 75 is unknown, never passed; a row without a command stays manual | unit tests for fail, exit 75, timeout and manual rows | pre-merge |
| O3 with an issue number the lines are posted as one issue comment | unit test with a fake gh on PATH | pre-merge |

## Steps

1. `scripts/check_plan_evidence.py` and `scripts/test_check_plan_evidence.py`:
   - a module constant `CHECK`, matching a backticked `cmd: <command>` or `cmd@<host>: <command>` (host
     `[A-Za-z0-9][A-Za-z0-9._-]*`), and `POST_MERGE_TIMEOUT = 300`;
   - `post_merge(source, timeout=POST_MERGE_TIMEOUT)` takes the plan text. It calls
     `parse_plan(source, strict=False)`, then `done_when(sections)` strictly, so a malformed table raises
     `ValueError` before any command runs. It walks `sections["Done when"]` with the same cell split as
     `done_when()` (line 244). For each `post-merge` row it finds `CHECK` in the "Proven by" cell. It runs
     `["bash", "-c", cmd]`, or `["ssh", "-o", "BatchMode=yes", "--", host, "bash", "-c", shlex.quote(cmd)]` for a
     host, with `subprocess.run(..., stdin=DEVNULL, capture_output=True, text=True, timeout=timeout)`. It returns
     `(lines, all_passed)`:
     - pass: ``- [x] O<n> <text> — `<cmd>` → exit 0: <last output line>``, the line cut to 120 chars;
     - fail: ``- [ ] O<n> <text> — `<cmd>` → exit <code>: <last line>``;
     - unknown: ``- [ ] O<n> <text> — `<cmd>` → unknown (timeout)`` or ``(exit 75)``;
     - manual: ``- [ ] O<n> <text> — manual: <cell>``;
     - with a host, the command is followed by ``on <host>``.
   - `main()`: add `post-merge` and `tick` to the option loop (line 588). With `--post-merge P` read
     `git show <base>:P` (`args.base or "origin/main"`) and pass the text to `post_merge`; a `ValueError` or a
     missing file prints the error and returns 2. Print the lines; with `--tick N` also run
     `gh issue comment N --body-file -` with the lines as input, returning 2 if gh fails. Return 0 when all passed,
     else 1. This branch comes before the existing `--report` branch.
   - tests in a new `PostMergeTest` class: a fixture plan file in a temp dir with rows `cmd: true`,
     `cmd: echo hi; false`, `cmd: exit 75`, `cmd: sleep 5` (called with `timeout=1`), `cmd@h: echo 'a b'; exit 3`
     (a fake `ssh` on `PATH` records its argv, drops the options, `--` and host, and runs the rest with `sh -c`,
     so quoting and the exit status are real), a manual row and a pre-merge row (skipped). Assert each line and
     the overall result.
   - CLI tests in a temp git repo (the pattern the suite already uses): a committed all-passing plan exits 0;
     with a fake `gh` it asserts exactly one `issue comment 9 --body-file -` call whose stdin equals the printed
     lines; a fake `gh` that exits 1 makes the run exit 2. A working-tree edit that changes the command to
     `touch <marker>` after the commit never runs: the marker stays absent. A table with a malformed row exits 2
     and runs no command.
   - the step's red run: the new CLI test fails on the unchanged script (`--post-merge` unknown).
   - the step text notes that a command and its last output line are posted to the issue, so neither may carry a
     secret.

   → verify by `python3 -I scripts/test_check_plan_evidence.py` → OK, and a real run
   `python3 -I scripts/check_plan_evidence.py --post-merge plan/2026-12-12-3646-herdr-app-idle-timers.md` → its
   three manual rows print, exit 1.
   Deps: none.
   Traps:
   - existing plans and the PR gate must behave as before: the full existing suite stays green;
   - the timeout is per row; a timed-out row is never a pass.
2. `home/development/claude-code-skills/artifact-workflow/SKILL.md` lines 109-113: after "tick its line with the
   command and its result", add that a "Proven by" cell may hold `` `cmd: <command>` `` or
   `` `cmd@<host>: <command>` `` (no `|`; nothing secret, since it is posted), and that
   `python3 -I scripts/check_plan_evidence.py --post-merge plan/<slug>.md [--tick <issue>]` runs them from the plan
   on `origin/main`, treats a timeout or exit 75 as unknown, and posts the lines.
   → verify: `markdownlint-cli2 home/development/claude-code-skills/artifact-workflow/SKILL.md` → 0 errors.
   Deps: 1.

## Post-merge

1. Deploy p620 and razer so the skill text reaches both, after the bus announcement.

## Tests

`python3 -I scripts/test_check_plan_evidence.py`, the real run in step 1, and `markdownlint-cli2`.

## Rollback

Revert the commit; nothing else reads the new options.

## Deviations

None yet.

## Evidence

- 1 red: `python3 -I scripts/test_check_plan_evidence.py PostMerge` → FAILED (failures=1, errors=1) before the change
- 1: `python3 -I scripts/test_check_plan_evidence.py` → OK, PostMerge included
- 1: `python3 -I scripts/check_plan_evidence.py --post-merge plan/2026-12-12-3646-herdr-app-idle-timers.md` → exit 1
- 2: `markdownlint-cli2 home/development/claude-code-skills/artifact-workflow/SKILL.md` → 0 errors
- O1: `python3 -I scripts/test_check_plan_evidence.py PostMerge` → pass, cmd and cmd@host rows print checklist lines
- O2: `python3 -I scripts/test_check_plan_evidence.py PostMerge` → fail, exit 75, timeout and manual rows stay unticked
- O3: `python3 -I scripts/test_check_plan_evidence.py PostMerge` → one gh issue comment call with the printed lines
- 1: 5dfb16841
- 1: 225ce4bb0

## Review triage

- codex-plan r1: 4 findings
- codex-plan r1 F1 [blocker] could run an unreviewed local copy => fixed (plan/2026-12-12-3652-post-merge-checks.md)
- codex-plan r1 F2 [blocker] ssh quoting and host names untested => fixed (plan/2026-12-12-3652-post-merge-checks.md)
- codex-plan r1 F3 no all-pass or gh-failure CLI case => fixed (plan/2026-12-12-3652-post-merge-checks.md)
- codex-plan r1 F4 a malformed row must stop all runs => fixed (plan/2026-12-12-3652-post-merge-checks.md)
- codex-diff r1: 2 findings
- codex-diff r1 F1 [blocker] a row without a leading pipe skipped validation but ran => fixed (5dfb16841)
- codex-diff r1 F2 a stderr-only failure lost its diagnostic => fixed (5dfb16841)
- codex-diff r2: 1 findings
- codex-diff r2 F1 a timeout killed bash but left its children running => fixed (225ce4bb0)
