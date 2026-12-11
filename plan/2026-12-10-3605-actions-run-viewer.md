---
status: approved
issue: 3605
spec: spec/2026-12-10-3605-actions-run-viewer.md
coders:
  1: codex   # another provider named: the intent says Codex and agy take part; small pure logic with fixtures
  2: agy     # another provider named (same constraint); runs after step 1, its Deps
tiers:
  1: "standard — new pure logic in rows.js (runHeader, jobBlocks, durationOf) with Node fixtures in test.mjs"
  2: "standard — a new view class (viewer.js), about 150 lines; check is herdr-app check"
  3: "standard — wiring in main.js (click, dialog init, log link removed) plus NIXOS.md and herdr.md; herdr-app check"
  4: "light — a live trial on p620: copy the mod into ~/.config/herdr-app, restart the app, run the manual checks"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "agy (plan) — the intent asks for Codex and agy on this task"
  - "claude (diff) — agent-team diff review of the Codex and agy steps (1, 2) by a fresh Claude"
  - "codex (diff) — diff review of the manager's step 3, a provider other than Claude"
files:
  - home/development/herdr-app/mods/actions/rows.js
  - home/development/herdr-app/mods/actions/test.mjs
  - home/development/herdr-app/mods/actions/viewer.js
  - home/development/herdr-app/mods/actions/main.js
  - home/development/herdr-app/mods/actions/NIXOS.md
  - docs/applications/herdr.md
  - plan/2026-12-10-3605-actions-run-viewer.md
dependencies: []
---

# Plan: open a GitHub Actions run in an in-app viewer

Approved decisions, carried from the spec:

- **D1.** A click on a run row in the Actions panel calls `openOverlay(dialogOf(row, view))` instead of
  `cx.open_url`. `dialogOf` (pure, in `rows.js`) returns
  `{ mod: "actions", kind: "dialog", width: 0.86, height: 0.9, props: { run: { id, repo, root, url, title } } }`, where
  `title` is the run's full `displayTitle`. Run rows gain a `title` field for this; their `text` stays clipped.
  `init()` checks `props()?.run` first and builds the dialog
  (`this.viewer = new RunViewer(props().run, props().overlay, cx)`): no panel timer, maps or panel `gh` reads in that
  instance.
- **D2.** The panel's `log` link, `openLog()` and the `props().log` dialog are removed. The viewer replaces them.
- **D3.** `actions/viewer.js` (new), `class RunViewer`, in the shape of the issues mod's `Viewer`
  (`~/.config/herdr-app/mods/issues/viewer.js`, `render()` at about line 428):
  - The constructor shows `title` from props with "Loading run…" until the first answer.
  - `load(cx)` runs `gh run view <id> --repo <repo> --json
    databaseId,number,workflowName,displayTitle,headBranch,event,status,conclusion,createdAt,startedAt,updatedAt,url,jobs`
    with `cwd: root`. The answer goes to `this.run`; a failure goes to `this.error` and shows in the bar in
    `t.ansi1`. Refresh stays available after an error,
    including a failed first load.
  - A bar: the repository in `t.muted`, a spinner (`mods/workspace-chrome/spinner.svg`, as the issues viewer uses it)
    while loading, then the buttons **Refresh**, **Copy**, **Open on GitHub** and **✕**. They are text buttons in the
    issues viewer's `button()` style (h 32, px 12, rounded 6, `t.raised` with a `t.border` border, `t.hover` on
    hover), copied, not imported. Nothing is imported from the issues mod.
  - The title at text size 30 with `#<number>` in `t.muted`. A state pill: green `#238636` for success, red
    `t.ansi1` for failure, purple `#8957e5` for running or queued, grey `#6e7681` for cancelled, skipped or other. Then
    one meta line: workflow · branch · event · started X ago · took Y.
  - The body, scrollable: one block per job (mark, name, duration), then one line per step (mark, number, name).
  - Under a failed job (conclusion `failure`, `timed_out` or `startup_failure`) that has completed, the last 40 lines
    of `gh run view --job <jobId> --log-failed --repo <repo>` go through `logTail`, in a monospace block. After each
    load, `logsToFetch(blocks, asked)` names the job ids to fetch. `asked` is the set of ids already requested,
    including those still in flight, so each job's log is requested once. When the command fails or prints nothing,
    a dim line says so.
  - **Refresh** calls `load(cx)`. **Copy** calls `cx.write_to_clipboard(url)` and
    `notify({ title: "Copied", body: url, level: "success", timeout: 2500 })`. **Open on GitHub** calls
    `cx.open_url(url)`. **✕** calls `closeOverlay(overlay)`.
- **D4.** Live updates: the dialog has its own `cx.timer.every(1000, …)`. Each tick calls `load` only when
  `shouldPoll({ run, loading, closed, lastEnd, now })` is true. It is false when:
  - `run` is null: the first load has not answered or has failed, and only Refresh retries;
  - a load is in flight;
  - `closed` is set;
  - the run has finished.

  Otherwise it is true once `intervalOf({ anyActive: true })` (10 s) has passed since `lastEnd`. **✕** sets
  `this.closed = true` before `closeOverlay`, so a timer that outlives the overlay makes no calls.
- **D5.** Pure helpers in `rows.js`, tested in `test.mjs`:
  - `durationOf(startIso, endIso, now)` → `"45s"`, `"1m 12s"` or `"1h 3m"`. With no end it counts to `now`; with no
    start it returns `""`.
  - `runHeader(run, now)` → `{ title, number, state, tone, meta }`. `state` and `tone`:
    - `queued` (any queued status) and `running` → `live`;
    - `success` → `ok`;
    - `failure` (conclusion `failure`, `timed_out` or `startup_failure`) → `bad`;
    - `cancelled` and `skipped` → `dim`;
    - any other conclusion (`neutral`, `stale`, `action_required`, or none) → that conclusion, or `completed`, as
      the label, with `dim`.

    `meta` is as in D3.
  - `jobBlocks(jobs, now)` → `[{ id, mark, name, took, failed, done, steps: [{ mark, text }] }]`. `id` is the job's
    `databaseId`. `failed` is set for a failing conclusion. `done` means `status === "completed"`. A step's text is
    `<number>. <name>`.
  - `dialogOf(row, view)` → the overlay object in D1, from `row.id`, `row.url` and `row.title`, and
    `view.repo` and `view.root`.
  - `logsToFetch(blocks, asked)` → the ids of blocks that are `failed`, `done` and not in `asked`.
  - `shouldPoll({ run, loading, closed, lastEnd, now })` → boolean, per D4. It never throws on a null `run`.
  - `markOf`, `active`, `intervalOf` and `logTail` are reused as they are.
- **D6.** Read-only. Remote panes keep the panel's `no runs (remote pane)`. No Nix change: `herdr-app-sync` ships the
  whole mod folder. p510 is deployed only with the owner's go.

## Done when

| Outcome | Proven by | When |
| --- | --- | --- |
| O1 a click on a run in the Actions panel opens an in-app dialog for that run instead of the browser | test.mjs dialogOf; step 4 trial | pre-merge |
| O2 the dialog shows the run's details and its jobs with their steps and each step's state | test.mjs runHeader and jobBlocks; step 4 shot | pre-merge |
| O3 while the run is queued or running, the dialog updates by itself until the run ends | test.mjs shouldPoll; step 4 gh trace | pre-merge |
| O4 a failed job's log tail shows inside the dialog | test.mjs logsToFetch; step 4 on a known failed run | pre-merge |
| O5 the dialog has Refresh, Copy, Open on GitHub and close buttons in the issues viewer's layout | step 4 button checks | pre-merge |
| O6 it works on p620, razer and p510 | per host: build, deploy, viewer.js in its synced mod folder | post-merge |

## Steps

1. `home/development/herdr-app/mods/actions/rows.js` and `test.mjs`: add `durationOf`, `runHeader`, `jobBlocks`,
   `dialogOf`, `logsToFetch` and `shouldPoll` per D5, with no herdr or Node imports in `rows.js`. Add `title` (the
   full `displayTitle`) to `runRows`' run rows, and update the existing row assertions in `test.mjs` to match. Add
   fixtures to `test.mjs`:
   - `durationOf`: 45 s, 72 s, 63 min, no end, no start;
   - `runHeader` on success, failure, in progress, queued, cancelled and neutral runs;
   - `jobBlocks` on a captured `gh run view --json jobs` shape: two jobs, one failed with a failed step, one
     running, with step marks and texts;
   - `dialogOf`: `props.run.id` and an untruncated 80-character title;
   - `logsToFetch`: repeated calls with the returned ids added to `asked` return each failed and done job once, and
     never a running or successful one;
   - `shouldPoll`: a null run, loading, closed, finished, active at 9 s and at 10 s.

   `test.mjs` still prints `ok`.
   - Verify: `node home/development/herdr-app/mods/actions/test.mjs` → ok.
   Deps: none
   Traps: the mod runtime has no Node APIs, so `rows.js` stays pure. Keep the existing exports unchanged; `main.js`
   uses them.
2. `home/development/herdr-app/mods/actions/viewer.js` (new): `export class RunViewer` per D3 and D4. Its constructor
   is `({ id, repo, root, url, title }, overlay, cx)`. It has `load(cx)`, `loadLogs(cx)` (D3's per-job cache) and
   `render(cx)`. It imports only `gpui-kit`, `gpui-base`, `herdr` and `./rows.js`. Until the first load answers, it
   shows `title` from props with "Loading run…".
   - Verify: `herdr-app check home/development/herdr-app/mods/actions` → check passed; `node .../test.mjs` → ok.
     `main.js` does not import `viewer.js` until step 3, so its runtime behaviour is checked in step 4. Its decisions
     (poll, log once) are the `rows.js` helpers that step 1 tests.
   Deps: 1
   Traps:
   - Every element in a list needs a unique `.id(...)`, so prefix ids with the job and step ids.
   - `exec` takes `{ cwd: root }`.
   - The timer and the log fetches go through `shouldPoll` and `logsToFetch` only, with no inline copies of them.
3. `home/development/herdr-app/mods/actions/main.js`, `NIXOS.md` and `docs/applications/herdr.md`:
   - `main.js`: import `RunViewer`. In `init`, `if (props()?.run) { this.viewer = new RunViewer(props().run,
     props().overlay, cx); return; }` replaces the `props()?.log` early return. `render()` becomes `render(cx)` (as
     in the issues mod's `main.js`) and returns `this.viewer.render(cx)` when the viewer is set. The run row's
     click opens the overlay per D1, with `repo` and `root`
     from the shown `view`. Remove `openLog`, the `log` link, the log-dialog render branch, and the now-unused
     `logTail` import.
   - `NIXOS.md`: describe the dialog, its polling (10 s while the run is active, none after) and the removed log link.
   - `docs/applications/herdr.md`, the "#### Actions panel" paragraph: a click opens the run in an in-app dialog
     with jobs, steps and failed-log tails, with Open on GitHub for the full page.
   - Verify: `herdr-app check home/development/herdr-app/mods/actions` → check passed; `node .../test.mjs` → ok;
     `npx -y markdownlint-cli2 docs/applications/herdr.md home/development/herdr-app/mods/actions/NIXOS.md` → 0 errors.
   Deps: 2
   Traps:
   - The bus guard matches prose, so write commit bodies through a file.
   - `cx` in `on_click` is the click's own `(_e, cx)`.
4. Live trial on p620, in an isolated instance. The owner's app is never stopped or restarted
   (`home/development/herdr-app.nix` managed guidance).
   - Set up and start the instance:
     - Copy `~/.config/herdr-app` (without `herdr-app.sock`) to a scratch home, and put the worktree's
       `mods/actions/` files in it.
     - Make a `gh` wrapper first on `PATH`. It appends `<epoch ms> <args>` to a trace file and then runs the real
       `gh`.
     - Announce on the bus. Start `HERDR_APP_HOME=<scratch> herdr-app` with that `PATH`, and move its window to
       `special:bench` (`hl.dsp.window.move`), showing it only while checking.
   - Check:
     - a run click opens the dialog, and no browser opens;
     - `herdr-app shot` of the instance shows the header, jobs and steps;
     - Refresh adds exactly one detail call (`run view <id> --json databaseId,number,…`) to the trace for a
       finished run;
     - Copy, followed by `wl-paste`, gives the run URL;
     - Open on GitHub opens the browser;
     - ✕ closes the dialog.
   - Check, from the trace:
     - while a CI run is active, its detail calls are 10-12 s apart and the marks move by themselves;
     - after it finishes, there are no new detail calls for 60 s;
     - after ✕ on an active run, there are no new detail calls for 60 s;
     - one `--job <id> --log-failed` call per failed job, and its tail matches
       `gh run view --job <id> --log-failed | tail -40`.

     The panel's own `run view <id> --json jobs` calls differ from detail calls by their field list.
   - Stop the instance and delete the scratch home, whether the checks pass or fail.
   - Verify: the checks above, recorded as O1-O5 evidence.
   Deps: 3
   Traps: never restart or signal the owner's app. A new window opens on the visible workspace, so move it at once.

## Post-merge

1. Deploy p620 and razer (`just p620`, `just deploy-via-p620 razer`) after a bus announcement. For each host,
   record the build and deploy result (the generation and `systemctl --failed`) and that
   `~/.config/herdr-app/mods/actions/viewer.js` exists, as O6 lines on the issue checklist.
2. p510: only after the owner's go, build and deploy it. herdr-app must have been launched there once for the sync to
   install the mods. O6 stays open until p510 is checked the same way.

## Tests

- `node home/development/herdr-app/mods/actions/test.mjs` → ok
- `herdr-app check home/development/herdr-app/mods/actions` → check passed
- `nix build .#nixosConfigurations.p620.config.system.build.toplevel --no-link` and the same for razer succeed (the
  mod is in the HM link farm). p510's build waits for the owner's go.

## Rollback

Before merge: stop the trial instance and delete its scratch home. After merge: revert the merge commit and deploy. The
panel goes back to opening runs in the browser and to its `log` link.

## Deviations

- Step 3: `main.js` also gets `close()` (the View hook the host calls when it closes the copy), which sets the
  viewer's `closed`, so Esc and a click beside the dialog stop polling as ✕ does (claude-diff r1 F1). Step 4
  checks both close paths in the gh trace.

- Step 4 (live trial): main was merged in first. The branch predated #3606 and would have put the panel's timer back
  from 2.5 s to 1 s; the merge keeps main's 2.5 s timer and NIXOS.md polling text. A run row is now an `h_flex` with
  a `flex_1` clickable child and an `(_e, cx)` handler, the shape main's row had, after the plain-`div` row gave no
  dialog in the first bench runs.

## Evidence

- 1: `node home/development/herdr-app/mods/actions/test.mjs` → ok
- 2: `herdr-app check home/development/herdr-app/mods/actions` → check passed: home/development/herdr-app/mods/actions
- 2: home/development/herdr-app/mods/actions/viewer.js
- 3: `herdr-app check home/development/herdr-app/mods/actions` → check passed
- 3: `npx -y markdownlint-cli2 docs/applications/herdr.md home/development/herdr-app/mods/actions/NIXOS.md` → 0 issues
- 4: `grep -c 'run view 48773747281 --repo .*databaseId,number' gh-trace-3605.txt` → 2 (the click, then Refresh)
- 4: `grep 'run view 48780004849 --repo .*databaseId,number' gh-trace-3605.txt` → 5 calls, 12.0 s apart, none after ✕
- 4: `grep -c -- '--log-failed' gh-trace-3605.txt` → 1, for job 149965649836 of failed run 48780004816
- O1: `journalctl --user | grep 'actions/runs/48773747281'` → no browser on the row click, Chrome only from Open on GitHub
- O2: `ai-mirror screenshot` → run 48773747281 dialog: header, success pill, jobs with numbered steps and marks
- O3: `grep 'run view 48780004849 --repo .*databaseId,number' gh-trace-3605.txt` → every 12.0 s while running
- O4: `gh run view --job 149965649836 --log-failed | tail -40` → the same 12 lines the dialog shows under plan-evidence
- O5: `wl-paste` → <https://github.com/olafkfreund/nixos_config/actions/runs/48773747281> after Copy; ✕ closed the dialog

## Review triage

- codex-plan r1: 8 findings
- codex-plan r1 F1 the live trial restarts the owner's app against the managed guidance => fixed (8327fcb20)
- codex-plan r1 F2 run rows carry no raw title and O1 has no fixture => fixed (8327fcb20)
- codex-plan r1 F3 step 2's checks cannot catch a repeated log fetch => fixed (8327fcb20)
- codex-plan r1 F4 the pgrep check cannot tell dialog calls from panel calls => fixed (8327fcb20)
- codex-plan r1 F5 active([this.run]) throws before the first load => fixed (8327fcb20)
- codex-plan r1 F6 render() has no cx for this.viewer.render(cx) => fixed (8327fcb20)
- codex-plan r1 F7 O6 lacks a named check per host => fixed (8327fcb20)
- codex-plan r1 F8 no label for neutral or stale conclusions => fixed (8327fcb20)
- agy-plan r1: not obtained (agent-mcp run failed: denied_actions)
- claude-diff r1: 3 findings
- claude-diff r1 F1 Esc or a click beside the dialog skips ✕, so polling may outlive it => fixed (448cb5921)
- claude-diff r1 F2 the log tail block sets no monospace font => rejected: no font_family in use in these mods
- claude-diff r1 F3 a failed log fetch is never retried on Refresh => rejected: D3 requests each job's log once, by design
- codex-diff r1: 0 findings
