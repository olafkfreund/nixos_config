---
status: draft
issue: 4021
tiers:
  1: "standard — new selection logic in one mod, with node tests"
  2: "standard — a new shared value and its pure builder, with node tests"
  3: "standard — a patch to a third-party mod, checked by its build and herdr-app check"
  4: "light — text in two documents, with the markdown lint"
reviewers:
  - codex (plan) # agent-team plan review
  - codex (diff) # agent-team diff review
files:
  - plan/2026-12-30-4021-herdr-task-plan.md
  - home/development/herdr-app/mods/plan-progress/main.js
  - home/development/herdr-app/mods/plan-progress/rows.js
  - home/development/herdr-app/mods/plan-progress/test.mjs
  - home/development/herdr-app/mods/plan-progress/NIXOS.md
  - home/development/herdr-app/patches/agent-plans-task.patch
  - home/development/herdr-app.nix
  - docs/applications/herdr.md
dependencies: []
---

# Plan: show the task's intent, spec and plan in both Herdr panels

## Why

The left Plan block (our `plan-progress` mod) shows "no plan (remote pane)" for every pane on another machine. A local
pane on `main` shows "no plan for this pane" as soon as the task's worktree is pruned: 9 of 27 local git panes on
2026-12-30, all with plans from the last 7 days in their checkout. The right Plan panel (the third-party `agent-plans`
mod) reads only plan mode, `TodoWrite` and the task tools, so it never shows our `intent/`, `spec/` and `plan/` files.

## Proposed outcome

- **O1.** A focused pane on another machine shows its task in the left block, or one line that names the machine when
  it cannot be reached.
- **O2.** A pane on an unnumbered branch without a numbered worktree to follow shows the checkout's newest task of the
  last 7 days, marked `last task`.
- **O3.** The right Plan panel shows the focused pane's task: its Intent, Spec and Plan stages, then the plan's steps
  with their progress.
- **O4.** An agent's own plan (plan mode, todos, Codex) stays reachable in the right panel as it is today.

## Design

**Remote (O1).** Every `exec` in `refresh()` gets `on` (the space's machine) and a 10 s timeout. `exec` supports `on`
through herdr-core. Checked on 2026-12-30: `hc exec --on p510` finds `git`, `find`, `awk`, `plan-status` and
`plan-report`, and `plan-status` answers there. `watchFolder` is local only, so a remote pane relies on the 30 s
refresh. The plan cache key gets the machine, because both hosts use the same paths.

**Last task (O2).** Only when no numbered worktree qualifies, scan the pane's own checkout for artifact files whose
file name date is one of the last 8 calendar days, and take the newest date, then the highest issue number. The name
decides, not the modification time: a pull or a clone gives many merged plans the same fresh time. The `find` patterns
name those 8 dates, so the output stays small (#3606: a scan of every artifact leaked memory in the app).

**Right panel (O3, O4).** `plan-progress` already knows the task, so it publishes it with `setShared("plan.task", …)`,
and a patch lets `agent-plans` show it. The value holds the pane's location key and a plan in the shape that
`agent-plans` already draws. The panel uses it only while the location key equals the focused pane's. It appears as one
more entry in the panel's list, next to the agent's own plans. A task in progress is selected by default; a
`last task` only when the agent has no plan of its own. A click on another entry wins, as today.

Rejected:

- A Claude hook that writes `data/agent-plans/<terminal>.json` on every edit: it misses Codex and remote agents, runs
  on each edit, and Claude's own task list overwrites the file.
- A second Plan panel of our own: two panels with the same name.

Risks:

- `setShared` redraws every mod, and Herdr saves the value to disk. So it is set only when the value changes, and
  step texts are cut to 200 characters.
- An unreachable machine costs one failed connection per 30 s while its pane has focus. The timeout is 10 s.
- Two Herdr windows share one value; the right panel can stay on the agent's own plan in one of them until its next
  refresh (at most 30 s).
- All commands stay read-only. No code from a task branch runs: `plan-status` and `plan-report` are store copies.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 remote panes show their task | on p620, focus the p510 space: `herdr-app shot` shows stage line and steps | post-merge |
| O2 the last task shows without a worktree | `node home/development/herdr-app/mods/plan-progress/test.mjs` | pre-merge |
| O3 the right panel shows the task | on p620, open the Plan panel: `herdr-app shot` shows Intent, Spec, Plan and steps | post-merge |
| O4 the agent's own plan stays reachable | on p620, a pane with a plan-mode plan: both entries show and can be clicked | post-merge |

## Steps

1. `home/development/herdr-app/mods/plan-progress/main.js` `refresh()` (54-106) and `rows.js`: pass `on` and the
   timeout to every `exec`, put `on` in the plan cache key, skip `watch()` for a remote pane, and replace the remote
   message with `cannot reach <machine>` when `exec` rejects. Add the pure functions `recentArgs(root, now)` (the
   `find` arguments for 8 dates) and `lastTask(root, branch, scan, now)` to `rows.js`, use them when `pickTask` finds
   nothing, and show the header `last task · <slug>`. Write the tests first: remote without a task, unreachable
   machine, newest date wins over newest modification time, highest issue number breaks a tie, older than the window
   gives nothing, several stages of one task are grouped, and a real `find` run over a folder with a space in its
   name. → verify by `node home/development/herdr-app/mods/plan-progress/test.mjs` and
   `node --check home/development/herdr-app/mods/plan-progress/main.js`
   Deps: none
   Traps: never keep a `cx`; keep the `seq` guard, so a slow remote answer cannot replace a newer pane's rows; the
   date list uses the local calendar date.
   Skills: none
2. The same two files: a pure `taskPlan({ key, task, stages, status })` builds the shared value: `key`, `title` (the
   slug), `last` (true for a last task), `updated` (newest file time in ms) and `steps`. The first steps are the stages
   that `stageOf` names (approved → `completed`, any other status → `in_progress`, missing → `pending`), then the
   plan's steps (`done` → `completed`, `in-progress` → `in_progress`, else `pending`), each text cut before
   `→ verify by` and to 200 characters. `refresh()` publishes it when it differs from `shared("plan.task")`, also when
   the left rows did not change, and publishes `null` for a pane without a task. Never publish while `checking()`.
   → verify by `node home/development/herdr-app/mods/plan-progress/test.mjs`
   Deps: 1
   Traps: `shared.json` survives a restart, so a reader must compare the key; a stale `seq` never publishes.
   Skills: none
3. `home/development/herdr-app/patches/agent-plans-task.patch`, added after `agent-plans-hidden.patch` in
   `home/development/herdr-app.nix:132`: `render()` adds the shared task to `list` when its key equals the focused
   pane's location key, computed as in `plan-progress`, with the focused agent for the status pill and the label
   `Task plan` in place of the agent name. Default selection: picked entry, task in progress, the focused agent's plan,
   last task, first entry. The empty text also names `plan/` files. The managed hooks keep the unpatched package.
   → verify by building the patched mod, `node --check` on its `main.js`, and `herdr-app check` on both mods in a
   scratch `HERDR_APP_HOME`
   Deps: 2
   Traps: `herdr-app check` writes into the mod folder, so check a writable copy; do not touch the live app home.
   Skills: none
4. `docs/applications/herdr.md` (mod table, the `plan-progress` paragraphs near 603, the idle table near 715) and the
   mod's `NIXOS.md`: remote panes, `last task`, the shared value and the right panel; `NIXOS.md` still says 5 s refresh
   where the code uses 30 s. → verify by `markdownlint-cli2 docs/applications/herdr.md`
   Deps: 1, 2, 3
   Traps: never start a line with an issue number.
   Skills: none

The manager does every step in one session: each builds on the one before.

## Post-merge

1. Deploy p620 with `just p620`, then check O1, O3 and O4 with `herdr-app shot`. The media server p510 needs no deploy.
2. Deploy razer with `just deploy-via-p620 razer` once it is reachable; it was offline on 2026-12-30.

## Tests

- `node home/development/herdr-app/mods/plan-progress/test.mjs` → `ok`
- `just test-host p620` → builds
- `python3 -I scripts/check_plan_evidence.py plan/2026-12-30-4021-herdr-task-plan.md` → passes

## Rollback

Revert the PR and deploy p620. The leftover `plan.task` value in `shared.json` is ignored.

## Deviations

None yet.

## Evidence

## Review triage
