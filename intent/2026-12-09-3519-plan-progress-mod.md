---
status: approved
issue: 3519
author: olafkfreund
---

# Intent: plan progress in the herdr left pane

## Problem

When an agent works through a plan in a herdr pane, the owner cannot see how far it has got without reading the
plan file or the agent's scrollback. Several tasks often run in parallel worktrees, which makes this worse.

## Proposed outcome

- **O1.** A herdr-app mod `plan-progress` in the left sidebar of the `freund` layout, below `freund-agents`, shows
  the focused task's plan: its title, each step as done, in progress or left, and the Done-when outcomes.
- **O2.** It finds the task from the focused pane's working directory: the issue number in the worktree's branch
  selects `plan/*-<issue>-*.md`. With no matching plan it shows a short "no plan" line, not an error.
- **O3.** It refreshes within a few seconds when the plan file changes, by reading
  `check_plan_evidence.py --status-json` (#3518), not by parsing the plan itself.
- **O4.** The mod passes `herdr-app check`, is listed in `ours` in `home/development/herdr-app.nix`, and is
  deployed on p620 and razer.

## Affected users and systems

- herdr-app on p620 and razer (Home Manager): `home/development/herdr-app/mods/`, `layouts/freund.json`,
  `home/development/herdr-app.nix`.
- The owner, watching agent work.

## Constraints

- Depends on #3518 (`--status-json`); it lands after it.
- Read-only: the mod never edits a plan or runs git commands that change state.
- Fits the existing sidebar; no new layout.

## Open questions

None.
