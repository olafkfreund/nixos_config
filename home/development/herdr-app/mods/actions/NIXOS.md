# actions

Our own mod (issue 3601), not a clone. It shows GitHub Actions workflow runs for the focused pane's repository in the
sidebar.

- Finds the repository like `plan-progress`: the focused pane's folder, read-only git (`rev-parse --show-toplevel`,
  `branch --show-current`, `remote get-url origin`). A remote pane, a folder outside git, or an origin not on
  `github.com` shows one line saying so.
- Reads through `gh` only, never writes: `gh run list` for the branch (5 runs) and for the repository (10 runs), and
  `gh run view <id> --json jobs` for at most 3 queued or running runs. **This branch** lists the branch's runs;
  **Recent** lists the other branches' runs. A detached HEAD shows only Recent.
- A row: `●` running, `◌` queued, `✓` passed, `✗` failed, `⊘` cancelled, `·` skipped; workflow, title, branch (Recent)
  and age. A running run lists its jobs with `steps n/m`.
- A click on a run opens it in a dialog (`viewer.js`, #3605), laid out like the issues viewer: the run's title,
  state, workflow, branch, event and times, its jobs with their steps, and under each failed job the last 40 lines of
  `gh run view --job <id> --log-failed` (fetched once per job). Refresh, Copy (the run URL), Open on GitHub and ✕.
  The dialog reads `gh run view <id> --json ...` every 10 s while the run is queued or running, and not at all once
  it has finished or the dialog is closed. The old `log` link is gone; the dialog shows the log tail.
- Polling, while the panel shows: the focus is checked every 2.5 s (#3606) and the branch every 5 s; either changing
  refreshes at once. Otherwise every 10 s while a run is queued or running, 60 s when none is. Hidden (or not found),
  only a 300 s refresh runs, for notifications; opening the panel refreshes at once.
- A run on the focused branch that goes from queued or running to finished sends a notification: `✓ <workflow>
  passed` or `✗ <workflow> failed`. A run seen for the first time never notifies.
- `rows.js` holds the pure functions; `node test.mjs` checks them on fixtures.
