---
status: approved
issue: 3352
author: olafkfreund
---

# Intent: Show Codex workers in Herdr TUI

## Problem

Herdr recognizes interactive Codex panes. Codex's own subagents share the
parent pane, and the current sidebar does not display the count its hooks
publish. The existing session graph is enabled, but its local executable
points to a missing Nix store interpreter. Handoff and review runs managed by
agent-mcp also lack a live entry in Herdr. The user cannot tell who is working
or inspect an individual worker consistently across those launch paths.

## Proposed outcome

- The Herdr sidebar shows the active native subagent count on its Codex
  parent. The user can open a live view that identifies each child and shows
  its progress.
- Interactive Codex workers in Herdr panes remain visible and focusable.
  Guarded agent-mcp runs show up individually with their current state and
  inspectable progress, whether started from Codex or Claude. Associate each
  run with its originating session or pane when that identity is available.
  Locally managed runs with no Herdr parent can be found in the host's run view.
- Completed, failed and cancelled workers leave the active count. Reattaching
  the TUI recovers current state. Multiple concurrent workers stay distinct.
- Verify two native Codex children alongside a managed run. Check start,
  completion, cancellation, and reconnect, and confirm Claude's existing
  visibility still works.

## Affected users and systems

Herdr TUI on p620 and razer, its managed Codex and Claude integrations, the
local session graph, and agent-mcp runs available to those hosts. Native
workers in a remote Herdr workspace belong to the remote session that owns
them. This scope covers workers whose lifecycle data is available locally or
through that remote session.

## Constraints

Preserve the approved-plan workflow, existing worker guards, and process
cancellation semantics. Keep the user's current pane focused on background
launches. Surface only the information available to the owning session.
Keep existing Claude and interactive Codex pane controls intact.

## Open questions

None.
