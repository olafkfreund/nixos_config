---
status: draft
issue: 3652
spec: spec/2026-12-12-3652-post-merge-checks.md
tiers:
  1: "standard — new subprocess logic in the plan checker, with unit tests"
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
  (`ssh -o BatchMode=yes <host> -- <command>`).
- `check_plan_evidence.py --post-merge <plan>` runs each with `bash -c`, a 300 s timeout and stdin from
  `/dev/null`. Exit 0 passes; a timeout or exit 75 is unknown; any other exit fails. Rows without a command stay
  manual.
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
     `[A-Za-z0-9._-]+`), and `POST_MERGE_TIMEOUT = 300`;
   - `post_merge(path, timeout=POST_MERGE_TIMEOUT)` reads the plan with `parse_plan(source, strict=False)`, then
     walks `sections["Done when"]` with the same cell split as `done_when()` (line 244). For each `post-merge` row
     it finds `CHECK` in the "Proven by" cell. It runs `["bash", "-c", cmd]`, or
     `["ssh", "-o", "BatchMode=yes", host, "--", cmd]` for a host, with `subprocess.run(..., stdin=DEVNULL,
     capture_output=True, text=True, timeout=timeout)`. It returns `(lines, all_passed)`:
     - pass: ``- [x] O<n> <text> — `<cmd>` → exit 0: <last output line>``, the line cut to 120 chars;
     - fail: ``- [ ] O<n> <text> — `<cmd>` → exit <code>: <last line>``;
     - unknown: ``- [ ] O<n> <text> — `<cmd>` → unknown (timeout)`` or ``(exit 75)``;
     - manual: ``- [ ] O<n> <text> — manual: <cell>``;
     - with a host, the command is followed by ``on <host>``.
   - `main()`: add `post-merge` and `tick` to the option loop (line 588). With `--post-merge` print the lines;
     with `--tick N` also run `gh issue comment N --body-file -` with the lines as input, and fail if gh fails.
     Return 0 when all passed, else 1. This branch comes before the existing `--report` branch.
   - tests in a new `PostMergeTest` class: a fixture plan file in a temp dir with rows `cmd: true`,
     `cmd: echo hi; false`, `cmd: exit 75`, `cmd: sleep 5` (called with `timeout=1`), `cmd@h: true` (a fake
     `ssh` on `PATH` records its argv and exits 0), a manual row and a pre-merge row (skipped). Assert each line and
     the overall result. A `--tick 9` run through the CLI with a fake `gh` on `PATH` asserts
     `issue comment 9 --body-file -` and the body on stdin.

   → verify by `python3 -I scripts/test_check_plan_evidence.py` → OK, and a real run
   `python3 -I scripts/check_plan_evidence.py --post-merge plan/2026-12-12-3646-herdr-app-idle-timers.md` → its
   manual rows print, exit 1.
   Deps: none.
   Traps:
   - existing plans and the PR gate must behave as before: the full existing suite stays green;
   - the timeout is per row; a timed-out row is never a pass.
2. `home/development/claude-code-skills/artifact-workflow/SKILL.md` lines 109-113: after "tick its line with the
   command and its result", add that a "Proven by" cell may hold `` `cmd: <command>` `` or
   `` `cmd@<host>: <command>` ``, and that `python3 -I scripts/check_plan_evidence.py --post-merge plan/<slug>.md
   [--tick <issue>]` runs them, treats a timeout or exit 75 as unknown, and posts the lines.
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

## Review triage
