---
status: approved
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
  - AGENTS.md
  - modules/programs/agent-team.nix
  - modules/programs/claude-code-managed-claude.md
  - home/development/agent-rules/codex-standards.md
  - home/development/agent-rules/agy-standards.md
  - home/development/claude-code-commands/default.nix
  - home/development/claude-code-skills/handoff/SKILL.md
  - home/development/claude-code-skills/artifact-workflow/SKILL.md
  - plan/2026-12-01-3328-agent-model-tiers.md
dependencies:
  - flake.lock
---

# Plan: Match worker models to task risk

The manager records a starting tier for each implementation step. Scoped
scouts remain read-only. Agent-mcp selects models and records token usage
and run verdicts. The manager records acceptance checks in the handoff and
PR verification. A verified failure can earn one retry on the
same provider at the next tier. Existing worker permissions, manager and
reviewer model selection, and the `agyTarget` restriction remain in effect.

## Prerequisites

Wait for nixos_config #3316 to merge and for `olafkfreund/agent-mcp#6` to land.
Verify the released `run_start` accepts `tier` and `escalated_from`, that run
results expose both, and that the report groups and counts runs, tokens,
verdict passes, and retries by backend, model and tier. Verify the merge revision or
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
   instruction renderers. Map `light` to Claude Haiku and `gpt-6-luna` at
   low effort, `standard` to Claude Sonnet and GPT-6.2-Sol at medium, and
   `heavy` to Claude Opus and GPT-6.2-Astra at high. Include Antigravity in
   worker routing only when the existing `agyTarget` policy allows it.
   Export tiers separately from `roles`, which is serialized into agent-mcp
   config and consumed by agent definitions. Compare the baseline and changed
   `nix eval --json --file modules/programs/agent-team.nix roles` outputs.
   Use `git diff -- flake.lock` to confirm the pin scope. For p620 and razer
   build these attributes under `nixosConfigurations.<host>.config` with
   `nix build --no-link --print-out-paths`: `environment.etc."claude-code/CLAUDE.md".source`,
   `home-manager.users.olafkfreund.home.file.".codex/AGENTS.md".source`,
   `home-manager.users.olafkfreund.home.file.".gemini/AGENTS.md".source`, and
   `home-manager.users.olafkfreund.xdg.configFile."agent-mcp/config.json".source`.
   Compare `jq '.roles.worker'` against the baseline and use `wc -c` on the
   rendered AGENTS.md files. Codex requires fewer than 32,768 bytes.
2. Update `modules/programs/claude-code-managed-claude.md` (team policy near
   lines 46–72) and `home/development/claude-code-skills/artifact-workflow/SKILL.md`
   (plan rules and template near lines 40–55 and 120–135) to record `tiers:`
   by step with a one-line reason alongside `coders:`. A task at most two code
   or config files and about 40 lines, with mechanical edits or documentation
   and an existing check, starts light. Local new logic or a routine change
   outside that size starts standard with a regression check. Security,
   secrets, money, migration, concurrency or deployment changes, and changes
   lacking a reliable check of a critical invariant, start heavy regardless
   of size. The manager writes an acceptance check for an ordinary step that
   lacks one before handing it off. Grade manager-executed steps as well;
   their tier records the rubric decision and has no effect on the manager's
   model or agent-mcp reports. Planning and review keep their existing roles.

   Align the Claude-only mechanics section in
   `modules/programs/claude-code-managed-claude.md` (lines 86–93), the
   `execute-plan` dispatch and retry text in
   `home/development/claude-code-commands/default.nix` (lines 23–30), the
   Model by stage text in `home/development/agent-rules/codex-standards.md`
   (lines 34–41) and `home/development/agent-rules/agy-standards.md`
   (lines 7–10), and the Herdr delegation section of `AGENTS.md` (around
   line 101). Tiered delegated steps use `handoff` via agent-mcp, including
   Claude steps named `coder` and sessions inside Herdr. Only legacy steps
   retain the native Sonnet coder and `herdr-team finish --verify` routes.
   Tiered steps use the same retry decision regardless of caller.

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
   `tiers:`. Replace the generic failed-handoff fallback near lines 53–57
   for tiered steps. Escalate only an `empty_diff` verdict for an
   edit-producing step with a verified workspace, or a failed approved check
   after a `succeeded` verdict with `workspace_unverified: false`. Re-run the
   check unchanged once to confirm the same failure. No other failed verdict
   qualifies, even when it changed files. Verify the diff, worktree, branch,
   HEAD and clean index. Keep
   valid edits and include the failure evidence and `escalated_from` in one
   fresh attempt on the same backend, one tier up. A heavy failure or second
   failure returns to the manager. Route refusals, guard or workspace
   failures, cancellations, timeouts, and provider or quota failures to the
   manager. Keep existing preflight remediation separate. Verify the managed
   skill assertions and rendered policy, including a legacy plan without
   tiers and the default-off Antigravity path.
3. In disposable linked worktrees, grade a small mechanical edit, routine
   new logic and a security-sensitive change. Record `git status --porcelain`
   before and after the read-only scout and include its checked report in the
   worker prompt for a larger test step. Use Claude's stream-json `system`
   init `model` and Codex's `thread/start` response `model` and
   `reasoningEffort` for fresh threads. Compare the thread response to the
   `turn/start` effort. If the turn overrides the thread setting, require
   backend evidence for that override before calling the check verified.
   For Claude effort, seek provider-reported effective settings for that
   run. The adapter's `--effort` argv is diagnostic evidence only. A request
   echo or unreported effective setting leaves the check unverified and
   blocks rollout until the adapter or provider supplies evidence.

   In one edit-producing fixture, produce `empty_diff` deliberately. In
   another, make an ordinary edit against a known failing approved check
   and reproduce that failure from the same state. Prove that an eligible
   light or standard failure starts one next-tier attempt on the same
   provider, a second failure stops, and a heavy failure or a policy refusal
   starts no retry.
   Verify the retry keeps the original branch and HEAD, leaves the index
   clean, and retains valid changes. For the report, compare initial and
   escalated run records and check the tier, retry link, run and pass counts,
   escalation rate and available token totals. Check that acceptance-check
   failures appear in the manager's verification and do not change a saved
   agent-mcp run verdict. Missing token counts must remain unknown. Report
   token usage under subscription login.
4. Run `git diff --check` and `just validate`, then get the independent
   diff review. Open a PR linking the three artifacts and describing who did
   each step. Wait for CI before merge. Run `just test-host p620` and
   `just test-host razer` from p620 before any rollout. Any activation
   follows the shared-host bus procedure. p510 requires the owner's separate
   approval for any build or deploy.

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

- Step 1 retained the agent-mcp pin. Merged #3316 already pins `f502c69`,
  which includes the verified reporting interface and the Antigravity fixes.
