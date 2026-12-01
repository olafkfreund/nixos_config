---
status: approved
issue: 3328
intent: intent/2026-12-01-3328-agent-model-tiers.md
---

# Spec: Match worker models to task risk

## Design

Define the tier table in `modules/programs/agent-team.nix` and render it
into the managed handoff and planning instructions. Take the values from
the existing role map so there is one definition per provider. Keep the
`coders:` provider selection and the existing worker permissions. While
`agyTarget` is off, only Claude Code and Codex are eligible.

| Tier | Claude Code | Codex | Start here when |
| --- | --- | --- | --- |
| `light` | Haiku, low | GPT-6-Luna, low | At most two code or config files and about 40 changed lines, mechanical edits or documentation, with a clear existing check |
| `standard` | Sonnet, medium | GPT-6.2-Sol, medium | Routine implementation or local new logic that falls outside `light`, with a usable regression check |
| `heavy` | Opus, high | GPT-6.2-Astra, high | Security, secrets, money, migrations, concurrency, or deployment behavior is involved, or a change lacks a reliable check for a critical invariant |

The manager grades each implementation step in `tiers:` alongside `coders:`
and records a short reason. Risk overrides size. Existing approved plans
without `tiers:` continue through their current handoff route and worker
defaults. Review and planning keep their role models. If an ordinary step
lacks a usable check, the manager defines an acceptance check before
delegating it.

For a step expected to touch three or more files, change about 100 lines,
or span separate components, run a light, read-only agent-mcp `ask` as an
explorer. Give it the plan step and a path scope. Its report identifies entry
points, affected files and checks for the worker. The manager verifies the
report. A scout failure leaves the manager free to map the step directly.

Tiered steps use agent-mcp, including when the manager is inside Herdr, so the
same run verdict and measurement apply. The handoff passes explicit `model`
and `effort` with `role: worker`. Claude uses the managed agent-mcp adapter,
which supplies those options to Claude Code. Codex uses a fresh thread per
attempt. Before rollout, verify the model and effort actually selected by
each provider in its run metadata or protocol response. If an adapter ignores
an override, fix or update it before relying on that tier.

Only two verified outcomes qualify for escalation: an `empty_diff` verdict
for a step that requires an edit, or a reproducible failure of that step's
approved check. The manager inspects the diff and confirms that the worktree,
branch, HEAD and index meet the existing policy before retrying. Preserve
valid work and pass the failure evidence to one fresh attempt on the same
provider at the next tier. Heavy ends the ladder. Refusals, guard or workspace
failures, cancellations, timeouts, and provider or quota failures go to the
manager without escalation. Existing preflight remediation remains separate.

Record `tier` and `escalated_from` through the upstream agent-mcp metadata
and use its usage report once `olafkfreund/agent-mcp#6` ships. Compare runs,
tokens, run-verdict pass rates and escalation rates by backend, model and
tier. The manager records the step's acceptance-check result separately in
the normal handoff and PR verification. Mark missing token counts as
unknown. Under subscription login the observed measurement is token usage.
Require both #3316 and the reporting support before shipping #3328 as
complete.

## Alternatives rejected

- A learned router adds a data and prediction problem before the team can
  measure a baseline. The manager's rubric is inspectable in the plan.
- Resuming the failed run would make it harder to verify that the escalation
  used the new model. A fresh attempt also keeps its measurements separate.
- An extra reporting store would duplicate the agent-mcp run records and
  leave two sources for success, retries and token usage.

## Risks

- A scout can miss callers. The manager checks its summary before delegation.
- Provider metadata can echo a requested model even if the adapter uses a
  different one. Confirm the effective selection during the compatibility test.
- Escalation can cost more than starting higher. Capture both attempts and
  compare the end-to-end run totals before changing the rubric.

## Verification

- Check the rendered tier and worker policy for Claude Code and Codex,
  including compatibility with an approved plan that has no `tiers:` entry.
- Exercise the rubric with a small mechanical change, an ordinary change and
  a high-risk change. Verify one scoped scout feeds its read-only report into
  a larger test step.
- In disposable worktrees, verify a light or standard failure advances one
  tier on the same provider, a second failure returns to the manager, and a
  heavy failure or a policy refusal starts no retry. Confirm the retry keeps
  a clean index and the original branch and HEAD.
- Verify the effective model and effort on both enabled providers. Query
  the usage report for the initial and escalated runs and confirm the tier,
  retry link, counts, pass rate and available token totals.
