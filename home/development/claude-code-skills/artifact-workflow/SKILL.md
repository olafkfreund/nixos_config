---
name: artifact-workflow
description: >-
  Write and gate the intent, spec and plan artifacts for a task. Use when starting any task tracked as an issue or touching more than one file, when asked to write an intent, spec or plan, on `/create-spec`, or when the user approves one. Not for typos or one-line config.
---

# Artifact workflow

Three committed files per task, each approved before the next is written.
Approval is a git commit, so the history is the audit trail.

## Naming

One slug per task, shared across all three folders at the repo root:
`YYYY-MM-DD-<issue>-<short-slug>.md`. Create the issue and the branch
(`<type>/<issue>-<description>`) first; artifacts are committed on the branch.

## Stages

| Stage  | File                | Answers | Stop and ask for |
| ------ | ------------------- | ------- | ---------------- |
| Intent | `intent/<slug>.md`  | why     | approval of the problem framing |
| Spec   | `spec/<slug>.md`    | what    | approval of the design |
| Plan   | `plan/<slug>.md`    | how     | approval to implement |

Rules:

- Write one stage, commit it with `status: draft`, stop. Never write the next
  stage in the same turn.
- On approval, commit the approval alone:
  `docs(<stage>): approve <slug> (#<issue>)`.
  - Where the repo has `scripts/check_artifact_approvals.py`, run
    `python3 -I scripts/check_artifact_approvals.py --approve <file>`. It
    sets `status: approved` and writes the digests.
  - Run its check mode,
    `python3 -I scripts/check_artifact_approvals.py --slug <slug>`, before
    asking for approval. It must pass.
  - Without the script, flip `status: approved` by hand.
- Changes requested: edit, commit, ask again. Status stays `draft`.
- The plan copies the approved spec decisions so it can be implemented without
  opening the intent or spec, or knowing what the planner knew: each step names
  its file and lines, its check, and the repo traps that apply. The spec file
  stays where it is.
- During implementation, cite the plan step being executed. A deviation is
  recorded under a `## Deviations` section at the end of the plan, in the same
  commit as the code. The approval digest ignores that section. Any other edit
  to an approved plan needs re-approval.
- A plan may name who implements a step (`coders:`) and extra read-only
  reviewers (`reviewers:`), each with a one-line reason in the plan. Only
  Claude proposes and dispatches them. The user's plan approval is the
  consent, and they never change after approval without re-approval: they
  are not a deviation, and a handoff fallback goes in the PR, not the plan.
- Fill `tiers:` alongside `coders:` with a starting tier and a one-line
  reason for each implementation step, including manager-executed steps:
  - `light`: mechanical edits or documentation, at most two code or config
    files and about 40 changed lines, with an existing check.
  - `standard`: local new logic or a routine change outside that size, with
    a regression check.
  - `heavy`: security, secrets, money, migration, concurrency or deployment
    changes, or no reliable check of a critical invariant, regardless of size.
  Write an acceptance check before handing off an ordinary step that lacks one.
  Manager-executed tiers only record the rubric decision. Planning and review
  still use their role models.
- When agent-team mode is on (managed CLAUDE.md), every draft plan
  fills `coders:` and `reviewers:`; the user opts out by deleting
  entries before approval.
- Open the PR linking all three files. Review compares the diff to `plan/`.

## Intent template

```markdown
---
status: draft
issue: <n>
author: <git user>
---

# Intent: <title>

## Problem

What is wrong or missing, in plain language. No solution yet.

## Proposed outcome

What is true when this is done, observable by the user.

## Affected users and systems

Hosts, modules, services, people.

## Constraints

Must / must not. Compatibility, security, hosts that need approval.

## Open questions

Anything the approver must decide. "None" is allowed.
```

## Spec template

```markdown
---
status: draft
issue: <n>
intent: intent/<slug>.md
---

# Spec: <title>

## Design

The chosen solution and why. Reference real files.

## Alternatives rejected

Each with the reason.

## Risks

What could break, and on which host.

## Verification

How "done" is proven: eval, build, test, runtime check.
```

## Plan template

```markdown
---
status: draft
issue: <n>
spec: spec/<slug>.md
# coders:      # optional: step number -> coder | claude | codex | agy; unlisted steps use the default
#   3: codex   # coder and claude both use Claude Code through agent-mcp for tiered steps; agy only when agyTarget is on
tiers:         # every implementation step
  1: "light — mechanical edit with an existing check"
# reviewers:   # optional: extra read-only reviews (codex, agy) on top of the Opus review
#   - codex
files:         # every path or glob this plan may change, the plan file included
  - <path>     # optional reason
dependencies:  # files whose change adds or bumps a dependency (lockfiles, flake.nix, uses: lines)
  - <path>     # write `dependencies: []` when there are none
---

# Plan: <title>

Self-contained summary of the approved decisions.

## Steps

1. <file>:<lines>: <change> → verify by <command>
   Traps: <repo rules that apply, or "none">

## Tests

Commands to run and the expected result.

## Rollback

How to undo it.

## Deviations

None yet.
```
