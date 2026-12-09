---
status: approved
issue: 3519
spec: spec/2026-12-09-3519-plan-progress-mod.md
coders:
  1: coder  # independent: builds against the JSON shape fixed in the #3518 spec, checked by herdr-app check and a fixture
tiers:
  1: "standard — a new herdr mod (one JS file, a manifest, a note), checked by herdr-app check and a fixture run"
  2: "light — wiring: one layout block and one list entry, checked by just test-host"
reviewers:
  - codex (plan)  # step 1 is standard, so the plan review runs
  - codex (diff)  # a different provider from the implementer (a Claude worker)
files:
  - plan/2026-12-09-3519-plan-progress-mod.md
  - home/development/herdr-app/mods/plan-progress/*
  - home/development/herdr-app/layouts/freund.json
  - home/development/herdr-app.nix
  - spec/2026-12-09-3519-plan-progress-mod.md  # one decision changed after the plan review, re-approved with the plan
dependencies: []
---

<!-- markdownlint-disable MD013 -->

# Plan: plan progress in the herdr left pane

Step 1 goes to a Claude worker (`coder`, through `handoff`); step 2, the build and the deploy stay with the manager. The PR merges after #3518, whose `--status-json` the mod reads.

## Decisions (from the approved spec)

- New mod `home/development/herdr-app/mods/plan-progress/` with `mod.json` (`{"place": "none", "title": "Plan"}`), `main.js`, `NIXOS.md`. Model it on `mods/reviewer/main.js`: same `herdr` imports (`focused`, `exec`, `watchFolder`, `theme`) and the same read-only git options (`READ`).
- Task lookup: focused pane cwd → `git rev-parse --show-toplevel` and `--abbrev-ref HEAD`; the first number in the branch selects `plan/*-<n>-*.md` under the top level, newest by name. No number, no repository or no plan → one dim line "no plan for this pane".
- Data: `exec("plan-status", [<plan>])`, a command deployed by `home/development/herdr-app.nix` (`pkgs.writeShellScriptBin "plan-status"` running `python3 -I ${../../scripts/check_plan_evidence.py} --status-json "$@"`, a store copy from main), so code on a task branch never runs in the sidebar. JSON shape from #3518: `{plan, issue, status, steps: [{n, text, tier, state, evidence, red}], outcomes: [{id, text, when, evidence}], deviations, triage}` or `{plan, error}`. The mod never parses the plan. Exit 2 with `{error}` shows the message as one line; a failure to start `plan-status` shows the exec error as one line.
- Refresh: `watchFolder("<top>/plan")` re-runs the status; a focus change re-resolves the task; results cached per top level.
- View: slug, then one row per step (✓ done, ● in-progress, ○ left, number, clipped text), then Done when rows (id, text, ✓ with evidence, "after merge" for post-merge). Colours from `theme()`.
- Layout: block `{"id": "plan-progress", "type": "block", "content": {"mod": "plan-progress"}, "size": {"weight": 0.6}, "min": 80}` in `sidebar-lists` after `agents`. Nix: `"plan-progress"` added to `ours` in `home/development/herdr-app.nix`.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the sidebar shows the focused task's plan | screenshot on p620 | post-merge |
| O2 a pane without a task plan shows "no plan" | screenshot on p620 | post-merge |
| O3 an Evidence edit updates the view in seconds | live check on p620 | post-merge |
| O4 passes herdr-app check, listed in ours, deployed | herdr-app check and test-host before merge; the switch on p620 and razer | post-merge |

## Steps

1. `home/development/herdr-app/mods/plan-progress/{mod.json,main.js,NIXOS.md}`: write the mod as decided above → verify by `herdr-app check` on the mod directory, and by running its status-to-rows function with `node` on three fixtures: a #3518-shape JSON (rows printed), an `{error}` object, and an exec failure (each one line).
   Deps: none. Traps: read-only (no git command that changes state, never write the plan); no new npm dependency; keep `main.js` short, following `reviewer`'s structure.
2. `home/development/herdr-app/layouts/freund.json` and `home/development/herdr-app.nix`: add the layout block, the `ours` entry and the `plan-status` command in `home.packages` → verify by `just check-syntax`, `just test-host p620` and `just test-host razer`.
   Deps: 1. Traps: the layout is JSON (no comments); `managed.json` picks the mod up from `ours`.

## Post-merge

1. After #3518 and this PR are merged: `git -C ~/.config/nixos pull`, announce on the bus, deploy p620 and razer (`just p620`, `just deploy-via-p620 razer`).
2. On p620: screenshot a task worktree pane (O1) and a pane on `main` (O2); add an Evidence line to a plan and watch it flip (O3). Tick the issue checklist.

## Tests

- `herdr-app check` → pass. `just test-host p620`, `just test-host razer` → build.

## Rollback

Revert the PR and redeploy; the sidebar returns to its current blocks.

## Deviations

- Step 1 (Claude worker): the pure status-to-rows function lives in `rows.js`, because `main.js` imports `herdr`, which `node` cannot load for the fixture run (the `inbox` mod does the same with `logic.js`). A 5 s timer refreshes the view as well as `watchFolder`, so a focus change re-resolves the task. The run was marked `denied_actions` by agent-mcp after one guard-hook timeout; the work was complete and the manager finished the step.
- Step 1 (manager): an empty `evidence` array is truthy in JavaScript, so every outcome showed ✓; `rows.js` now tests `evidence?.length`.
- Codex diff review r1 (627dc209e): a remote pane shows "no plan (remote pane)" (machine found as the reviewer mod does) instead of looking its path up locally; a pane without a working directory clears the view, and a sequence number keeps an older lookup from restoring stale rows; the list scrolls; an outcome's state comes before its clipped text. The `busy` guard is gone: overlapping refreshes are harmless because only the newest one is shown. The parked #2974 intent, flipped by the intent-approval glob, is restored to draft.

## Evidence

- 1: 9dfe9e8d9
- 1: `herdr-app check home/development/herdr-app/mods/plan-progress` → check passed
- 1: `node rowsOf on three fixtures (status JSON, error object, exec failure)` → rows, one error line, one exec-error line
- 2: 0e528322d
- 1: 627dc209e
- 1: `herdr-app check home/development/herdr-app/mods/plan-progress` → check passed (after r1 fixes)
- 2: `just test-host p620 && just test-host razer` → both built

## Review triage

- codex-plan r1: 3 findings
- codex-plan r1 F1 [blocker] the mod runs the checker from the focused worktree, so branch code runs => fixed (spec/2026-12-09-3519-plan-progress-mod.md)
- codex-plan r1 F2 [blocker] O4 needs a deploy but was marked pre-merge => fixed (plan/2026-12-09-3519-plan-progress-mod.md)
- codex-plan r1 F3 error and launch-failure display not checked => fixed (plan/2026-12-09-3519-plan-progress-mod.md)
- codex-diff r1: 4 findings
- codex-diff r1 F1 a remote pane's path is looked up on the local machine => fixed (627dc209e)
- codex-diff r1 F2 a pane without a working directory keeps the previous plan => fixed (627dc209e)
- codex-diff r1 F3 rows below the block's height cannot be reached => fixed (627dc209e)
- codex-diff r1 F4 clipping hides an outcome's state => fixed (627dc209e)
