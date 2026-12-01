---
status: draft
issue: 3328
spec: spec/2026-12-01-3328-agent-model-tiers.md
coders:
  1: "codex — pin the upstream reporting interface and render the tier table"
  2: "codex — document step grading, scouts and the checked retry in the managed skills"
reviewers:
  - "claude (plan) — verify the prerequisite and model-selection checks"
  - "claude (diff) — verify routing, refusal handling and reporting against the plan"
files:
  - flake.lock
  - modules/programs/agent-team.nix
  - modules/programs/claude-code-managed-claude.md
  - home/development/claude-code-skills/handoff/SKILL.md
  - home/development/claude-code-skills/artifact-workflow/SKILL.md
  - plan/2026-12-01-3328-agent-model-tiers.md
dependencies:
  - flake.lock
---

# Plan: Match worker models to task risk

The manager records a starting tier for each implementation step. Scoped
scouts remain read-only. Agent-mcp supplies the model and effort and records
token usage and check outcomes. A verified failure can earn one retry on the
same provider at the next tier. Existing worker permissions, manager and
reviewer model selection, and the `agyTarget` restriction remain in effect.

## Prerequisites

Wait for nixos_config #3316 to merge and for `olafkfreund/agent-mcp#6` to land.
Verify the released `run_start` accepts `tier` and `escalated_from`, that run
results expose both, and that the report groups and counts runs, tokens,
passes, and retries by backend, model and tier. Verify the merge revision or
release containing those features before updating the pin. If the upstream
schema differs from this contract, bring the change back for review before
editing implementation files. Rebase the task branch onto merged #3316
before applying the line references below.

## Steps

1. In `flake.lock`, update only `agent-mcp` to the verified revision with
   reporting. In `modules/programs/agent-team.nix` (roles at lines 3–24,
   exports and rendered table at lines 41–57), derive tiers from the existing
   role values and append a labeled worker-tier table to the rendered team
   policy. This output already feeds the Claude, Codex and Antigravity
   instruction renderers. Map `light` to Claude Haiku and GPT-6.2-Luna at
   low effort, `standard` to Claude Sonnet and GPT-6.2-Sol at medium, and
   `heavy` to Claude Opus and GPT-6.2-Astra at high. Include Antigravity in
   worker routing only when the existing `agyTarget` policy allows it.
   Keep role entries and permissions intact. Verify the lock diff, evaluate
   the table and rendered instructions for p620 and razer, and check that
   role outputs and worker permissions match the pre-change values. Managed
   instructions must fit their existing limits, including Codex's 32 KiB cap.
2. Update `modules/programs/claude-code-managed-claude.md` (team policy near
   lines 46–72) and `home/development/claude-code-skills/artifact-workflow/SKILL.md`
   (plan rules and template near lines 40–55 and 120–135) to record `tiers:`
   by step with a one-line reason alongside `coders:`. A task at most two code
   or config files and about 40 lines, with mechanical edits or documentation
   and an existing check, starts light. Local new logic or a routine change
   outside that size starts standard with a regression check. Security,
   secrets, money, migration, concurrency or deployment changes, and changes
   lacking a reliable check of a critical invariant, start heavy regardless
   of size. Planning and review keep their existing roles.

   In `home/development/claude-code-skills/handoff/SKILL.md` (routing and
   result handling near lines 10–58), use a light agent-mcp `ask` with
   `role: explorer` for steps touching at least three files, about 100 lines,
   or multiple components. Give the scout the step and path scope. The
   manager verifies the entry points, affected files and checks in its
   report before sharing it with the worker. On scout failure the manager
   maps the step directly.

   Route tiered steps through agent-mcp even inside Herdr. Pass `model`,
   `effort` and `tier` on the existing `kind: implement`, `role: worker`
   request. Leave the current route and defaults for approved plans without
   `tiers:`. At result time the manager runs the approved check. Escalate
   only `empty_diff` for an edit-producing step or a reproducible failure of
   that check. Verify the diff, worktree, branch, HEAD and clean index. Keep
   valid edits and include the failure evidence and `escalated_from` in one
   fresh attempt on the same backend, one tier up. A heavy failure or second
   failure returns to the manager. Route refusals, guard or workspace
   failures, cancellations, timeouts, and provider or quota failures to the
   manager. Keep existing preflight remediation separate. Verify the managed
   skill assertions and rendered policy, including a legacy plan without
   tiers and the default-off Antigravity path.
3. In disposable linked worktrees, exercise the smallest representative
   light, standard and heavy grading examples and a read-only scoped scout.
   On each enabled backend verify the effective model and effort using
   provider run metadata or protocol output. A request echo alone is
   insufficient. Use fresh Codex threads and stop before rollout if an
   adapter ignores the model or effort. Prove that a light or standard
   failure starts one next-tier attempt on the same provider, a second
   failure stops, and a heavy failure or policy refusal starts no retry.
   Verify the retry keeps the original branch and HEAD, leaves the index
   clean, and retains valid changes. For the report, compare initial and
   escalated run records and check the tier, retry link, run and pass counts,
   escalation rate and available token totals. Missing token counts must
   remain unknown. Report token usage under subscription login.
4. Run `git diff --check` and repository validation, then get the independent
   diff review. Open a PR linking the three artifacts and describing who did
   each step. Wait for CI before merge. Validate p620 and razer builds as
   required by the rollout. Any activation follows the shared-host bus
   procedure. p510 requires the owner's separate approval for any build or
   deploy.

## Tests

Pass the rendered-policy checks on both desktop configurations, the scoped
scout and retry scenarios, and the upstream metadata and report verification.
Keep a legacy approved plan as a control. Record requested and effective
model and effort with the test outcome and report counts. Run repo checks
before the PR and again against the revision used for any activation.

## Rollback

Revert the implementation to restore the previous agent-mcp pin and handoff
rules. Historical tier metadata remains in agent-mcp's run records. Plans
with tier entries must use the previous worker defaults until tier support is
active again.

## Deviations

None yet.
