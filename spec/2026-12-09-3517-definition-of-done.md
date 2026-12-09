---
status: approved
issue: 3517
intent: intent/2026-12-09-3517-definition-of-done.md
---

# Spec: a checked definition of done for every task

## Design

Outcomes get ids in the intent, rows in the plan and evidence lines in the plan's Evidence section.
`scripts/check_plan_evidence.py` checks that the three line up.

- **Intent.** Each bullet of `## Proposed outcome` starts with its id: `- **O1.** <checkable
  statement>`, numbered from 1 with no gaps. The statement is observable ("a killed deploy's lock
  ends within 5 minutes"), not a task ("add a heartbeat").
- **Spec.** `## Verification` names the outcome ids it proves (`O1: <how>`). Not machine-checked:
  the plan carries the binding version.
- **Plan.** A new section `## Done when`, before `## Steps`, holding one Markdown table row per
  outcome:

  ```markdown
  | Outcome | Proven by | When |
  |---|---|---|
  | O1 a killed deploy's lock ends within 5 minutes | test_x; the p620 check (step 3) | pre-merge |
  | O2 razer deploys still work | `just deploy-via-p620 razer` | post-merge |
  ```

  The first cell starts with the id; `When` is `pre-merge` or `post-merge`. The section is part of
  the approved content (it is not one of the three record sections), so it cannot change after
  approval without re-approval, and #3521 will sign it.
- **Evidence.** `## Evidence` also accepts `- O<n>: <item>`, with the existing item grammar (commit
  SHA, repo path, or `` `cmd` → result ``).
- **Checker rules**, for plans of issue 3517 or higher (the existing 3360 cutoff keeps its rules
  for older plans):
  1. `## Done when` exists, its ids are `O1`..`On` with no gaps or repeats, and every `When` is
     `pre-merge` or `post-merge`.
  2. The ids match the intent's: the checker follows the plan's `spec:` to the spec's `intent:`
     and reads the `- **O<n>.**` bullets there. A plan with an outcome the intent lacks, or the
     reverse, fails.
  3. When the PR implements something (the existing trigger for step evidence), every pre-merge
     outcome has at least one valid `- O<n>:` evidence line. An `O<n>` line for a post-merge
     outcome is allowed (a partial proof) and does not close it.
- **PR body.** The checker's generated block (`--pr-body`) gains a "Done when" part: each pre-merge
  outcome with its evidence, then each post-merge outcome as an unticked checklist line
  (`- [ ] O2 razer deploys still work — after merge`). The block is already compared verbatim, so
  it stays in sync with the plan.
- **Post-merge outcomes** are tracked in the issue (the intent's proposal, confirmed by the owner):
  a PR with post-merge outcomes uses `Refs #<issue>` instead of `Closes #<issue>`, and the manager
  posts the same checklist as an issue comment. After each post-merge check the manager ticks it,
  with the command and result, and closes the issue when every line is ticked. Not checked by CI;
  the skill states it as a rule.
- **Skill and templates.** `home/development/claude-code-skills/artifact-workflow/SKILL.md`: the
  intent template's outcome bullets get ids; the spec template's Verification maps ids; the plan
  template gains `## Done when`; the Covered-plans rules gain the three checker rules and the
  post-merge rule. `home/development/agent-rules.nix` reads that file, so every agent gets it.

## Alternatives rejected

- **A separate `done/<slug>.md` file:** a fourth artifact to keep in step; the plan already holds
  the approved decisions and the evidence.
- **CI reading the issue's checklist through the GitHub API:** needs a token and network in the
  check, and an issue edit cannot fail a merged PR anyway.
- **Ids only in the plan, not the intent:** nothing would stop the plan from dropping an outcome the
  owner approved; reading the intent's ids is what ties "done" to the goal.
- **Free-text matching of outcomes to tests:** not checkable; the ids make it exact.

## Risks

- Breaking plans already written: the rules apply only from issue 3517, the issue that adds them.
  This plan itself is the first one checked.
- A plan whose `spec:` or the spec's `intent:` path is wrong now fails; that is a real error.
- A Markdown table with a pipe inside a cell would split wrongly; the parser reads only the first and
  last cells and the skill says to avoid pipes in the table.

## Verification

- O1 (intent outcomes have ids): a test intent with `- **O1.**`, `- **O2.**` parses; a gap or a
  repeat fails. This task's intent carries ids.
- O2 (the spec maps them): this spec's Verification is keyed by id; the skill's spec template says
  so. Reviewed, not machine-checked.
- O3 (plan has Done when): tests for a missing section, a missing row, an extra row and a bad
  `When`, each failing with a named error; a matching plan passes.
- O4 (CI enforces it): a plan implementing code without `- O<n>:` for a pre-merge outcome fails;
  with it, passes; a post-merge outcome without evidence passes. The checker passes on every
  committed plan below 3517 (`for p in plan/*.md`), so old plans keep passing.
- O5 (post-merge tracked): `--pr-body` output holds the unticked post-merge checklist line; the
  skill states the `Refs` and issue-checklist rule.
- O6 (shared key): the `Done when` ids are in the parsed plan the checker returns, for #3518 to
  emit; checked by a test on `parse_plan`'s result.
- `python3 -m unittest scripts/test_check_plan_evidence.py`, `just check-syntax`, `just validate`;
  this task's own plan passes the new rules in CI.
