---
status: approved
issue: 3588
author: olafkfreund
---

# Intent: the Herdr app's plan panel follows the task the agents are working on

## Problem

The owner wants to glance at the Herdr app and see where the agents are against the task's intent, spec and plan,
and what is left before they finish.

The `plan-progress` mod (`home/development/herdr-app/mods/plan-progress/`) shows a plan only when the focused pane's
own branch carries the issue number. A manager session runs in `~/.config/nixos` on `main` and does the task in a
worktree (`../nixos-<issue>`), so for the whole task the panel says "no plan for this pane". Starting each session in
its worktree is no answer: Claude Code keeps memory per folder, so the session would lose this repository's notes.

The panel also knows only `plan/` files. During the intent and spec stages, before a plan exists, it shows nothing,
so the owner cannot see which gate a task is waiting at.

## Proposed outcome

- **O1.** With the focused pane on a branch without an issue number (the manager on `main`), the panel shows the
  task whose intent, spec or plan file changed most recently across the repository's worktrees, and says that it
  is following that task rather than the pane's own branch.
- **O2.** The panel shows the task's stage: intent, spec and plan, each as missing, draft or approved, so the
  owner sees which gate the task waits at before any plan exists.
- **O3.** Once the plan exists, the panel shows its steps (done, in progress, to do) and outcomes as it does today,
  plus one line of what is left: steps not done and outcomes not proven.
- **O4.** The panel catches up within about 5 s of an agent writing a file in the task's `intent/`, `spec/` or
  `plan/` folder in its worktree.
- **O5.** A pane on a numbered branch still shows its own task, and a remote pane still says so; both gain only
  the stage line.

## Affected users and systems

The owner, on p620 and razer, through the Herdr app's `plan-progress` mod and its docs
(`docs/applications/herdr.md`). Every repository opened in the app, not only this one. The herdr TUI plugin
(#3535) is not changed.

## Constraints

- Read-only: the mod only runs git with its existing no-lock flags and reads files; it never writes to a worktree.
- Branch code never runs: step state still comes from the deployed `plan-status`, as today.
- Cheap enough for the existing 5 s refresh across about ten worktrees.
- Deployed by Home Manager on p620 and razer; p510 is not touched.

## Open questions

1. Several tasks in flight at once: show only the newest (recommended, simplest), or one block per active task?
2. Stale worktrees: should a task whose files have not changed for some days (say 7) count as no active task,
   so the panel says "no active task" instead of showing an old one? Recommended: yes, 7 days.
