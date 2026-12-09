---
status: approved
issue: 3535
author: olafkfreund
---

# Intent: herdr TUI plan-progress plugin with Ctrl+click on plan links

## Problem

The plan-progress view (#3519, #3520) lives only in the herdr-app desktop window, as a sidebar block. Most agent work
runs in the herdr TUI, where a task's plan cannot be seen beside the agent, and a plan path shown in a pane cannot be
opened as progress.

A prototype herdr TUI plugin, linked from a scratch directory on p620 only, showed this works. A reboot can lose it, it
is not on razer, and it is not in the repository.

## Proposed outcome

- **O1.** In the herdr TUI on p620 and razer, the command palette action "plan-progress: open pane" opens a split pane
  beside the focused pane. It shows that folder's task plan: its steps, its Done-when outcomes and, once every step is
  done, the report's gap count.
- **O2.** The pane updates within 10 seconds of an Evidence change in the plan.
- **O3.** A pane in a folder without a task plan says "no plan" and why: on `main`, or not a git repository.
- **O4.** A Ctrl+click on a `file://` link to `plan/<date>-<issue>-<slug>.md` opens the pane for that plan, even on
  `main`. Other links behave as before.
- **O5.** The plugin is installed by the Home Manager configuration on p620 and razer, and survives a reboot. The
  scratch prototype is unlinked.

## Affected users and systems

- The owner's herdr TUI sessions on p620 and razer.
- `home/development/herdr.nix`, the module that already installs the zoetrope plugin declaratively.
- The deployed `plan-status` and `plan-report` commands from `home/development/herdr-app.nix` (#3519, #3520), read-only.
- p510 is not affected.

## Constraints

- Install it the way zoetrope is installed: plugin files from the Nix store through `xdg.configFile`, linked by a Home
  Manager activation step. No imperative `herdr plugin install`.
- Reuse the deployed `plan-status` and `plan-report`; no second plan parser, and no task-branch code run by the pane.
- Pick the plan with the same rule as the herdr-app mod: the newest `plan/*-<issue>-*.md` for the issue number in the
  branch name.
- A link handler must match plan files only, so every other Ctrl+click keeps its current behaviour.
- Read-only: the plugin never edits a plan.
- p510: no build or deploy.

## Open questions

- Should the palette action also get its own key? It can be opened from the palette (prefix+shift+p) and by Ctrl+click,
  so this intent assumes no key.
