---
status: approved
issue: 3588
intent: intent/2026-12-10-3588-plan-progress-follow-task.md
---

# Spec: the Herdr app's plan panel follows the task the agents are working on

## Design

The owner approved the intent without choosing on its open questions, so the recommended answers hold: the panel
shows only the newest task, and a task untouched for 7 days does not count.

All changes are in the `plan-progress` mod (`home/development/herdr-app/mods/plan-progress/`): `main.js` does the
I/O, `rows.js` gets the new pure functions so they can be run with `node` on fixtures, as today.

1. **Own task first (O5).** As today: the focused pane's toplevel and branch; when the branch has an issue number
   `n`, the task is `n` in that checkout. Remote panes keep `no plan (remote pane)`: their files are on another
   machine, so they get no stage line (the intent's O5 wording "gain the stage line" holds for local panes only).
2. **Following a task (O1).** When the branch has no number, the mod runs, from the pane's folder:
   - `git worktree list --porcelain` (with the existing `READ` flags) for each worktree's path and branch;
   - one `sh -c` that prints `stat -c '%Y %n'` for `intent/*.md`, `spec/*.md` and `plan/*.md` in each worktree.

   A pure `pickTask(porcelain, statLines, now)` in `rows.js` keeps the worktrees whose branch carries a number `n`,
   keeps each one's files named `*-<n>-*.md`, and returns the worktree with the newest such file, or none when that
   file is older than 7 days. The main checkout is on `main`, so its many merged artifacts never count. The header
   row says `following <branch>` in the dim tone, so the owner sees it is not the pane's own branch.
3. **Stage line (O2).** For the chosen checkout and `n`, the newest `intent/`, `spec/` and `plan/` file named
   `*-<n>-*.md`, and the `status:` value from each file's frontmatter (one `sh -c` with `sed`). A pure `stageOf`
   turns them into one row: `intent ✓ · spec draft · plan —`, where ✓ is approved, `draft` is draft and `—` is
   missing. Before the plan exists, this row and the header are the whole panel.
4. **What is left (O3).** When the plan exists, the step and outcome rows come from the deployed `plan-status` as
   today, and a pure `leftOf(status)` adds one row after the header: `left: 2 of 5 steps · 1 outcome before merge ·
   3 after merge`. An outcome before merge is a pre-merge outcome with no Evidence line; after merge counts every
   post-merge outcome, as the panel already shows them. With nothing left before merge it says `left: nothing before
   merge · 3 after merge`. The existing gaps row (`plan-report`) stays.
5. **Refresh (O4).** The 5 s timer already refreshes; the selection runs on each tick, so a newer task takes over
   within one tick. `watchFolder` keeps watching the shown checkout's `plan/` and moves when the checkout changes,
   as it does today for the own branch.

`NIXOS.md` in the mod and `docs/applications/herdr.md` (the Herdr app's mod table gets a `plan-progress` row; the
TUI section's line "the herdr-app mod's rule" is reworded, since the TUI plugin keeps the own-branch rule) say how
the panel picks a task.

## Alternatives rejected

- **Start each session in its worktree.** Claude Code keeps memory per folder; the session loses this repository's
  notes, and the graphify hooks have no graph.
- **One block per active task.** The owner took the recommended answer: newest only.
- **The manager writes a pointer file naming its task.** A write on every task start, state to clean up, and it
  only works for agents that remember to write it.
- **Newest commit instead of newest file.** Evidence and drafts are edited before they are committed; the panel
  would lag the agent.
- **Follow the agent's working folder.** Herdr reports the pane's cwd, which stays where the agent started.

## Risks

- **Wrong task with parallel work.** Two tasks in flight in the same repository: the panel shows whichever file
  changed last, which may not be the focused agent's. The `following <branch>` header makes that visible.
- **Merging main into a task branch** rewrites only the files main changed; a task's own artifacts keep their
  times unless main touched them.
- **Cost.** Two extra commands per 5 s tick per focused pane, over about ten worktrees on p620; no git lock.
- **Every repository.** A pane on `main` in any repository with numbered worktrees starts following one. That is
  the goal; a repository without worktrees still shows `no plan for this pane`.
- Hosts: p620 and razer by Home Manager. p510 is untouched.

## Verification

- O1: `node` on `rows.js` fixtures: `pickTask` picks the worktree with the newest `*-<n>-*.md` file, ignores
  `main` and detached worktrees and files of other issues, and returns none past 7 days. After the deploy, on
  p620: the panel beside this manager pane on `main` shows `following feat/3588-…`.
- O2: fixtures for `stageOf` (each of approved, draft, missing). After the deploy: the panel's stage line matches
  this task's three files.
- O3: fixtures for `leftOf` on a `plan-status` JSON with done, in-progress and left steps and both outcome kinds.
  After the deploy: the left row matches `plan-status plan/<slug>.md` for this task.
- O4: after the deploy, adding an Evidence line to this task's plan in its worktree changes the panel within 5 s.
- O5: fixtures show the own-branch path unchanged; after the deploy, a pane in a numbered worktree shows its own
  plan, and a razer pane on p620's app still says `no plan (remote pane)`.
- Every step: `herdr-app check home/development/herdr-app/mods/plan-progress` → ok; `markdownlint` on the docs.
