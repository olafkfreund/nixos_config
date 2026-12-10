---
status: approved
issue: 3593
intent: intent/2026-12-10-3593-plan-progress-focus-lag.md
---

# Spec: the Herdr app's plan panel follows focus without lag

## Design

All in `home/development/herdr-app/mods/plan-progress/main.js`; `rows.js` is unchanged.

1. **Watch focus every second (O1, O3).** `init` replaces `cx.timer.every(5000, refresh)` with a 1 s timer. Each
   tick computes the location key `<machine>|<cwd>` from `location()`, which reads only the app's live state
   (`spaces()`, `focused()`, `panes()`) and runs no command. When the key differs from the last one, the tick
   refreshes at once; otherwise it refreshes every fifth tick, so an unchanged focus keeps today's 5 s rhythm and
   the same commands per refresh.
2. **Never show the previous pane's rows (O2).** On a key change, before the refresh starts, the panel shows the
   rows last shown for the new key (a `Map` from location key to rows, written whenever a refresh shows rows for
   that key), or an empty list when the key is new. The existing `seq` guard already drops a refresh that finishes
   after a newer one started, so a slow refresh for the old pane cannot overwrite the new one.

## Alternatives rejected

- **Refresh from `render()` when focus changes.** `render` has no `cx` to spawn the commands with, and it runs on
  every live update; starting work there is the wrong place.
- **A shorter full refresh (every 1 s).** Five times the `git` and `find` work for no gain while focus is still.
- **Keep the old rows with a "loading" mark.** Still shows another pane's task for a moment; O2 rules it out.

## Risks

- A 1 s timer in one mod: it only compares a string unless focus changed. No new commands per tick.
- The location key changes when the agent in the focused pane changes its working folder (`PaneInfo.cwd` is live),
  so the panel follows that too, within 1 s instead of 5 s. That is wanted.
- Hosts: p620 and razer by Home Manager. p510 is untouched.

## Verification

- O1: after the deploy on p620, with the owner's OK: switch from the nixos space to another local space and take a
  screenshot of the Herdr window about 1 s later; the panel shows the new space's task.
- O2: the same switch, screenshots taken right after it: the panel never shows the previous space's header; it is
  empty or shows the new space's rows.
- O3: `herdr-app check home/development/herdr-app/mods/plan-progress` → ok; reading `main.js`: with the key
  unchanged, `refresh` runs on every fifth 1 s tick only.
