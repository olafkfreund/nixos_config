---
status: approved
issue: 3646
intent: intent/2026-12-12-3646-herdr-app-idle-timers.md
---

# Spec: herdr-app idle mod timers

## Design

Cut idle timer work in the mods the `freund` layout loads, without losing what the owner sees. Based on the ranked
read-only Codex review on #3646, checked against the code:

1. **gitview** (`pkgs/herdr-gitview`, upstream): drop the separate 100 ms follow timer. The 300 ms timer's `stale()`
   already includes `follow.stale()`, so a tab change is still noticed within 300 ms. A patch in the package.
2. **plan-progress** (repo): with unchanged focus, refresh every 12th 2.5 s tick (30 s) instead of every 2nd (5 s);
   a focus change and the plan folder watch still refresh at once. `show()` notifies only when the rows differ from
   the ones already shown for that location.
3. **freund-agents** (repo): the unconditional redraw timer goes from 5 s to 30 s.
4. **reviewer panel** (repo): the 10 s timer refresh is skipped while the review panel is not visible; the next
   time it is shown, render starts one refresh. Explicit commands (`ask`, open) and the turn tracker are unchanged.
5. **freund layout** (repo): remove the `gitlab` block. The gitlab mod stays installed for other layouts.
6. **spaces** (inside the herdr-app binary): a 250 ms scan; drafted as an upstream report with `herdr-app feedback`,
   for the owner to send.

## Alternatives rejected

- Patching the herdr-app binary for spaces: no source in this repo; upstream fixes it.
- Removing mods from the layout wholesale: loses features the owner uses.
- A global "pause timers while the window is inactive" in herdr-app: upstream work; not ours to add.

## Risks

- A slower plan-progress fallback shows a plan edit outside the watched folder up to 30 s late. The watch covers the
  selected plan's folder, which is where edits happen.
- The reviewer shows stale data for one render after being shown, until its catch-up refresh lands.
- The gitview patch must be refreshed when the package is bumped; a failing patch fails the build, not the app.

## Verification

- O1: on p620 after the switch, the same 10 s measurement of the UI thread (`voluntary_ctxt_switches` and
  `utime+stime` of the main thread) as before, compared with 171/s and 13%.
- O2: `node home/development/herdr-app/mods/plan-progress/test.mjs`, `herdr-app check` on the changed mods, the built
  gitview `main.js` with no `every(100`, and the owner's look after the switch.
- O3: the owner's report.
