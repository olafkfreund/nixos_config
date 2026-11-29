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
- On approval, flip `status: approved` and commit it alone:
  `docs(<stage>): approve <slug> (#<issue>)`. In a repo that has
  `scripts/check_artifact_approvals.py` (Factory), approve with
  `python3 -I scripts/check_artifact_approvals.py --approve <file>`
  instead: it writes the approval digests and refuses when anything
  upstream is unapproved or changed. Run its check mode before asking for
  approval and before opening the PR (Factory#3948).
- Changes requested: edit, commit, ask again. Status stays `draft`.
- The plan copies the approved spec decisions so it can be implemented without
  opening the intent or spec, or knowing what the planner knew: each step names
  its file and lines, its check, and the repo traps that apply. The spec file
  stays where it is.
- During implementation, cite the plan step being executed. A deviation updates
  `plan/` in the same commit as the code, as a bullet under a
  `## Deviations` section at the end of the plan: edits there do not void
  the approval digest; edits anywhere else do.
- A plan may name who implements a step (`coders:`) and extra read-only
  reviewers (`reviewers:`), each with a one-line reason in the plan. Only
  Claude proposes and dispatches them. The user's plan approval is the
  consent, and they never change after approval without re-approval: they
  are not a deviation, and a handoff fallback goes in the PR, not the plan.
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
# coders:      # optional: step number -> coder | agy | codex; unlisted steps use the default
#   3: agy
# reviewers:   # optional: extra read-only reviews (codex, agy) on top of the Opus review
#   - codex
# files:        # repo-relative paths this plan may change; `*`/`?` only in the last segment
#   - scripts/foo.py
# dependencies: # manifests, lockfiles, pins (`uses:`, HUB_SHA, .hub-sha) it may change, with why
#   - flake.lock  # nixpkgs bump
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

Added during implementation only, one bullet per deviation.
```
