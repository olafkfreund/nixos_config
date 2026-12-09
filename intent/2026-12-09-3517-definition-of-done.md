---
status: approved
issue: 3517
author: olafkfreund
---

# Intent: a checked definition of done for every task

## Problem

The artifact workflow has no single definition of "done". The goal sits in the intent's **Proposed
outcome**, the way to prove it in the spec's **Verification**, and the plan proves its steps with
per-step checks, **Tests** and **Evidence**. Nothing ties the evidence back to the outcomes.

`scripts/check_plan_evidence.py` passes once every step has evidence and every review finding is
closed, even when an outcome from the intent was never checked. Outcomes that only show after merge
(a deploy, a manual check in the UI) sit in **Post-merge**, which nothing reads. PR #3507's manual
checks on p620 are an example: the PR passes, and nothing records whether the user-visible goal was
reached.

## Proposed outcome

- **O1.** Every intent states its outcomes as numbered, checkable statements: `O1`, `O2`, ...
- **O2.** The spec says how each outcome is proven.
- **O3.** Every plan has a **Done when** table: one row per outcome, naming the check that proves it and
  whether it runs before or after merge.
- **O4.** CI fails a plan when an outcome has no row, or when a pre-merge outcome has no evidence line
  (`- O<n>: ...`) once the PR implements something.
- **O5.** Post-merge outcomes are visible and tracked until checked, so an issue is closed only when every
  outcome is proven.
- **O6.** The numbered outcomes are the shared key for the follow-ups: the progress pane (#3519), the
  evidence report (#3520) and signed plans (#3521).

## Affected users and systems

- The `artifact-workflow` skill and its intent, spec and plan templates (`~/.claude/skills/`, and
  their source in this repo).
- `scripts/check_plan_evidence.py`, its tests and the `plan-gates` CI job.
- The managed CLAUDE.md rules, if they describe the gates.
- Every agent that writes or implements a plan (Claude, Codex, agy).

## Constraints

- Plans already merged, and open plans written before this lands, must keep passing: the new rule
  applies only from a cutoff issue number, like the existing `issue >= 3360` cutoff.
- The rule must stay machine-checkable with the existing evidence grammar (commit SHA, repo path,
  or `` `cmd` → result ``).
- No new dependency; nothing on the hosts changes.

## Open questions

- How are post-merge outcomes tracked: a checklist in the issue that CI or a script compares with
  the plan, or `- O<n>:` evidence added to the plan on main after the deploy? Proposed: a checklist
  in the issue, ticked by the manager after the post-merge check, with the PR body listing it.
