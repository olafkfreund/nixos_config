---
status: approved
issue: 3634
author: olafkfreund
---

# Intent: plan progress in the Agents sidebar, project layouts with issues and runs panes

## Problem

The owner runs many agents across about 20 Herdr workspaces, one per project, and cannot see from the TUI what each one
is doing or how much of its work is left.

- **Plan progress lives in panes you open by hand.** The left Agents sidebar shows an agent's state (working, idle,
  blocked) but not its task. Progress against the approved intent/spec/plan is visible only in the plan-progress pane
  (`prefix+alt+s`, #3630), one pane at a time.
- **Every plan already records its own progress.** A covered plan records each finished step in `## Evidence`, and
  `scripts/check_plan_evidence.py --status-json` reports every step as done or open.
- **Issues and Actions runs are not on screen by default.** The owner opens them on demand (`prefix+alt+i`, the
  palette) or runs `gh issue list` and `gh run list` by hand. A new issue, or a run that starts or fails, goes unseen
  until someone looks.

Herdr 0.9.5 supports both fixes:

- **Sidebar line.** A plugin can attach named tokens to a pane (`pane.report_metadata`), and
  `[ui.sidebar.agents] rows` can show a token as `$name` under each agent.
- **Project layouts.** cloudmanic/herdr-plus (MIT, Go) opens a project from a TOML template with up to four panes per
  tab, and its `worktrees/` files apply the same layout to a git worktree of that repo.

## Proposed outcome

- **O1.** Each agent row in the Agents sidebar has a line with its task: the issue number and the stage
  (`intent draft`, `spec approved`, …). Once the plan is approved, the line shows steps done of total and the next
  open step, for example `#3629 plan 3/7 · next: 4 docs`.
- **O2.** An agent whose working directory belongs to no task shows no extra line, and the sidebar looks as it does
  today.
- **O3.** The line updates within 30 seconds of a change to the task's intent, spec or plan file, such as a new
  Evidence line.
- **O4.** herdr-plus is installed through the flake on p620 and razer, and its Projects picker lists the owner's
  projects.
- **O5.** Opening any project from herdr-plus, as a workspace or as a git worktree, gives one layout: the agent's pane
  on top, and below it two panes side by side with the open GitHub issues and the GitHub Actions runs of that project's
  repository.
- **O6.** Both panes refresh at least every 5 minutes. They also refresh within 2 minutes of an issue opening or
  closing, or a run starting or finishing, in that repository.
- **O7.** `docs/applications/herdr.md` describes the sidebar line, herdr-plus, the layout and how to add a project.

## Affected users and systems

- Hosts: p620 and razer. p510 runs herdr since #3601, but gets this only with the owner's OK.
- `home/development/herdr-plugins/plan-progress/` (the sidebar reporter), `home/development/herdr.nix` (sidebar rows,
  herdr-plus install, its config), a new `pkgs/herdr-plus/` and `pkgs/default.nix`, and the herdr-plus project
  templates.
- The freund plugin's issues and actions panes (`home/development/herdr-plugins/freund/`) if the layout reuses them.
- GitHub API use: every open project pane polls its repo.

## Constraints

- **Install through the flake.** No `curl | sh` and no unpinned release binary. herdr-plus's own build step downloads
  a release when Go is missing, so the flake builds it from pinned source like zoetrope and plan-progress.
- **Herdr's config stays read-only.** `~/.config/herdr/config.toml` is a Nix store symlink. The sidebar rows and any
  keys go in `herdr.nix`, and herdr-plus's config and project files are written by Home Manager.
- **The sidebar line is display only.** The reporter uses `pane.report_metadata` tokens, never `pane.report_agent`, so
  agent state, waits and notifications are unchanged.
- **Polling within GitHub's rate limit.** About 20 projects with two panes each must stay well inside the 5,000
  requests per hour of the `gh` login. A check that finds no change should cost no quota (ETag `304` responses).
- **Timers at least 1–2 s.** That is the herdr-app timer lesson from #3606. The reporter and pane loops use
  intervals of seconds or more.
- **Shared-host rules apply.** Agent-bus announcement before any deploy, and no p510 build or deploy without asking.

## Open questions

1. **Subagents.** Herdr lists panes, so Claude Task subagents and agent-mcp workers have no rows of their own. Should
   the parent agent's line also show running workers, for example `step 4 → codex running`? Default: not in this task.
   The plan's Evidence already counts finished steps, whoever did them.
2. **Which projects.** One template per workspace directory listed in the flake, or one generated for every git repo
   under `~/Source` and `~/.config/nixos`? Default: a list in `herdr.nix`, generated into one template each.
3. **The two panes.** Reuse the freund plugin's issues and actions panes (fuzzy filter, preview, open in browser, and
   they already reload on a timer)? Or show the plain `gh issue list` and `gh run list` output of the screenshot?
   Default: reuse the freund panes, with their refresh moved to the 5-minute and change-triggered rule of O6.
4. **Live task list.** Add a fourth sidebar row with the agent's own live task list (the agent-plans data)?
   Default: no. Three rows already make each agent take more space.
