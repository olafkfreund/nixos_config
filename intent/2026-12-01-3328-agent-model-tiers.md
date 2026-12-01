---
status: approved
issue: 3328
author: olafkfreund
---

# Intent: Match worker models to task risk

## Problem

The team model table assigns one model to each role. Routine edits use the
same worker model as difficult changes, and the current workflow cannot show
whether lower-cost runs save effort once failed checks and retries count.

## Proposed outcome

- Managers record a light, standard, or heavy tier for each implementation
  step using a rubric that accounts for scope, new logic, risk, and test
  coverage. High-risk steps start at heavy.
- Larger steps can use a light, read-only scout to map the affected code and
  pass that context to the worker.
- An objective failed check triggers one retry at the next tier when one
  exists. A refusal ends the attempt and goes back to the manager.
- The team can compare token use, check pass rates, and escalation rates by
  tier to see whether the rubric is working.

## Affected users and systems

Managers, workers and scouts using agent-mcp handoffs, the shared model table,
and the implementation plan workflow. Planning and review keep their current
role-based model selection.

## Constraints

Build on the agent-mcp migration in #3316. Per-tier measurement depends on
`olafkfreund/agent-mcp#6`. Preserve the existing approval, worker-access and
review rules at every tier. Keep Antigravity outside routing while its target
flag is disabled.

## Open questions

None for intent approval. Spec verification will determine which Claude and
Codex entry points reliably apply the selected model and effort.
