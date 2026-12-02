---
status: approved
issue: 3360
author: olafkfreund
---

# Intent: Evidence and triage gates for plan/ in CI

## Problem

Our intent, spec and plan gates control what gets built, but nothing checks
that it was built as claimed. When a step is marked done, nothing points at the
commit, command or file that proves it. A `heavy` step's acceptance check is
never shown to fail, so a check that cannot fail passes as well as one that
works. Findings from `second-opinion` reviews are advice that no file tracks:
nobody can see which were fixed, rejected or quietly dropped. The PR
description is written from the implementer's memory. `just test-guards`
covers our safety hooks, but it runs only when someone remembers to run it,
and CI never runs it.

The rules are text in skills, and several agents (Claude Code, Codex, agy)
follow them with different care. The one place every agent's work passes
through is the pull request.

A review of DeadInternetStudios/100x-engineer-skill showed that its workflows
succeed for this reason: code refuses to finish a run while a claim has no
evidence on disk. We take five of its ideas and leave the rest of the suite.

## Proposed outcome

On a PR whose plan was written after this change:

1. Every step in `plan/` names its evidence (a commit, a command with its
   result, or a file). CI fails while a step has none.
2. Every `heavy` step also records a red run: how its check failed before the
   fix. CI fails without it.
3. CI runs `just test-guards`, and a broken guard fails the PR.
4. Every `second-opinion` finding is answered in the plan as fixed, rejected
   with a reason, or deferred. CI fails on an unanswered finding or a deferred
   blocker.
5. A command prints the PR description from the plan's steps, evidence and
   triage, and the PR uses it.

The skills that tell agents what to write (`artifact-workflow`,
`second-opinion`, `handoff`) say so. Every agent gets them through the existing
skill deployment.

## Affected users and systems

- Every agent that writes or implements a plan: Claude Code, Codex, agy.
- The skills `artifact-workflow`, `second-opinion` and `handoff` in
  `home/development/claude-code-skills/`, deployed to every agent on p620 and
  razer (and as text on p510).
- GitHub Actions CI (`.github/workflows/ci.yml`).
- No host service changes; nothing is deployed beyond the skill text.

## Constraints

- Plans written before this change, and open PRs built on them, must not turn
  red.
- No MCP server and no new service. CI is the enforcement point. An agent-mcp
  tool can come later if an agent needs the check mid-run.
- We don't install or vendor the 100x skill suite.
- The check runs offline, with no network access and no secrets.
- `just test-guards` must run on a GitHub runner, or CI runs only the tests
  that can.
- Review output stays advice. Answering a finding is not approval.

## Open questions

1. Where does triage live: a `## Review triage` section in the plan, or its
   own file? Proposed: in the plan, beside `## Deviations`, so the approval
   digest can ignore it in the same way.
2. Which plans fall under the check: those with a new frontmatter flag, or
   those dated on or after the merge date? Proposed: the date, which needs no
   new field.
3. Is a red run required on `heavy` steps only, or on `standard` steps too?
   Proposed: `heavy` only.
