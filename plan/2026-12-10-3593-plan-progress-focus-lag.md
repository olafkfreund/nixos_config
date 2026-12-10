---
status: approved
issue: 3593
spec: spec/2026-12-10-3593-plan-progress-focus-lag.md
tiers:
  1: "light — about 15 lines in main.js and one docs line in NIXOS.md; check is herdr-app check"
reviewers:
  - "codex (diff) — agent-team diff review; no plan review, every step is light with a check"
files:
  - home/development/herdr-app/mods/plan-progress/main.js
  - home/development/herdr-app/mods/plan-progress/NIXOS.md
  - plan/2026-12-10-3593-plan-progress-focus-lag.md
dependencies: []
---

# Plan: the Herdr app's plan panel follows focus without lag

Approved decisions, carried from the spec:

- A 1 s timer replaces the 5 s one. Each tick builds the key `<machine>|<cwd>` from `location()` (app state only,
  no command). A changed key refreshes at once; an unchanged key refreshes on every fifth tick.
- On a key change, before refreshing, the panel shows the rows last shown for that key, or an empty list.
- The existing `seq` guard stays, so a late refresh for the old pane is dropped.
- Rejected: refreshing from `render()`, a 1 s full refresh, keeping old rows with a loading mark.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the panel shows the newly focused pane's task within about 1 s | after the deploy, with the owner's OK: switch from the nixos space to another local space, screenshot about 1 s later shows the new task | post-merge |
| O2 the previous pane's task never shows after a switch | the same switch, screenshots right after it: never the previous space's header, only empty or the new rows | post-merge |
| O3 with focus unchanged the panel still refreshes every 5 s with no extra work | `herdr-app check` passes and `main.js` runs `refresh` on an unchanged key only on every fifth 1 s tick | pre-merge |

## Steps

1. `home/development/herdr-app/mods/plan-progress/main.js` `init` (line 21) and `refresh` (lines 24-26):
   - `init`: `this.byLoc = new Map(); this.tick = 0;` and, outside `checking()`, `this.refresh(cx)` then
     `cx.timer.every(1000, (cx) => this.onTick(cx))`;
   - new `onTick(cx)`: the key is the machine and cwd from `location()`, joined by `|`. When it differs from
     `this.loc`: store it, reset `this.tick`, set `this.rows` to `this.byLoc.get(key)` or an empty list, `cx.notify()`
     and `this.refresh(cx)`; otherwise refresh only when `++this.tick % 5 === 0`;
   - `refresh`: compute the same key and set `this.loc` to it on the first run; `show` also does
     `this.byLoc.set(key, rows)` (inside the `seq` check).
   - `NIXOS.md` line 12: "a 1 s focus check (refresh at once on a change) and a 5 s refresh".
   → verify by `herdr-app check home/development/herdr-app/mods/plan-progress` → check passed, and
   `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok (unchanged `rows.js`).
   Deps: none
   Traps: `location()` must stay command-free; `this.byLoc` is per mod copy, so no shared state.

## Post-merge

1. On main: `just validate`, `just test-host p620`, `just test-host razer`. Announce on the bus, `just p620`, then
   `just deploy-via-p620 razer`; 0 failed units.
2. Check O1 and O2 on p620 with the owner's OK through ai-mirror; tick them on #3593 and close it.

## Tests

- `herdr-app check home/development/herdr-app/mods/plan-progress` → check passed.
- `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok.

## Rollback

Revert the merge and deploy; the panel returns to the 5 s timer.

## Deviations

- Step 1 (eadcf42d7): `render()` shows `byLoc.get(<focused key>)` itself, read from live app state, instead of
  `onTick` copying the rows into `this.rows`; `refresh()` (timer and watcher alike) records the key change and
  resets the tick. A switch now never shows the previous pane's rows, not even until the next 1 s tick.

## Evidence

- 1: `herdr-app check home/development/herdr-app/mods/plan-progress` → check passed
- 1: `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok
- 1: eadcf42d7
- O3: home/development/herdr-app/mods/plan-progress/main.js

## Review triage

- codex-diff r1: 2 findings
- codex-diff r1 F1 the previous pane's rows stay up to 1 s and a late result can still land => fixed (eadcf42d7)
- codex-diff r1 F2 a watcher refresh can show rows without updating the focus key => fixed (eadcf42d7)
