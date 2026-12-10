---
status: approved
issue: 3605
author: olafkfreund
---

# Intent: open a GitHub Actions run in an in-app viewer

## Problem

The herdr-app Actions panel (#3601) lists workflow runs, but a click on a run opens it in the browser. Following a
run's jobs, steps and logs means leaving Herdr. The `issues` mod already shows its items in a large in-app dialog
(header with the repository, the title and state; Refresh, Copy, Open on GitHub and close buttons), and the owner
wants runs to work the same way, so everything stays in one place.

## Proposed outcome

- **O1.** A click on a run in the Actions panel opens an in-app dialog for that run instead of the browser.
- **O2.** The dialog shows the run's workflow, title, branch, event, status, conclusion and times, and its jobs with
  their steps and each step's state.
- **O3.** While the run is queued or running, the dialog updates by itself until the run ends.
- **O4.** A failed job's log tail shows inside the dialog.
- **O5.** The dialog has Refresh, Copy (the run URL), Open on GitHub and close buttons, in the issues viewer's layout.
- **O6.** It works on p620, razer and p510.

## Affected users and systems

- The owner, on p620, razer and p510.
- `home/development/herdr-app/mods/actions/` (the panel's click and a new viewer); the `log` link may fold into the
  viewer.

## Constraints

- Read-only through `gh`: no re-run, cancel or approve buttons.
- Light polling: the dialog polls only while it is open and the run is not finished.
- The mod runtime has no Node APIs; pure logic stays in `rows.js` with Node fixture tests.
- p510 is built and deployed only with the owner's go.
- Codex and agy take part, as for #3601.

## Open questions

- Should the panel's `log` link stay, or move into the viewer only? Recommendation: move it into the viewer.
- A whole-log view as well as the failed-step tail? Recommendation: failed-step tail only, plus Open on GitHub.
