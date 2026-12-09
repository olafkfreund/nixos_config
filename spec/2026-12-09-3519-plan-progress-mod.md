---
status: approved
issue: 3519
intent: intent/2026-12-09-3519-plan-progress-mod.md
---

# Spec: plan progress in the herdr left pane

## Design

A new mod `home/development/herdr-app/mods/plan-progress/` (`mod.json`, `main.js`, `NIXOS.md`), built like the
existing `reviewer` mod, which already finds a pane's repository and watches a folder.

- **Placement.** `layouts/freund.json` gets a block `{"id": "plan-progress", "content": {"mod": "plan-progress"}}`
  in `sidebar-lists`, below `agents`, with a small weight and a `min` height so it does not crowd the agent list.
  `mod.json` is `{"place": "none", "title": "Plan"}`, as the other sidebar mods.
- **Finding the task.** From `focused()` take the focused pane's working directory, then with the read-only git
  options `reviewer` uses: `git rev-parse --show-toplevel` and `git rev-parse --abbrev-ref HEAD`. The first number
  in the branch (`feat/3518-…` gives 3518) selects `plan/*-<n>-*.md` under the top level; the newest by name wins.
  No number, no git repository, or no matching plan shows one dim line ("no plan for this pane").
- **Reading.** `exec("plan-status", [<plan>])`: a command deployed by `home/development/herdr-app.nix` that runs
  the store copy of `check_plan_evidence.py --status-json` (#3518) from main, so code on a task branch never
  runs in the sidebar. The mod never parses the plan itself. An `error` field, or a failure to start the
  command, is shown as one line.
- **Refreshing.** `watchFolder("<top>/plan")` re-runs the status on any change in that folder, and a focus change
  re-resolves the task. Results are kept per top level, so switching panes back is instant.
- **Showing.** The plan title (slug), then one row per step: a mark (done ✓, in progress ●, left ○), the step
  number and the first words of its text, coloured from `theme()`. Below, the Done when rows: id and text, ✓ when
  it has evidence, "after merge" for post-merge rows. Long text is clipped to the pane width.
- **Nix.** Add `"plan-progress"` to `ours` in `home/development/herdr-app.nix`; the existing sync copies it and
  `managed.json` lists it.

## Alternatives rejected

- **Extend the upstream `agent-plans` mod.** It shows the agent's own to-do list from a hook, a different source;
  patching an upstream mod would be overwritten by its updates.
- **Parse the plan in JavaScript.** A second parser drifts from the gate; `--status-json` exists for this.
- **Poll on a timer.** `watchFolder` is already used by `reviewer` and costs nothing while idle.

## Risks

- A worktree on a branch without the issue number shows no plan. Acceptable: every task branch carries it
  (`<type>/<issue>-<description>`).
- `python3` must be on the herdr-app's `PATH`; it is on p620 and razer. If missing, the mod shows the exec error
  as one line.
- The sidebar gets one more block; the min height keeps the agents list usable.

## Verification

- O1: on p620 after the switch, a pane in a task worktree shows its plan in the left sidebar under Agents;
  screenshot.
- O2: a pane in `~/.config/nixos` (on `main`) shows "no plan for this pane"; a pane in a task worktree shows that
  task's plan.
- O3: adding an Evidence line to the plan file flips that step to done within a few seconds, without switching
  panes.
- O4: `herdr-app check` passes for the mod; `just test-host p620` and `just test-host razer` build; deployed on
  both.
