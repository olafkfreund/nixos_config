# plan-progress

Our own mod (issue 3519), not a clone. It shows the focused pane's task plan in the sidebar.

- Picks the task (#3588): the first number in the pane's branch; on a branch without one (a manager on `main`), the
  numbered worktree whose `intent|spec|plan/YYYY-MM-DD-<n>-*.md` changed last, within 7 days, shown as
  `following <branch>`. Read-only git and `find`; the newest file per stage by modification time.
- Without either it shows the checkout's newest task as `last task` (#4021): file name date within the last 7 calendar
  days, then the highest issue number.
- A remote pane's commands run on its machine (#4021); a rejected one shows as `<machine>: <error>`.
- Publishes the task in `shared("plan.task")`, `<machine>|<folder>` → plan, the 8 newest. The patched `agent-plans` mod
  shows it in the right Plan panel (`patches/agent-plans-task.patch`, which computes the same key) (#4021).
- Shows the stage line (each file's frontmatter `status:`) and, once a plan exists, what is left.
- Runs `plan-status <plan>` (deployed by `home/development/herdr-app.nix`; a store copy of
  `scripts/check_plan_evidence.py --status-json` from main, so branch code never runs) and shows the JSON.
- `rows.js` holds the pure functions (task pick, rows, shared entry); `node test.mjs` checks them and runs
  `refresh()` with the app's modules stubbed.
- `watchFolder("<checkout>/plan")`, a 2.5 s focus check (#3606) (a change refreshes at once, showing that pane's last
  rows or none) and a 30 s refresh keep it current (#3593, #3646). A remote pane has no watch.
