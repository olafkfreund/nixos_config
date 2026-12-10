---
status: draft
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

- **D1.** A click on a run row in the Actions panel opens
  `openOverlay({ mod: "actions", kind: "dialog", width: 0.86, height: 0.9, props: { run } })`, where `run` is
  `{ id, repo, root, url, title }`,
  instead of `cx.open_url`. `init()` checks `props()?.run` first and builds the dialog
  (`this.viewer = new RunViewer(props().run, props().overlay, cx)`): no panel timer, maps or panel `gh` reads in that
  instance.
- **D2.** The panel's `log` link, `openLog()` and the `props().log` dialog are removed. The viewer replaces them.
- **D3.** `actions/viewer.js` (new), `class RunViewer`, in the shape of the issues mod's `Viewer`
  (`~/.config/herdr-app/mods/issues/viewer.js`, `render()` at about line 428):
  - `load(cx)` runs `gh run view <id> --repo <repo> --json
    databaseId,number,workflowName,displayTitle,headBranch,event,status,conclusion,createdAt,startedAt,updatedAt,url,jobs`
    with `cwd: root`. The answer goes to `this.run`; a failure goes to `this.error` and shows in the bar in `t.ansi1`.
  - A bar: the repository in `t.muted`, a spinner (`mods/workspace-chrome/spinner.svg`, as the issues viewer uses it)
    while loading, then the buttons **Refresh**, **Copy**, **Open on GitHub** and **✕**. They are text buttons in the
    issues viewer's `button()` style (h 32, px 12, rounded 6, `t.raised` with a `t.border` border, `t.hover` on
    hover), copied, not imported. Nothing is imported from the issues mod.
  - The title at text size 30 with `#<number>` in `t.muted`. A state pill: green `#238636` for success, red
    `t.ansi1` for failure, purple `#8957e5` for running or queued, grey `#6e7681` for cancelled, skipped or other. Then
    one meta line: workflow · branch · event · started X ago · took Y.
  - The body, scrollable: one block per job (mark, name, duration), then one line per step (mark, number, name).
  - Under a failed job (conclusion `failure`, `timed_out` or `startup_failure`) that has completed, the last 40 lines
    of `gh run view --job <jobId> --log-failed --repo <repo>` go through `logTail`, in a monospace block. They are
    fetched once per job id and cached. When the command fails or prints nothing, a dim line says so.
  - **Refresh** calls `load(cx)`. **Copy** calls `cx.write_to_clipboard(url)` and
    `notify({ title: "Copied", body: url, level: "success", timeout: 2500 })`. **Open on GitHub** calls
    `cx.open_url(url)`. **✕** calls `closeOverlay(overlay)`.
- **D4.** Live updates: the dialog has its own `cx.timer.every(1000, …)`. While `active([this.run])` is non-empty,
  the timer calls `load` when it is not already loading and `intervalOf({ anyActive: true })` (10 s) has passed since
  the last load ended. Once the run has finished, the timer does nothing. **✕** also sets `this.closed = true`, and
  the tick returns early when that flag is set, so a timer that outlives the overlay makes no calls.
- **D5.** Pure helpers in `rows.js`, tested in `test.mjs`:
  - `durationOf(startIso, endIso, now)` → `"45s"`, `"1m 12s"` or `"1h 3m"`. With no end it counts to `now`; with no
    start it returns `""`.
  - `runHeader(run, now)` → `{ title, number, state, tone, meta }`. `state` is one of `queued`, `running`, `success`,
    `failure`, `cancelled` or `skipped`. `tone` is `ok`, `bad`, `live` or `dim`. `meta` is as in D3.
  - `jobBlocks(jobs, now)` → `[{ id, mark, name, took, failed, done, steps: [{ mark, text }] }]`. `id` is the job's
    `databaseId`. `failed` is set for a failing conclusion. `done` means `status === "completed"`. A step's text is
    `<number>. <name>`.
  - `markOf`, `active`, `intervalOf` and `logTail` are reused as they are.
- **D6.** Read-only. Remote panes keep the panel's `no runs (remote pane)`. No Nix change: `herdr-app-sync` ships the
  whole mod folder. p510 is deployed only with the owner's go.

## Done when

| Outcome | Proven by | When |
| --- | --- | --- |
| O1 a click on a run in the Actions panel opens an in-app dialog for that run instead of the browser | step 4 live trial on p620 | pre-merge |
| O2 the dialog shows the run's details and its jobs with their steps and each step's state | test.mjs runHeader and jobBlocks; step 4 shot | pre-merge |
| O3 while the run is queued or running, the dialog updates by itself until the run ends | step 4 during a CI run; gh calls stop after close | pre-merge |
| O4 a failed job's log tail shows inside the dialog | test.mjs failed job; step 4 on a known failed run | pre-merge |
| O5 the dialog has Refresh, Copy, Open on GitHub and close buttons in the issues viewer's layout | step 4 button checks | pre-merge |
| O6 it works on p620, razer and p510 | after the deploys, viewer.js in each host's synced mod folder | post-merge |

## Steps

1. `home/development/herdr-app/mods/actions/rows.js` and `test.mjs`: add `durationOf`, `runHeader` and `jobBlocks`
   per D5, with no herdr or Node imports in `rows.js`. Add fixtures to `test.mjs`:
   - `durationOf`: 45 s, 72 s, 63 min, no end, no start;
   - `runHeader` on success, failure, in progress, queued and cancelled runs;
   - `jobBlocks` on a captured `gh run view --json jobs` shape: two jobs, one failed with a failed step, one
     running, with step marks and texts.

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
   Deps: 1
   Traps:
   - Every element in a list needs a unique `.id(...)`, so prefix ids with the job and step ids.
   - `exec` takes `{ cwd: root }`.
   - The timer must not call `gh` after `closed`.
3. `home/development/herdr-app/mods/actions/main.js`, `NIXOS.md` and `docs/applications/herdr.md`:
   - `main.js`: import `RunViewer`. In `init`, `if (props()?.run) { this.viewer = new RunViewer(props().run,
     props().overlay, cx); return; }` replaces the `props()?.log` early return, and `render()` returns
     `this.viewer.render(cx)` when it is set. The run row's click opens the overlay per D1, with `repo` and `root`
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
4. Live trial on p620:
   - announce on the bus;
   - back up `~/.config/herdr-app/mods/actions/` to the scratchpad;
   - copy `main.js`, `rows.js` and `viewer.js` from the worktree into it, then run `herdr-app do app.restart`;
   - check:
     - a run click opens the dialog, and no browser opens;
     - the shot shows the header, jobs and steps;
     - Copy, followed by `wl-paste`, gives the run URL;
     - Open on GitHub opens the browser;
     - ✕ closes the dialog;
     - during a CI run the marks move by themselves;
     - after ✕, `pgrep -fc 'gh run view'` sampled every 2 s for 60 s never counts a call from the dialog's run id;
     - a known failed run shows the same tail as `gh run view --job <id> --log-failed | tail -40`.

   The next Home Manager switch overwrites the copied files with the merged version.
   - Verify: the checks above, recorded as O1-O5 evidence.
   Deps: 3
   Traps: announce before `app.restart`. The owner's terminals keep running.

## Post-merge

1. Deploy p620 and razer (`just p620`, `just deploy-via-p620 razer`) after a bus announcement. On each, check that
   `~/.config/herdr-app/mods/actions/viewer.js` exists. p510 waits for the owner's go, and herdr-app must have been
   launched once there.

## Tests

- `node home/development/herdr-app/mods/actions/test.mjs` → ok
- `herdr-app check home/development/herdr-app/mods/actions` → check passed
- `nix build .#nixosConfigurations.p620.config.system.build.toplevel --no-link` succeeds (the mod is in the HM link
  farm).

## Rollback

Revert the merge commit and deploy. The panel goes back to opening runs in the browser and to its `log` link.

## Deviations

None yet.

## Evidence

## Review triage
