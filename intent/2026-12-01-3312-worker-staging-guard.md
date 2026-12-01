---
status: approved
issue: 3312
author: olafkfreund
---

# Intent: Enforce the worker Git staging rule

## Problem

Delegated workers must leave the Git index untouched. The shared Git guard
used by Codex, Claude and Antigravity omits staging operations from its
restrictions. Staged changes can become part of a later manager commit by
mistake.

## Proposed outcome

Codex, Claude and Antigravity worker guards reject Git operations that stage
changes or directly modify the index. Regression checks cover all three
worker entry points and confirm that workers can still inspect changes and
edit files in their assigned worktrees.

## Affected users and systems

Delegated coding workers, their manager sessions, and the repository's guard
tests. The current wrappers need this protection independently of the proposed
agent-mcp migration in #3316.

## Constraints

Preserve the manager's ability to stage changes and existing worker
restrictions. Guard tests must use disposable data and avoid mutating the
shared checkout or changing running hosts.

## Open questions

None.
