---
status: approved
issue: 3312
spec: spec/2026-12-01-3312-worker-staging-guard.md
coders:
  1: "codex — implement the shared Git policy and its direct regression cases"
  2: "codex — exercise staging through the existing Antigravity adapter fixture"
reviewers:
  - "agy (plan) — check scope and verification coverage across the three hooks"
  - "agy (diff) — verify the Codex implementation against the approved plan"
files:
  - modules/programs/claude-coder-guard.sh
  - modules/programs/claude-coder-guard.test.sh
  - modules/programs/agy-guard-adapter.test.sh
  - plan/2026-12-01-3312-worker-staging-guard.md
dependencies: []
---

# Plan: Enforce the worker Git staging rule

Claude, Codex and Antigravity worker sessions share one Git command guard.
Block explicit index mutations there, preserve ordinary worktree edits and Git
inspection, and keep the existing hook scope so managers can stage. Use
synthetic hook payloads for verification. The commands in those payloads will
never execute.

## Steps

1. In `modules/programs/claude-coder-guard.sh` (Git dispatch around lines
   113–140), deny `add`, `rm`, `mv`, `update-index` and `read-tree` with an
   index-specific message. Deny `apply` with `--index`, `--cached`, `--3way`
   or `-3` when the invocation applies the patch. Preserve plain worktree
   application and check-only `git apply --check --index`. Include a deny
   case with `--check --apply --index`, since `--apply` requests a write.
   Reuse the existing
   Git global-option handling and the guard's existing shell command parser.
   In `modules/programs/claude-coder-guard.test.sh` (the block and allow
   tables around lines 75–116), move `git add -A` from the allow table to the
   block table. Cover each verb and apply option, a command using `git -C`,
   and the allowed apply and read-only cases. Verify with
   `bash modules/programs/claude-coder-guard.test.sh`.
2. In `modules/programs/agy-guard-adapter.test.sh` (the deny and allow tables
   around lines 35–46 and the inactive-worker tests around line 152), cover a
   staging request in worker mode, the same request in inactive mode using
   the existing empty-marker test helper, and a read-only Git control.
   Preserve the existing file-edit checks.
   Verify with `bash modules/programs/agy-guard-adapter.test.sh`.
3. Exercise the managed Codex entry point declared in
   `modules/programs/claude-code-managed.nix` around lines 416–424 and 1175.
   From the task worktree, realize only the p620 hook script with
   `nix build --no-link --print-out-paths '.#nixosConfigurations.p620.config.environment.etc."codex/hooks/coder-guard".source'`.
   Pass `{"tool_input":{"command":"git add -- file"}}` to the resulting script
   with `CODEX_CODER=1` and expect exit 2. Pass the same payload with the
   marker removed and expect exit 0. With worker mode active, a payload for
   `git diff --cached` must exit 0. Use the resulting store path directly so
   verification does not depend on the host's installed hook. This step
   creates no repository file and does not require a host switch.

## Tests

Run `just test-guards` after the targeted checks and run `git diff --check`.
All assertions must pass. Capture the Codex probe's exit statuses for the diff
review. Pass only synthetic input and keep the shared system checkout and
running hosts out of the test path.

## Rollback

Revert the implementation commit to restore the previous shared guard and
fixtures. A later activation would then pick up the previous guard behavior.

## Deviations

- Diff review identified `git apply --intent-to-add` and its `-N` alias as
  additional index mutations. The shared guard and fixture cover both forms.
- The step 2 handoff required a clean worktree, so the lead committed step 1
  separately. For rollback, revert both implementation commits in reverse
  order.
