---
status: approved
issue: 3593
author: olafkfreund
---

# Intent: the Herdr app's plan panel follows focus without lag

## Problem

The plan panel (`plan-progress`, #3588) refreshes only on its 5 s timer, not when the owner moves focus to another
space or pane. For up to two ticks after a switch it shows the previous pane's task, so it looks as if it read the
wrong repository: with the nixarchy space focused it showed `following chore/60-runs-cleanup`, an agent-mcp worktree,
because the agent-mcp space had been focused just before. The owner relies on the panel to see where the agents are,
so a stale panel is misleading.

## Proposed outcome

- **O1.** After the owner focuses another space or pane, the panel shows that pane's task within about 1 s.
- **O2.** Between the switch and the new result, the panel never shows the previous pane's task as if it were the
  focused one's: it shows the new pane's last known rows, or nothing.
- **O3.** With focus unchanged, the panel still refreshes every 5 s as today, and the work per tick does not grow.

## Affected users and systems

The owner on p620 and razer, through the Herdr app's `plan-progress` mod
(`home/development/herdr-app/mods/plan-progress/`).

## Constraints

- Read-only, as today; no new commands per tick when focus has not changed.
- Deployed by Home Manager on p620 and razer; p510 is not touched.

## Open questions

None.
