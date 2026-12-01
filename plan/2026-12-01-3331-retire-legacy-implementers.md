---
status: draft
issue: 3331
spec: spec/2026-12-01-3331-retire-legacy-implementers.md
coders:
  1: "codex — move Antigravity guard registration and probes to agent-mcp"
  2: "codex — move remaining callers and remove retired launcher packages"
reviewers:
  - "claude (plan) — verify guard and legacy compatibility coverage"
  - "claude (diff) — check the worker migration and guard enforcement"
files:
  - AGENTS.md
  - .claude/commands/update-antigravity.md
  - docs/applications/herdr.md
  - docs/architecture/agent-delegation.md
  - docs/tooling/agy-coder-guard.md
  - home/development/agent-implement.sh
  - home/development/agent-implement.test.sh
  - home/development/agent-mcp.nix
  - home/development/antigravity-config.nix
  - home/development/claude-code-commands/default.nix
  - home/development/claude-code-skills/handoff/SKILL.md
  - home/development/codex-cli.nix
  - home/development/herdr-run.sh
  - home/development/herdr-team.sh
  - home/development/herdr-team-test.sh
  - modules/programs/agy-guard-adapter.sh
  - modules/programs/agy-guard-adapter.test.sh
  - modules/programs/claude-code-managed.nix
  - modules/programs/claude-code-managed-claude.md
  - plan/2026-12-01-3331-retire-legacy-implementers.md
dependencies: []
---

# Plan: Retire the legacy worker launchers

Use agent-mcp for delegated Codex implementation in and outside Herdr.
The manager still checks a linked worktree, a nonempty diff when required,
the unchanged HEAD and a clean index. Preserve the defaults for legacy
plans. If #3328 lands first, preserve its tiered models and one-retry rule.
Keep the read-only Herdr paths and generic terminal launcher. Keep
Antigravity delegation disabled.

## Steps

1. In `home/development/agent-mcp.nix` (required guards and guard probes)
   and `home/development/antigravity-config.nix` (the generated
   `coderGuardHookEntry` and old launcher preflight), make
   `doctor --probe` check Antigravity's installed hook and matching
   registration. Use the existing full-entry equality check. Reuse the
   authoritative registration fragment. Use the guard's existing
   read/write fixtures to verify that passing the resolved worktree into
   the installed guard allows an inside edit and denies both an outside
   edit and a write with an absent marker. The existing adapter in agent-mcp
   sets `AGY_WORKTREE` to the implementation cwd, and managed config
   supplies `AGY_CODER=1`. Verify the pinned adapter's marker test and the
   per-version guard-probe gate. Do not launch Antigravity for testing.
   Run the existing `agy-guard-adapter.test.sh` and the guard registration
   check against a matching and a missing hook fixture. Old launchers stay
   callable until step 2.
2. In `home/development/claude-code-skills/handoff/SKILL.md`, the
   managed policy and `home/development/claude-code-commands/default.nix`,
   move delegated Codex handoffs to agent-mcp everywhere, including
   Herdr. Plans without tiers still use the default worker role and the
   manager's existing acceptance checks. Preserve the tiered workflow if
   present. Update `home/development/herdr-team.sh` so the retired Codex
   and Antigravity implementation roles direct callers to Handoff before
   opening a pane. Preserve ordinary Herdr use and read-only reviews.
   Remove the installed wrappers in `codex-cli.nix` and
   `antigravity-config.nix` once caller checks pass. Move the old
   `agy-guard-probe` dependency to the approved agent-mcp probe or retire
   the old command when its checks have a replacement. Update executable
   callers, fixtures, and active instructions. Leave historical artifact
   references and inactive sandbox reference code intact where they still
   document the old path. Run Herdr, Codex and Antigravity guard tests and
   verify package lists and generated instructions on p620 and razer.
3. From a scratch linked worktree, run a Codex Handoff and verify its
   expected edit, acceptance check, unchanged HEAD and clean index. Test
   no-tier defaults and tiered routing when present. Test guard refusal
   and verify the Antigravity adapter passes its marker in a fake backend
   run with the hook registered, with no live Antigravity invocation.
   Check p620 and razer render and build. Run a fresh independent diff
   review, open the PR with links to all artifacts, and merge after CI.

## Verification

- Compare the generated preflight for a valid hook, missing registration
  and a missing worktree. Retain the versioned guard-probe requirement.
- Run the Herdr team, agent-environment, and Antigravity guard adapter
  regression suites. Search tracked active commands and rendered
  instructions for any live dependency on either retired executable.
- Run `git diff --check`, `just validate`, and `just test-host p620` and
  `just test-host razer`. p510 builds and deployment require separate
  owner authorization.

## Rollback

Revert the PR to restore the previous dispatch, launchers and probe.

## Deviations

None yet.
