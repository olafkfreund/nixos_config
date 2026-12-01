---
status: approved
issue: 3312
intent: intent/2026-12-01-3312-worker-staging-guard.md
---

# Spec: Enforce the worker Git staging rule

## Design

Extend the Git command checks in `modules/programs/claude-coder-guard.sh`.
Claude uses this script directly, the managed Codex hook runs it in worker
sessions, and the Antigravity adapter passes worker commands to it. The change
belongs in the shared script so all three entry points enforce the same rule.

Deny `git add`, `git rm`, `git mv`, `git update-index`, and `git read-tree`.
Deny `git apply` when it updates the index through `--index`, `--cached`, or
`--3way`. Preserve worktree-only patch application and read-only Git commands
such as `git status` and `git diff --cached`. Keep the existing worker scope
of each hook so managers can still stage changes.

## Alternatives rejected

- Separate rules for each worker would duplicate a policy the hooks already
  share.
- Checking the index only after a worker exits would let staged changes persist
  during the run and leave the manager to identify and unstage them afterward.

## Risks

Workers that used `git mv` or `git rm` will need ordinary file edits for
renames and deletions. The existing command parser defines the scope of this
change, so this guard remains one layer of the worker controls.

## Verification

- Feed the staging commands and the allowed controls into the existing shared
  guard and Antigravity adapter tests. Exercise the Codex worker entry point
  with `CODEX_CODER=1` and confirm that the same staging request is allowed by
  that hook when the worker marker is absent.
- Pass synthetic hook payloads without executing the Git commands and run
  `just test-guards`. Existing read and edit checks must still pass.
