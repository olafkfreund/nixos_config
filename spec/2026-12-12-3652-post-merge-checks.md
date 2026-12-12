---
status: approved
issue: 3652
intent: intent/2026-12-12-3652-post-merge-checks.md
---

# Spec: run post-merge outcome checks

## Design

From craicoverflow/herdr-spec-kit's `verify cmd:` gates (MIT), in our plan format:

- A `post-merge` row's "Proven by" cell may hold `` `cmd: <command>` `` (runs on this host) or
  `` `cmd@<host>: <command>` `` (runs through `ssh -o BatchMode=yes <host> -- <command>`).
- `scripts/check_plan_evidence.py --post-merge <plan>` reads the plan's `Done when` with the existing parser and
  runs each command with `bash -c`, a 300 s timeout and no stdin. Exit 0 is a pass, a timeout or exit 75 is
  unknown, any other exit a fail. It prints one line per post-merge row:
  `- [x] O2 <text>`, then the command in backticks, `→ exit 0:` and the last output line; fail, unknown
  and manual rows get `[ ]`.
  It exits 0 only when every post-merge row passed.
- `--tick <issue>` with `--post-merge` posts those lines as one comment with `gh issue comment <issue>
  --body-file -`.
- The artifact-workflow skill names the cell form and the command.

## Alternatives rejected

- A timer or CI job: checks need the deployed host and its session; the manager runs them after a deploy.
- Editing the issue's checklist in place: a comment is append-only and keeps each run's evidence.
- Its own script: the Done when parser already lives in `check_plan_evidence.py`.

## Risks

A plan's command runs with the manager's login: plans are reviewed and approved before they reach main, and the
command runs only when the manager asks. A slow host holds the run up to 300 s per row.

## Verification

- O1: unit tests on a fixture plan with a passing `cmd:` row, plus one real run on a merged plan.
- O2: unit tests with a failing row, an `exit 75` row, a timed-out row and a manual row.
- O3: a unit test with `gh` replaced by a fake on `PATH`, asserting the issue number and body.
