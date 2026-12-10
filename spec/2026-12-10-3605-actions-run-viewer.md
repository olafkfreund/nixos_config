---
status: approved
issue: 3605
intent: intent/2026-12-10-3605-actions-run-viewer.md
---

# Spec: open a GitHub Actions run in an in-app viewer

## Design

The Actions mod (`home/development/herdr-app/mods/actions/`, #3601, with the hidden-panel polling fix of #3604)
gains a run dialog modelled on the `issues` mod's viewer (`~/.config/herdr-app/mods/issues/viewer.js`). This branch
builds on main after #3604 merges.

Both open questions take the intent's recommendation: the panel's `log` link and its log dialog go away, and the
viewer shows each failed job's log tail. The full log is one click away through Open on GitHub.

### Opening (O1)

- `main.js`: a click on a run row calls `openOverlay({ mod: "actions", kind: "dialog", width: 0.86, height: 0.9,
  props: { run: { id, repo, root, url, title } } })`, the same overlay shape the issues mod uses. It no longer calls
  `cx.open_url`.
- `init()` checks `props()?.run` first. If it is set, the instance is the dialog: `this.viewer = new RunViewer(...)`.
  The panel's timer, maps and `gh` reads do not start in the dialog instance.
- The `log` link, `openLog()` and the `props().log` dialog are removed.

### The viewer (O2, O4, O5): new `actions/viewer.js`

`class RunViewer`, constructed with `({ id, repo, root, url, title }, overlay, cx)`, as `Viewer` is in the issues mod.

- **Load.** `load(cx)` runs:

  ```bash
  gh run view <id> --repo <repo> --json databaseId,workflowName,displayTitle,headBranch,event,status,conclusion,createdAt,startedAt,updatedAt,url,jobs
  ```

  The `cwd` is `root`. The answer is kept in `this.run`. A failure goes to `this.error`, which shows in the bar as
  the issues viewer shows its error.
- **Header**, laid out like the issues viewer:
  - the bar: the repository, a spinner while loading, then the Refresh, Copy, Open on GitHub and close (✕) buttons;
  - the run title, large, with `#<run number>`;
  - a state pill (queued, running, success, failure, cancelled), coloured as the issues viewer colours its states;
  - one line with the workflow, branch, event, start time and duration.
- **Body.** One block per job: its mark (`markOf`), name and duration, then one line per step with its mark, number
  and name.
- **Failed jobs (O4).** Under a failed job (conclusion `failure`, `timed_out` or `startup_failure`), the last 40
  lines of its failed steps' log show in a monospace block. They come from
  `gh run view --job <jobId> --log-failed --repo <repo>` through the existing `logTail`. Each job's log is fetched
  once, after that job has finished, and is cached by job id. A job can fail while the run still runs, so the tail
  can appear before the run ends. If the command fails, or prints nothing, a dim line says so.
- **Buttons (O5).**
  - **Refresh** calls `load(cx)`.
  - **Copy** writes the run URL with `cx.write_to_clipboard` and shows a "Copied" notice, as the issues mod's copy
    menu does.
  - **Open on GitHub** calls `cx.open_url(url)`, which the panel already uses.
  - **✕** calls `closeOverlay(overlay)`.

  The viewer imports nothing from the issues mod. That mod is upstream and can change, so the few button styles are
  copied, not shared.

### Live updates (O3)

- The dialog instance starts its own `cx.timer.every(1000, ...)`.
- While the run's status is queued or in progress (`active()` in `rows.js`), the timer calls `load` once 10 s have
  passed since the last load ended (`intervalOf({ anyActive: true })`). It skips while a load is still running.
- Once the run has finished, the timer does nothing. A finished run costs no further `gh` calls until Refresh is
  pressed.
- The timer belongs to the dialog's view. Closing the overlay drops the view and its timer with it. Step tests check
  that `gh` calls stop after the dialog closes. If they don't, the tick also checks a `closed` flag set by the close
  button, and the plan records that as a deviation.

### Pure logic in `rows.js`, with fixture tests in `test.mjs`

- `runHeader(run, now)` returns `{ title, number, state, tone, meta }`.
  - `state` and `tone` come from `status` and `conclusion`.
  - `meta` is "workflow · branch · event · started X ago · took Y".
- `jobBlocks(jobs, now)` returns `[{ id, mark, name, took, failed, steps: [{ mark, text }] }]`.
- `durationOf(startIso, endIso, now)` returns "1m 12s" style text; with no end it counts to `now`.

`markOf`, `active`, `intervalOf` and `logTail` are reused.

### Other files

- `NIXOS.md` (the mod's notes) describes the dialog, and that the log link moved into it.
- In `docs/applications/herdr.md`, the "#### Actions panel" paragraph says a click opens the run dialog.
- No Nix changes are needed: `herdr-app-sync` already ships every file in the mod folder to all three hosts.

## Alternatives rejected

- **Reuse the issues mod's `Viewer` class.** It is built around issues: comments, labels, assignees and a composer.
  It is also an upstream mod, and importing across mods ties ours to its internals.
- **Embed the GitHub web page.** herdr-app mods have no web view, and the page needs a browser login.
- **A whole-log view.** Logs run to megabytes and the panel already reads only failed steps. The owner took the
  recommendation: the tail only, plus Open on GitHub.
- **`gh run watch`.** It streams to a terminal and blocks. Polling `gh run view --json` every 10 s fits the mod
  runtime and the panel's existing cadence.
- **Rerun, cancel or approve buttons.** The intent rules these out: the viewer is read-only.

## Risks

- **Timer lifetime.** If herdr-app keeps an overlay view's timer after `closeOverlay`, a closed dialog keeps polling.
  This is mitigated by the `closed` flag fallback above and checked in the tests. It affects every host.
- **Load from the dialog.** Each open dialog makes 1 `gh` call per 10 s for a running run, plus 1 per failed job,
  once. That is in the same range as the panel itself (two list calls per 10 s while a run is going). There is
  normally one dialog at a time.
- **Rate limits.** Large runs with many jobs make large JSON, but it is still 1 call. GitHub's 5000 requests per hour
  are not near.
- **Remote panes.** The panel already shows "remote" and lists no runs there, so the dialog cannot be opened for a
  remote machine. No change.
- **p510.** The mod appears only after herdr-app's first launch there, when `herdr-app-sync` installs the mods. The
  deploy waits for the owner's go.

## Verification

- **O1:** a `node` fixture test in `test.mjs`: the run row's click builds the `openOverlay` call with
  `props.run.id`. Manual check: a click on a run in the panel opens the dialog on p620, and no browser tab opens.
- **O2:** `test.mjs` fixtures:
  - `runHeader` on a successful, a failed and a running run;
  - `jobBlocks` on a captured `gh run view --json jobs` answer, giving the expected marks, step lines and durations.

  `herdr-app check` passes on the mod folder. Manual: a herdr-app screenshot of the dialog on a finished run of this
  repo.
- **O3:** manual check on p620 during a CI run. The dialog's step marks move without Refresh, and once it is
  closed, `pgrep -fa 'gh run view'` shows no new calls for 60 s.
- **O4:** a `test.mjs` fixture: `jobBlocks` marks the failed job, and the viewer asks for its log only once.
  Manual: open a known failed run, and the tail matches `gh run view --job <id> --log-failed | tail -40`.
- **O5:** manual check of each button: Refresh reloads; Copy puts the run URL on the clipboard (`wl-paste`); Open on
  GitHub opens the browser; ✕ closes the dialog.
- **O6:** `nix build` of the p620, razer and p510 toplevels, and the deploy. On each host, the mod folder in
  `~/.config/herdr-app/mods/actions/` contains `viewer.js`. On p510 this needs herdr-app to have been launched once,
  and the build and deploy wait for the owner's go.
