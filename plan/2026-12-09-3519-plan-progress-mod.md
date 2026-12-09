---
status: draft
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
dependencies: []
---

<!-- markdownlint-disable MD013 -->

# Plan: plan progress in the herdr left pane

Step 1 goes to a Claude worker (`coder`, through `handoff`); step 2, the build and the deploy stay with the manager. The PR merges after #3518, whose `--status-json` the mod reads.

## Decisions (from the approved spec)

- New mod `home/development/herdr-app/mods/plan-progress/` with `mod.json` (`{"place": "none", "title": "Plan"}`), `main.js`, `NIXOS.md`. Model it on `mods/reviewer/main.js`: same `herdr` imports (`focused`, `exec`, `watchFolder`, `theme`) and the same read-only git options (`READ`).
- Task lookup: focused pane cwd → `git rev-parse --show-toplevel` and `--abbrev-ref HEAD`; the first number in the branch selects `plan/*-<n>-*.md` under the top level, newest by name. No number, no repository or no plan → one dim line "no plan for this pane".
- Data: `exec("python3", ["-I", "<top>/scripts/check_plan_evidence.py", "--status-json", <plan>])`, JSON shape from #3518: `{plan, issue, status, steps: [{n, text, tier, state, evidence, red}], outcomes: [{id, text, when, evidence}], deviations, triage}` or `{plan, error}`. The mod never parses the plan.
- Refresh: `watchFolder("<top>/plan")` re-runs the status; a focus change re-resolves the task; results cached per top level.
- View: slug, then one row per step (✓ done, ● in-progress, ○ left, number, clipped text), then Done when rows (id, text, ✓ with evidence, "after merge" for post-merge). Colours from `theme()`.
- Layout: block `{"id": "plan-progress", "type": "block", "content": {"mod": "plan-progress"}, "size": {"weight": 0.6}, "min": 80}` in `sidebar-lists` after `agents`. Nix: `"plan-progress"` added to `ours` in `home/development/herdr-app.nix`.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the sidebar shows the focused task's plan | screenshot on p620 | post-merge |
| O2 a pane without a task plan shows "no plan" | screenshot on p620 | post-merge |
| O3 an Evidence edit updates the view in seconds | live check on p620 | post-merge |
| O4 passes herdr-app check, listed in ours, deployed | herdr-app check, just test-host p620 and razer | pre-merge |

## Steps

1. `home/development/herdr-app/mods/plan-progress/{mod.json,main.js,NIXOS.md}`: write the mod as decided above → verify by `herdr-app check` on the mod directory, and by running its status-to-rows function on a fixture JSON (the #3518 shape) with `node` to print the rows.
   Deps: none. Traps: read-only (no git command that changes state, never write the plan); no new npm dependency; keep `main.js` short, following `reviewer`'s structure.
2. `home/development/herdr-app/layouts/freund.json` and `home/development/herdr-app.nix`: add the layout block and the `ours` entry → verify by `just check-syntax`, `just test-host p620` and `just test-host razer`.
   Deps: 1. Traps: the layout is JSON (no comments); `managed.json` picks the mod up from `ours`.

## Post-merge

1. After #3518 and this PR are merged: `git -C ~/.config/nixos pull`, announce on the bus, deploy p620 and razer (`just p620`, `just deploy-via-p620 razer`).
2. On p620: screenshot a task worktree pane (O1) and a pane on `main` (O2); add an Evidence line to a plan and watch it flip (O3). Tick the issue checklist.

## Tests

- `herdr-app check` → pass. `just test-host p620`, `just test-host razer` → build.

## Rollback

Revert the PR and redeploy; the sidebar returns to its current blocks.

## Deviations

None yet.

## Evidence

## Review triage
