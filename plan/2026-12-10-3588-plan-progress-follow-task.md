---
status: draft
issue: 3588
spec: spec/2026-12-10-3588-plan-progress-follow-task.md
tiers:
  1: "standard — new pure logic (task pick, stage, what is left) in one file; check is a node fixture test"
  2: "standard — wiring in main.js: two read-only commands per tick; check is the fixture test and herdr-app check"
  3: "light — documentation in two files; check is markdownlint"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review by a provider other than the implementer"
files:
  - home/development/herdr-app/mods/plan-progress/rows.js
  - home/development/herdr-app/mods/plan-progress/main.js
  - home/development/herdr-app/mods/plan-progress/test.mjs
  - home/development/herdr-app/mods/plan-progress/NIXOS.md
  - docs/applications/herdr.md
  - plan/2026-12-10-3588-plan-progress-follow-task.md
dependencies: []
---

# Plan: the Herdr app's plan panel follows the task the agents are working on

Approved decisions, carried from the spec:

- Own task first: a local pane whose branch carries an issue number `n` shows task `n` in its own checkout, as today.
  A remote pane keeps `no plan (remote pane)` and gets no stage line.
- Otherwise the panel follows a task: from the pane's folder, `git worktree list --porcelain` (existing `READ` flags)
  and one `sh -c` printing `stat -c '%Y %n'` for `intent/*.md`, `spec/*.md` and `plan/*.md` in each worktree. Keep
  worktrees whose branch carries a number `n` and, in each, files named `*-<n>-*.md`; take the worktree with the
  newest such file; none when that file is older than 7 days. Only the newest task is shown (owner's answer). The
  header row says `following <branch>` in the dim tone.
- Stage line: the newest `intent/`, `spec/` and `plan/` file named `*-<n>-*.md` in the shown checkout and its
  frontmatter `status:`; one row `intent ✓ · spec draft · plan —` (✓ approved, `draft`, `—` missing). Before the plan
  exists, the header and this row are the whole panel.
- What is left: after the header, `left: <a> of <b> steps · <c> outcome(s) before merge · <d> after merge` from the
  deployed `plan-status` JSON; before merge = pre-merge outcomes with no Evidence line; after merge = every post-merge
  outcome. With no step or pre-merge outcome left: `left: nothing before merge · <d> after merge`. The gaps row stays.
- Refresh: the existing 5 s timer reruns the selection; `watchFolder` follows the shown checkout's `plan/`.
- Rejected: starting sessions in worktrees (memory per folder), one block per task, a pointer file, newest commit
  instead of newest file, following the pane's cwd.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a manager pane on main shows the newest task across the worktrees, marked as followed | after the deploy on p620: the panel beside this manager pane on `main` shows `following feat/3588-plan-progress-follow-task` | post-merge |
| O2 the stage line shows intent, spec and plan as missing, draft or approved | after the deploy: the stage line matches the three files of a task in flight | post-merge |
| O3 the plan's steps and outcomes show with one line of what is left | after the deploy: the left row matches `plan-status` for that task's plan | post-merge |
| O4 the panel catches up within about 5 s of a file change in the task's folders | after the deploy: an edit to the followed task's plan shows within 5 s | post-merge |
| O5 numbered-branch panes show their own task and remote panes keep their message | after the deploy: a pane in a numbered worktree shows its own plan; a razer pane still says no plan (remote pane) | post-merge |

## Steps

1. `home/development/herdr-app/mods/plan-progress/rows.js` (after `rowsOf`, line 21): add and export three pure
   functions, and add `test.mjs` beside it that imports them and checks fixtures with `node:assert`:
   - `pickTask(porcelain, statLines, now)` → `{ path, branch, n }` or `null`. Parses `worktree <path>` and
     `branch refs/heads/<name>` blocks; skips detached and number-less branches; a stat line is `<secs> <path>`, kept
     when the path is under that worktree's `intent|spec|plan/` and its name matches `-<n>-`; newest wins; `null`
     when `now - newest > 7 * 86400`.
   - `stageOf({ intent, spec, plan })` (each `"approved"`, `"draft"` or `null`) → one row
     `{ kind: "stage", text: "intent ✓ · spec draft · plan —", tone: "fg" }`.
   - `leftOf(status)` (the parsed `plan-status` JSON) → one row `{ kind: "left", ... }` with the texts above.
   Fixtures: two worktrees with the newer one winning; `main` and detached ignored; another issue's file in a
   worktree ignored; 8-day-old newest → `null`; each stage value; a plan with done, in-progress and left steps and
   pre-merge (with and without evidence) and post-merge outcomes; a plan with nothing left before merge.
   → verify by `node home/development/herdr-app/mods/plan-progress/test.mjs` → exits 0.
   Deps: none
   Traps: the mod folder is copied whole into the app's home: `herdr-app check` must still pass with `test.mjs`
   there (step 2 checks it); keep `rows.js` free of `herdr` imports so `node` can load it.
2. `home/development/herdr-app/mods/plan-progress/main.js` `refresh` (lines 26-57):
   - keep `location()` and the remote and no-folder exits (lines 29-30);
   - own task when the branch has a number (lines 34-36, unchanged search);
   - otherwise run `git worktree list --porcelain` with `READ`, then
     `sh -c 'for d; do stat -c "%Y %n" "$d"/intent/*.md "$d"/spec/*.md "$d"/plan/*.md; done 2>/dev/null' sh <paths>`,
     and `pickTask(..., Date.now() / 1000)`; `null` → `NO_PLAN`;
   - for the chosen checkout and `n`: one `sh -c` printing, for each of `intent`, `spec`, `plan`, the newest
     `*-<n>-*.md` and its `status:` value (`sed -n 's/^status: *//p'` on the frontmatter's first match);
   - rows: header (`following <branch>` when followed, dim), `stageOf`, then when a plan exists `leftOf` and the
     existing `rowsOf` rows minus its head row, and the existing gaps row; `watch` and the cache keyed by the shown
     checkout instead of the pane's toplevel.
   → verify by `node home/development/herdr-app/mods/plan-progress/test.mjs` → exits 0 and
   `herdr-app check home/development/herdr-app/mods/plan-progress` → ok.
   Deps: 1
   Traps: read-only only, no git command without `READ`; `exec` takes argv, the shell only where globs are needed;
   branch code never runs: steps still come from the deployed `plan-status`; `seq` guard stays so a slow tick never
   overwrites a newer one.
3. `home/development/herdr-app/mods/plan-progress/NIXOS.md` (the "Finds" line) and `docs/applications/herdr.md`: a
   `plan-progress` row in the Herdr app's mod table (after `reviewer`, line 405) and one paragraph after the table on
   how it picks a task; line 75 (the TUI's "the herdr-app mod's rule") becomes the own-branch rule stated in place,
   since the TUI plugin keeps it.
   → verify by `npx markdownlint-cli2 docs/applications/herdr.md home/development/herdr-app/mods/plan-progress/NIXOS.md`
   → 0 issues.
   Deps: 2
   Traps: line length 120; the nav is unchanged, so `mkdocs.yml` and `mkdocs-full.yml` stay.

## Post-merge

1. Announce on the bus; `just p620`, then `just deploy-via-p620 razer`; 0 failed units.
2. Check O1-O5 on p620 with this task's own worktree and a manager pane on `main`; tick them on #3588 and close it.

## Tests

- `node home/development/herdr-app/mods/plan-progress/test.mjs` → exits 0.
- `herdr-app check home/development/herdr-app/mods/plan-progress` → ok.
- `AGENT_BUS_ANNOUNCED=1 just test-host p620` → builds.
- markdownlint on the two docs files → 0 issues.

## Rollback

Revert the merge and deploy; the mod returns to the own-branch rule.

## Deviations

None yet.

## Evidence

## Review triage
