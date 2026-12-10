---
status: approved
issue: 3588
spec: spec/2026-12-10-3588-plan-progress-follow-task.md
tiers:
  1: "standard — new pure logic (worktree parse, task pick, stage, what is left, panel rows) in one file plus its fixture test"
  2: "standard — wiring in main.js: three read-only commands per tick; check is the fixture test and herdr-app check"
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

- Own task first: a local pane whose branch carries an issue number `n` shows task `n` in its own checkout, at any
  age. A remote pane keeps `no plan (remote pane)` and gets no stage line.
- Otherwise the panel follows a task: across the repository's worktrees, keep those whose branch carries a number
  `n` and, in each, its task files; take the worktree with the newest such file by modification time; none when
  that file is older than 7 days. Only the newest task is shown (owner's answer). The header row says
  `following <branch>` in the dim tone.
- Stage line: the newest `intent/`, `spec/` and `plan/` file of task `n` in the shown checkout (by modification
  time) and its frontmatter `status:`; one row `intent ✓ · spec draft · plan —` (✓ approved, `draft`, `—`
  missing). Before the plan exists, the header and this row are the whole panel.
- What is left: after the stage row, `left: <a> of <b> steps · <c> outcome(s) before merge · <d> after merge`
  from the deployed `plan-status` JSON; before merge = pre-merge outcomes with no Evidence line; after merge =
  every post-merge outcome. With no step or pre-merge outcome left: `left: nothing before merge · <d> after merge`.
  The gaps row stays.
- Refresh: the existing 5 s timer reruns the selection; `watchFolder` follows the shown checkout's `plan/`.
- Rejected: starting sessions in worktrees (memory per folder), one block per task, a pointer file, newest commit
  instead of newest file, following the pane's cwd.

Planning decisions (from the Codex plan review, r1):

- A task file is `<intent|spec|plan>/YYYY-MM-DD-<n>-<slug>.md`, the grammar of `scripts/check_plan_evidence.py:14`,
  so a branch numbered `12` never matches a December date.
- The plan picked for the stage row is the exact path passed to `plan-status` and `plan-report`, for the own
  branch too (today `main.js:36` picks by name; it now picks by modification time).
- Paths travel NUL-separated: `git worktree list --porcelain -z`, and one scan with
  `find <roots…> -maxdepth 2 -path '*/intent/*.md' -o … -printf '%T@ %p\0'`, roots passed as argv. A missing stage
  folder is not an error; the scan's exit code is ignored and its records are used (no records = no task).
- `status:` is read only inside the opening frontmatter (between the first two `---` lines).
- `main.js` only gathers command output; a pure `panelRows` in `rows.js` builds the whole panel, so routing
  (own branch, followed task, intent only, remote, `plan-status` failure) is tested with `node` before merge.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a manager pane on main shows the newest task across the worktrees, marked as followed | after the deploy on p620: with two numbered worktrees of known file times, the panel beside a pane on `main` shows `following <branch>` of the newer one | post-merge |
| O2 the stage line shows intent, spec and plan as missing, draft or approved | after the deploy: the stage line matches the three files of the followed task, one of them a draft | post-merge |
| O3 the plan's steps and outcomes show with one line of what is left | after the deploy: the left row matches `plan-status` for the followed task's plan | post-merge |
| O4 the panel catches up within about 5 s of a file change in the task's folders | after the deploy: editing an `intent/` or `spec/` file in the other worktree switches the header to its branch within 5 s | post-merge |
| O5 numbered-branch panes show their own task and remote panes keep their message | after the deploy: a pane in a numbered worktree shows its own plan while another task is newer; a razer pane still says no plan (remote pane) | post-merge |

## Steps

1. `home/development/herdr-app/mods/plan-progress/rows.js` (after `rowsOf`, line 21): add and export, with no
   `herdr` import, and add `test.mjs` beside it that imports them and checks fixtures with `node:assert`:
   - `parseWorktrees(z)`: `git worktree list --porcelain -z` output → `[{ path, branch }]` (`branch` without
     `refs/heads/`, `null` when detached).
   - `pickTask(worktrees, scan, now, own)`: `scan` is the NUL-separated `<secs> <path>` records. Task files match
     `/(intent|spec|plan)/\d{4}-\d{2}-\d{2}-<n>-[^/]*\.md$` under the worktree's path. With `own` (`{ path,
     branch, n }`) only that checkout counts and age is ignored; otherwise the newest across numbered worktrees,
     `null` past 7 days. Returns `{ path, branch, n, followed, files: { intent, spec, plan } }`, each the newest
     path for its stage or `null`.
   - `FRONT_STATUS`: an `awk` program that prints the `status:` value only inside the opening frontmatter.
   - `stageOf({ intent, spec, plan })` → `{ kind: "stage", text: "intent ✓ · spec draft · plan —", tone: "fg" }`.
   - `leftOf(status)` → `{ kind: "left", ... }` with the texts above.
   - `panelRows({ remote, task, stages, status, gaps })` → the whole panel: remote → the remote row; no task →
     `no plan for this pane`; else header (`following <branch>` dim when followed, else the plan slug or the
     branch), stage row, and when `status` exists: an error row if `rowsOf(status)` has no head row, otherwise
     `leftOf`, `rowsOf` rows without the head, and the gaps row.
   Fixtures: two numbered worktrees, the newer winning; `main` and detached ignored; `12` vs a December date;
   another issue's file ignored; 8-day-old newest → `null`; `own` wins over a newer task and ignores age; an
   intent-only task → header and stage only; remote; a `plan-status` error keeps its error row; each stage
   value; a plan with done, in-progress and left steps and pre-merge (with and without evidence) and post-merge
   outcomes; nothing left before merge. Command-level fixtures in a temp dir (`child_process`): the scan over a
   root with a space in its name and a missing `spec/` folder returns the other records; `FRONT_STATUS` on a file
   whose only `status:` follows the frontmatter prints nothing.
   → verify by `node home/development/herdr-app/mods/plan-progress/test.mjs` → exits 0.
   Deps: none
   Traps: the mod folder is copied whole into the app's home, so `herdr-app check` must still pass with
   `test.mjs` there (step 2 checks it); keep `rows.js` free of `herdr` imports so `node` can load it.
2. `home/development/herdr-app/mods/plan-progress/main.js` `refresh` (lines 26-57): gather, then call `panelRows`:
   - remote and no-folder exits as today (lines 29-30);
   - `git rev-parse --show-toplevel` and the branch, as today (line 34), giving `own` when the branch has a number;
   - `git worktree list --porcelain -z` with `READ`, `parseWorktrees`, then the `find` scan with the roots as argv
     (`own` → only its root), `pickTask(…, Date.now() / 1000, own)`;
   - for the chosen task: `awk FRONT_STATUS` on each found file; `plan-status` and, when every step is done,
     `plan-report` on `files.plan` exactly (replacing the name search at line 36);
   - `watch` and the cache keyed by the shown checkout; the `seq` guard stays.
   → verify by `node home/development/herdr-app/mods/plan-progress/test.mjs` → exits 0 and
   `herdr-app check home/development/herdr-app/mods/plan-progress` → ok.
   Deps: 1
   Traps: read-only only, every git call with `READ`; `exec` takes argv, no shell; branch code never runs: steps
   still come from the deployed `plan-status`; `herdr-app check` skips `refresh` (`checking()`, line 23), so the
   routing proof is step 1's `panelRows` fixtures.
3. `home/development/herdr-app/mods/plan-progress/NIXOS.md` (the "Finds" line, 5) and `docs/applications/herdr.md`:
   a `plan-progress` row in the Herdr app's mod table (after `reviewer`, line 405) and one paragraph after the
   table on how it picks a task; line 75 (the TUI's "the herdr-app mod's rule") states the own-branch rule in
   place, since the TUI plugin keeps it.
   → verify by `npx markdownlint-cli2 docs/applications/herdr.md home/development/herdr-app/mods/plan-progress/NIXOS.md`
   → 0 issues.
   Deps: 2
   Traps: line length 120; the nav is unchanged, so `mkdocs.yml` and `mkdocs-full.yml` stay.

## Post-merge

1. On main: `just validate`, `just test-host p620`, `just test-host razer` (built on p620). Then announce on the bus,
   `just p620`, then `just deploy-via-p620 razer`; 0 failed units.
2. Check O1-O5 on p620 with two numbered worktrees of known file times and a pane on `main`; tick them on #3588
   and close it.

## Tests

- `node home/development/herdr-app/mods/plan-progress/test.mjs` → exits 0.
- `herdr-app check home/development/herdr-app/mods/plan-progress` → ok.
- `AGENT_BUS_ANNOUNCED=1 just test-host p620` and `AGENT_BUS_ANNOUNCED=1 just test-host razer` → build.
- markdownlint on the two docs files → 0 issues.

## Rollback

Revert the merge and deploy; the mod returns to the own-branch rule.

## Deviations

- Step 2: following a task scans twice: across the numbered worktrees for files changed in the last 7 days
  (`find -mmin -10080`, so 41 worktrees of mostly merged artifacts stay cheap), then the chosen checkout in full,
  so a stage file older than 7 days still shows. `rows.js` also exports `scanArgs`, `issueOf` and `statusMap`
  (`FRONT_STATUS` prints NUL-separated pairs).

## Evidence

- 1: `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok
- 2: `herdr-app check home/development/herdr-app/mods/plan-progress` → check passed
- 2: `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok
- 3: `npx markdownlint-cli2 docs/applications/herdr.md home/development/herdr-app/mods/plan-progress/NIXOS.md` → 0 issues

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] step 2's checks cannot prove pane routing => fixed (1348cb43e)
- codex-plan r1 F2 [blocker] name-sorted plan vs newest stage; status read past frontmatter => fixed (1348cb43e)
- codex-plan r1 F3 [blocker] scan exit code and newline-separated paths are ambiguous => fixed (1348cb43e)
- codex-plan r1 F4 [blocker] O1 and O4 lack a controlled live check => fixed (1348cb43e)
- codex-plan r1 F5 matching -n- anywhere follows a December date => fixed (1348cb43e)
- codex-plan r1 F6 deploy sequence omits validate and the razer build => fixed (1348cb43e)
- codex-diff r1: 4 findings
- codex-diff r1 F1 cached rows show the wrong header between own and followed views => fixed (be1207df8)
- codex-diff r1 F2 scans match directories and FIFOs, not only regular files => fixed (be1207df8)
- codex-diff r1 F3 tab or newline in a path breaks the status map => fixed (be1207df8)
- codex-diff r1 F4 a followed task renders two header rows => fixed (be1207df8)
