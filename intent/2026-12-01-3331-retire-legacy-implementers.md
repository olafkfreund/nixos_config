---
status: approved
issue: 3331
author: olafkfreund
---

# Intent: Retire the legacy worker launchers

## Problem

The agent-mcp migration in #3316 leaves two worker launchers installed.
Antigravity still depends on its old launcher for the worktree marker.

## Proposed outcome

Delegated implementation uses agent-mcp. Antigravity workers receive
`AGY_WORKTREE` and the required coder markers, and the agent-mcp probe
checks that they are present. The legacy launchers can then be removed
without leaving broken commands, skills or documentation.

## Affected users and systems

Claude, Codex and Antigravity delegation on NixOS hosts with agent-mcp.

## Constraints

Start implementation after #3316 merges. Preserve worktree verification,
worker permissions and the existing restriction on Antigravity delegation.
Verify the replacement before removing the fallback launchers.

## Open questions

None.
