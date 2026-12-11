# plan-progress

Our own mod (issue 3519), not a clone. It shows the focused pane's task plan in the sidebar.

- Picks the task (#3588): the first number in the pane's branch; on a branch without one (a manager on `main`), the
  numbered worktree whose `intent|spec|plan/YYYY-MM-DD-<n>-*.md` changed last, within 7 days, shown as
  `following <branch>`. Read-only git and `find`; the newest file per stage by modification time.
- Shows the stage line (each file's frontmatter `status:`) and, once a plan exists, what is left.
- Runs `plan-status <plan>` (deployed by `home/development/herdr-app.nix`; a store copy of
  `scripts/check_plan_evidence.py --status-json` from main, so branch code never runs) and shows the JSON.
- `rows.js` holds the pure functions (task pick, rows); `node test.mjs` checks them on fixtures.
- `watchFolder("<checkout>/plan")`, a 2.5 s focus check (#3606) (a change refreshes at once, showing that pane's last
  rows or none) and a 5 s refresh keep it current (#3593).
