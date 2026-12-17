---
name: artifact-workflow
description: >-
  Write and gate the plan (and, for heavy work, the intent and spec) for a task. Use when starting any task tracked as an issue or touching more than one file, when asked to write an intent, spec or plan, on `/create-spec`, or when the user approves one. Not for typos or one-line config.
---

# Artifact workflow

Routine work: one single-file plan and one approval. Heavy work (a heavy tier): intent, spec and plan, each approved.

A task is heavy when any step's tier is `heavy` (see `tiers:` below). Decide
the tiers first: they pick the path. Approval is a git commit, so the history
is the audit trail.

## Naming

One slug per task, shared across the folders it uses at the repo root:
`YYYY-MM-DD-<issue>-<short-slug>.md`. Create the issue and the branch
(`<type>/<issue>-<description>`) first; artifacts are committed on the branch.

## Stages

Routine task (no heavy tier): one stage.

| Stage | File | Answers | Stop and ask for |
| ----- | ---- | ------- | ---------------- |
| Plan  | `plan/<slug>.md`, single-file template below | why, what and how | approval to implement |

Heavy task: three stages.

| Stage  | File                | Answers | Stop and ask for |
| ------ | ------------------- | ------- | ---------------- |
| Intent | `intent/<slug>.md`  | why     | approval of the problem framing |
| Spec   | `spec/<slug>.md`    | what    | approval of the design |
| Plan   | `plan/<slug>.md`    | how     | approval to implement |

Rules:

- Write one stage, commit it with `status: draft`, stop. Never write the next
  stage in the same turn.
- A single-file plan has no `spec:` field. It carries `## Why`,
  `## Proposed outcome` (the `- **O<n>.**` bullets) and `## Design` above
  `## Done when`. CI (issue 3767 on) fails it when any tier is `heavy`, or
  when one of those sections is missing.
- From issue 3767 on, CI also fails any changed file that `files:` does not
  cover (the task's own `intent/`, `spec/` and `plan/` files excepted).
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
  commit as the code. The approval digest ignores that section and the other
  two record sections, `## Evidence` and `## Review triage`. Any other edit
  to an approved plan needs re-approval.
- Write a step's `- <n>:` Evidence line in the commit that finishes the step,
  not at the end, so `check_plan_evidence.py --status-json` shows progress
  while the work goes on.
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
- A step with an open question does not get a higher tier: the plan goes
  back to the spec, or to the owner, until the question is settled.
- `coders:` lists only steps handed to a worker, each with its condition
  as the reason: independent (its `Deps:` steps are done and it passes its
  own check alone), `heavy` and long, or another provider named. Sequential
  steps stay with the manager.
- When agent-team mode is on (managed CLAUDE.md), every draft plan
  fills `coders:` for handed-off steps and `reviewers:` with the reviews
  it gets; the user opts out by deleting entries before approval. A plan
  whose steps are all `light`, each with a check, gets no plan review;
  the diff review still runs.
- Open the PR linking all three files. Review compares the diff to `plan/`.
- **Covered plans** (issue 3360 or higher) are checked in CI by
  `scripts/check_plan_evidence.py`:
  - `status:` is `draft` or `approved`. A draft plan next to code fails.
  - Steps are top-level `1.` to `n.` lines under `## Steps`, no gaps. Each has
    a `tiers:` entry whose first word is `light`, `standard` or `heavy`.
    `## Post-merge` is never read.
  - When the PR implements something, each step needs `- <n>: <item>` lines
    in `## Evidence`. An item is a commit SHA (7-40 hex, a commit, not a
    tree), a repo path present at head, or `` `<cmd>` → <result> `` with a
    non-empty result. A heavy step also needs a `- <n> red:` line in the
    same command form, for a command that failed before the fix.
  - `## Review triage` has, per `reviewers:` entry, one round per listing:
    `- <key> r<k>: <m> findings` or `- <key> r<k>: not obtained (<reason>)`,
    then `- <key> r<k> F<i> <text> => <outcome>` for i = 1 to m. The key is
    the provider plus its gate: `agy (diff)` is `agy-diff`, bare `codex` is
    `codex`. A `[blocker]` tag precedes the text of a blocking finding. The
    outcome is `fixed (<item>)`, `rejected: <reason>` or `deferred: #<n>`;
    a deferred blocker fails.
  - From issue 3517 on, the definition of done is checked too:
    - The intent's `## Proposed outcome` bullets all start with
      `- **O<n>.**`, numbered 1 to n. The spec's Verification is keyed by
      the same ids (not machine-checked).
    - The plan has a `## Done when` table, one row per intent outcome, the
      ids in the same order. The first cell starts with the id; `When` is
      `pre-merge` or `post-merge`. No `|` inside a cell. The table is
      approved content, not a record section.
    - When the PR implements something, each pre-merge outcome needs at
      least one `- O<n>: <item>` line in `## Evidence` (same item grammar).
      A line for a post-merge outcome is allowed and does not close it.
  - Post-merge outcomes stay open until proven. A PR with any says
    `Refs #<issue>`, not `Closes`, and the manager posts the PR block's
    `- [ ] O<n> ...` lines as a checklist on the issue. After each check
    on main, tick its line with the command and its result; close the
    issue when every line is ticked.
  - A post-merge row's "Proven by" cell may hold `` `cmd: <command>` ``
    or `` `cmd@<host>: <command>` ``: no `|`, and nothing secret, because
    the command and its last output line are posted.
    `python3 -I scripts/check_plan_evidence.py --post-merge plan/<slug>.md`
    runs them from the plan on `origin/main`, never the working tree. A
    timeout or exit 75 counts as unknown. `--tick <issue>` posts the
    lines as one issue comment. Rows without a command stay manual.
  - From issue 3522 on, an approved plan is locked to its approval commit
    (subject `docs(plan): approve <slug> (#<n>)`). After approval change only
    `## Evidence`, `## Deviations` and `## Review triage`; any other edit
    fails CI until a new approval commit follows it. A plan marked approved
    without such a commit fails too.
  - The PR body holds one block per plan, made with
    `python3 -I scripts/check_plan_evidence.py --pr-body plan/<slug>.md` and
    pasted verbatim. Regenerate it after any plan change.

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

What is true when this is done, observable by the user. One checkable
statement per bullet, each with its id, numbered from 1:

- **O1.** <observable result, e.g. "a killed deploy's lock ends within 5 minutes">
- **O2.** <...>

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

How each intent outcome is proven, keyed by its id:

- O1: <eval, build, test or runtime check>
- O2: <...>
```

## Single-file plan template

The plan template below, with no `spec:` field and these sections first:

```markdown
## Why

What is wrong or missing, in plain language.

## Proposed outcome

- **O1.** <observable result>

## Design

The chosen solution and why, the alternatives rejected, and the risks.
```

## Plan template

```markdown
---
status: draft
issue: <n>
spec: spec/<slug>.md
# coders:      # handed-off steps only: step number -> coder | claude | codex | agy; unlisted steps stay with the manager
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

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 <the intent's statement> | <test, command or check> | pre-merge |
| O2 <...> | <check after the deploy> | post-merge |

## Steps

1. <file>:<lines>: <change> → verify by <command>
   Deps: <step numbers this step needs first, or "none">
   Traps: <repo rules that apply, or "none">
   Skills: <skill names a worker or reviewer needs, or "none">

## Post-merge

1. <what to do on main after the merge, e.g. deploy and confirm>

## Tests

Commands to run and the expected result.

## Rollback

How to undo it.

## Deviations

None yet.

## Evidence

- 1: `<check command>` → <result>
- 1 red: `<command that failed before the fix>` → <failing output>
- O1: `<check command>` → <result>

## Review triage

- codex r1: 1 finding
- codex r1 F1 [blocker] <text> => fixed (<commit>)
```
