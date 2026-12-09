---
status: approved
issue: 3517
spec: spec/2026-12-09-3517-definition-of-done.md
tiers:
  1: "standard — new regression tests in one Python test file, checked by unittest"
  2: "standard — new parsing and checks in the CI plan gate, with the step 1 tests as its regression check"
  3: "light — documentation: the skill's templates and rules, one file"
reviewers:
  - codex (plan)  # steps 1 and 2 are standard, so the plan review runs
  - codex (diff)  # a different provider from the implementer (Claude, the manager)
files:
  - plan/2026-12-09-3517-definition-of-done.md
  - scripts/check_plan_evidence.py
  - scripts/test_check_plan_evidence.py
  - home/development/claude-code-skills/artifact-workflow/SKILL.md
dependencies: []
---

<!-- markdownlint-disable MD013 -->

# Plan: a checked definition of done for every task

All steps are done by Claude (the manager) in this session: they are sequential and small.

## Decisions (from the approved spec)

- **Intent.** Each `## Proposed outcome` bullet starts with its id, `- **O1.** <checkable statement>`, numbered from 1 with no gaps or repeats.
- **Spec.** `## Verification` names the ids it proves (`O1: <how>`). Not machine-checked.
- **Plan.** A `## Done when` section holds a Markdown table, header `| Outcome | Proven by | When |`; each row's first cell starts with its id (`O1 <text>`), its last cell is `pre-merge` or `post-merge`. It is approved content, not a record section.
- **Evidence.** `## Evidence` also accepts `- O<n>: <item>`, with the existing item grammar.
- **Checker rules, for plans of issue 3517 or higher** (older covered plans keep today's rules):
  1. `## Done when` exists; its ids are `O1`..`On` without gaps or repeats; every `When` is `pre-merge` or `post-merge`.
  2. The ids equal the intent's: follow the plan's `spec:` to the spec's `intent:` (both read at the head commit) and read its `- **O<n>.**` bullets.
  3. When the PR implements something, every pre-merge outcome has at least one valid `- O<n>:` line. A line for a post-merge outcome is allowed and does not close it.
- **PR body.** The `--pr-body` block gains a `Done when:` part: each pre-merge outcome with its evidence, then each post-merge outcome as `- [ ] O<n> <text> — after merge`. The block is compared verbatim already.
- **Post-merge tracking** (a skill rule, not checked by CI): a PR with post-merge outcomes says `Refs #<issue>`, not `Closes`; the manager posts the same checklist on the issue, ticks each line with the command and result after checking, and closes the issue when all are ticked.
- **Shared key (O6).** A `done_when(sections)` function parses the table from the sections `parse_plan` returns, into `[(id, text, when)]`, so #3518 to #3521 read the same rows. `parse_plan`'s return value is unchanged, so its callers stay as they are.
- **Skill.** `home/development/claude-code-skills/artifact-workflow/SKILL.md`: intent template outcome bullets get ids; spec template Verification is keyed by id; plan template gains `## Done when`; the Covered-plans rules gain the three rules above and the post-merge rule. `home/development/agent-rules.nix` already ships this file to every agent.
- Rejected (see the spec): a separate `done/` file, CI reading the issue checklist, ids only in the plan, free-text matching.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 Every intent states its outcomes as numbered, checkable statements | `test_done_when_ids` (a gap or repeat in the intent's ids fails); this task's intent | pre-merge |
| O2 The spec says how each outcome is proven | the skill's spec template; this task's spec Verification, keyed by id | pre-merge |
| O3 Every plan has a Done when table, one row per outcome, with when it runs | `test_done_when_table` (missing section, missing row, extra row, bad When each fail by name) | pre-merge |
| O4 CI fails a missing row, or a pre-merge outcome without evidence once code lands | `test_done_when_evidence`; every committed plan below 3517 still passes | pre-merge |
| O5 Post-merge outcomes stay visible and tracked until checked | `test_done_when_pr_body` (the unticked line); the skill's post-merge rule | pre-merge |
| O6 The ids are the shared key for #3519 to #3521 | `test_done_when_rows` on `done_when(parse_plan(...)[4])` | pre-merge |

## Steps

1. `scripts/test_check_plan_evidence.py`: add a fixture and tests for plans of issue 3517 or higher → verify by `python3 -m unittest test_check_plan_evidence` (from `scripts/`), where the new tests fail against today's checker (red) and the old ones pass.
   - Fixture: a `BRANCH3517 = "feat/3517-example"` plan `plan/2026-12-02-3517-example.md` with `spec: spec/2026-12-02-3517-example.md`, that spec with `intent: intent/2026-12-02-3517-example.md`, that intent with `- **O1.** a` and `- **O2.** b`, and a plan `## Done when` table with `O1 a | t | pre-merge` and `O2 b | t | post-merge`, plus `- O1: code` in Evidence. Reuse `TEMPLATE`'s other parts.
   - `test_done_when_ids`: intent ids `O1, O3` (gap), `O1, O1` (repeat), and `O1` plus an unnumbered bullet each fail.
   - `test_done_when_table`: no `## Done when`; a missing O2 row; an extra O3 row; `When` = `later`: each fails with its own message.
   - `test_done_when_evidence`: with code, removing `- O1:` fails ("missing evidence for outcome O1"); the post-merge O2 needs none; a bad `- O1:` item fails.
   - `test_done_when_pr_body`: `--pr-body` output contains `O1 a — evidence: code` and `- [ ] O2 b — after merge`.
   - `test_done_when_rows`: `done_when` on the parsed fixture returns `[("O1", "a", "pre-merge"), ("O2", "b", "post-merge")]`.
   - The existing 3360 fixture is untouched and keeps passing.
   Deps: none
   Traps: tests import the checker module for `done_when` (`importlib` from `CHECKER`), and run it as a subprocess for everything else, like the existing tests.

2. `scripts/check_plan_evidence.py`: the rules above → verify by step 1's tests passing, and by the old and new checkers giving byte-identical `--pr-body` output for every plan below 3517: `for p in plan/*.md; do diff <(git show origin/main:scripts/check_plan_evidence.py | python3 -I - --pr-body "$p" --repo o/r --branch b 2>&1) <(python3 -I scripts/check_plan_evidence.py --pr-body "$p" --repo o/r --branch b 2>&1) >/dev/null || echo "$p"; done` prints nothing (use the checker's real flag names for repo and branch, or its defaults on both sides).
   - `done_when(sections)`: rows from `sections["Done when"]` lines starting with `|`, skipping the header and the `|---` line; first cell `O(\d+)\s+(.*)`, last cell the `When`. Raise `ValueError` on a bad row or `When`.
   - `intent_ids(fields, head)`: `git show head:<spec>`, its frontmatter `intent:`, `git show head:<intent>`, then every top-level bullet under `## Proposed outcome` must start with `- **O<n>.**`, the ids 1..n in order; an unnumbered bullet is an error (`intent outcome without an id`).
   - In `main`, for issue ≥ 3517: check rule 1 and 2 (errors `missing Done when`, `Done when ids do not match the intent`, `invalid Done when row`); when implementing, rule 3 (`missing evidence for outcome O<n>`).
   - `evidence`: accept `- O<n>: <item>` lines (no `red`), stored under key `("O<n>", False)`, validated with `valid_item`; an id not in the table is `invalid evidence line`.
   - `render`: when rows exist, add `Done when:` lines after the steps, as decided above.
   Deps: 1
   Traps: the 3360-era rules and messages stay as they are; the PR-body block of every older plan must not change.

3. `home/development/claude-code-skills/artifact-workflow/SKILL.md`: the template and rule edits above → verify by reading the diff for each item: the intent template's `- **O1.**` bullets, the spec template's Verification keyed `O1: <how>`, the plan template's `## Done when` table, the three checker rules, and the post-merge rule (`Refs #<issue>`, the issue checklist, ticking with command and result, closing when all are ticked); then `just check-syntax` and `just validate`.
   Deps: 2
   Traps: markdownlint lints the whole file on push.

## Post-merge

1. Nothing to deploy for CI. The skill reaches the agents with the next Home Manager switch on p620 and razer (`just p620`, `just deploy-via-p620 razer`), after a bus announcement.

## Tests

- `python3 -m unittest test_check_plan_evidence` (from `scripts/`) → OK.
- `just check-syntax`, `just validate` → pass.
- The older-plans loop in step 2 → no output.
- This PR's own `plan-evidence` CI job passes on this plan, the first one checked by the new rules.

## Rollback

Revert the PR. The old checker ignores `## Done when`, but rejects `- O<n>:` evidence lines as invalid: a plan of issue 3517 or higher with an open PR then needs those lines removed (its step evidence stays). Only this task's plan has them at merge time.

## Deviations

- Step 1: the shared fixture setup moved into a base class (`GateCase`), so `DoneWhen` reuses it without rerunning `PlanGate`'s tests. A malformed intent or table row exits 2, like other malformed plans, so those tests expect 2.
- Steps 1-2 (codex diff review r1): a Done when row has exactly three cells; any top-level bullet (`-`, `*`, `+`) under Proposed outcome must carry an id and a statement; fenced examples in the intent are skipped.
- PR review (codex-diff r2): an indented bullet under Proposed outcome must carry an id too, instead of being skipped.

## Evidence

- 1: eff2ad840
- 1: `python3 -m unittest test_check_plan_evidence` → Ran 18 tests, OK
- 2: 75baca1d4
- 2: `old vs new --pr-body for every plan below 3517` → compared 206, differing 0
- 3: 86f7de74a
- 3: `just check-syntax && just validate` → pass
- O1: `python3 -m unittest test_check_plan_evidence.DoneWhen.test_done_when_ids` → OK
- O1: intent/2026-12-09-3517-definition-of-done.md
- O2: spec/2026-12-09-3517-definition-of-done.md
- O2: home/development/claude-code-skills/artifact-workflow/SKILL.md
- O3: `python3 -m unittest test_check_plan_evidence.DoneWhen.test_done_when_table` → OK
- O4: `python3 -m unittest test_check_plan_evidence.DoneWhen.test_done_when_evidence` → OK
- O4: `old vs new --pr-body for every plan below 3517` → compared 206, differing 0
- O5: `python3 -m unittest test_check_plan_evidence.DoneWhen.test_done_when_pr_body` → OK
- O5: home/development/claude-code-skills/artifact-workflow/SKILL.md
- O6: `python3 -m unittest test_check_plan_evidence.DoneWhen.test_done_when_rows` → OK

## Review triage

- codex-plan r1: 4 findings
- codex-plan r1 F1 [blocker] an intent with one numbered and one unnumbered outcome passes with the second dropped => fixed (plan/2026-12-09-3517-definition-of-done.md)
- codex-plan r1 F2 [blocker] the older-plans check reads only exit codes, so a changed PR block would go unseen => fixed (plan/2026-12-09-3517-definition-of-done.md)
- codex-plan r1 F3 step 3's grep cannot show the id mapping or the post-merge rule, and just validate was missing => fixed (plan/2026-12-09-3517-definition-of-done.md)
- codex-plan r1 F4 the rollback wrongly says O-evidence lines stay valid under the old checker => fixed (plan/2026-12-09-3517-definition-of-done.md)
- codex-diff r1: 4 findings
- codex-diff r1 F1 [blocker] a row with an extra cell reads its last cell as When, waiving pre-merge evidence => fixed (scripts/check_plan_evidence.py)
- codex-diff r1 F2 an unnumbered outcome written with * is not seen => fixed (scripts/check_plan_evidence.py)
- codex-diff r1 F3 a fenced example in the intent is read as an outcome => fixed (scripts/check_plan_evidence.py)
- codex-diff r1 F4 an outcome id with no statement is accepted => fixed (scripts/check_plan_evidence.py)
- codex-diff r2: 1 finding
- codex-diff r2 F1 an indented outcome bullet is skipped, so its outcome needs no row => fixed (scripts/check_plan_evidence.py)
