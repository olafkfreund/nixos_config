# plan-progress

Our own mod (issue 3519), not a clone. It shows the focused pane's task plan in the sidebar.

- Finds `plan/*-<n>-*.md` from the first number in the pane's branch, newest by name, with read-only git.
- Runs `plan-status <plan>` (deployed by `home/development/herdr-app.nix`; a store copy of
  `scripts/check_plan_evidence.py --status-json` from main, so branch code never runs) and shows the JSON.
- `rows.js` holds the pure status-to-rows function; it can be run with `node` on fixtures.
- `watchFolder("<top>/plan")` plus a 5 s timer refresh it.
