---
status: approved
issue: 3606
intent: intent/2026-12-10-3606-herdr-app-growth.md
---

# Spec: stop herdr-app slowing down as it runs

## Findings (O1)

Measured on p620 with extra herdr-app 0.1.21 instances. Each had its own `HERDR_APP_HOME`, a copy of the owner's home
with a trimmed `freund` layout, and ran on a hidden workspace. The owner's window was never touched. RSS and CPU
ticks were sampled once a minute.

| Instance | RSS change | CPU |
| --- | --- | --- |
| full layout (18 mods) | +210 MB in 15 min | ~7% |
| no mods (`terminal-ids` only) | flat (170 → 173 MB in 15 min) | ~2% |
| one mod without a timer (workspace-chrome, freund-tabs, herdr-nvim, workspace-status) | +8 to 10 MB in 12 min | ~2% |
| one mod with timers (gitview, reviewer, plan-progress, spaces) | +170 to 230 MB in 12 min | ~7% |
| probe mod: `cx.timer.every(250)` that calls `cx.notify()` | +179 MB in 10 min | ~6% |
| probe mod: `cx.timer.every(250)` that only increments a counter | +145 MB in 10 min | ~6% |

The cause is herdr-app's script timer runtime, not one of our mods' logic or rendering. A bare 250 ms timer callback
that does nothing visible grows memory by about 15 MB a minute and costs about 6% CPU. The growth slows over time,
and the owner's window held at about 900 MB for 30 minutes, but its CPU stayed near 20%.

The `freund` layout runs roughly 28 timer callbacks a second:

- gitview: 100 ms and 300 ms;
- spaces: 250 ms;
- reviewer: 250 ms;
- changes and files: 500 ms each;
- plan-progress and actions: 1 s each;
- several 3 to 30 s timers.

Of these, ours make about 6 a second: reviewer 4, plan-progress 1 and actions 1.

A second, smaller fault: `herdr-app check` warns that "a reload stranded script tasks that will never settle
(1 cx.timer.every)". A mod hot reload, as `herdr-app-sync` does on every Home Manager switch, leaves the old timers
running. So each switch adds another set of ticking timers to an open window.

## Design

1. **Report upstream.** File the probe as a reproduction with herdr-app. The report has the two probe `main.js`
   files, the layout, the table above, the version, and the stranded-timer warning.
   - The owner reviews and sends it. `herdr-app feedback` drafts it for the owner (a draft was opened by mistake
     during the investigation, with the text `--help`, and needs discarding).
   - The issue records the report's link.
2. **Fewer ticks in our mods.** Behaviour stays the same; fewer callbacks a second.
   - `reviewer/main.js:181`: the agent turn tracker goes from 250 ms to 1000 ms. A turn's start and end are then seen
     up to 1 s later, which only delays the reviewer's turn snapshot.
   - `plan-progress/main.js:24` and `actions/main.js:37`: one shared idea, ticking every 2.5 s instead of 1 s. Two
     ticks make the existing 5 s checks, so the refresh intervals (5 s, 10 s, 60 s, 300 s) are unchanged. A focus
     change refreshes within 2.5 s instead of 1 s. (Amended after the plan review: a 2 s tick would have turned the
     5 s checks into 6 s.)
   - The `actions` run viewer of #3605 keeps its 1 s tick only while its dialog is open.

   This removes about 4.6 of the 6 callbacks a second that are ours. Upstream mods are not edited: `herdr-app-sync`
   overwrites them, and they are the owner's features.
3. **A guarded restart as the stopgap (the intent's open question, approved).**
   - A user systemd timer, `herdr-app-trim`, runs every 5 minutes. It restarts the window with
     `herdr-app do app.restart` at once, idle or not, when `herdr-app status` lists the error
     `outstanding host task limit` (every mod is failing by then: issues stuck on "Syncing", actions and
     agent-plans showing a RangeError; seen after 13 hours, amended 2026-12-11). Otherwise it restarts only when
     all of these hold:
     - herdr-app's RSS is over 400 MB, the intent's O2 limit;
     - the session has been idle for at least 15 minutes. The source is the guarded upgrade's idle report
       (`/run/guarded-upgrade-idle/<uid>`, `modules/nix/guarded-upgrade.nix`). It must exist, be at most 120 s old,
       say `idle`, and name the owner's current graphical session, as `scripts/guarded_upgrade.py` requires. The
       heartbeat removes the report whenever it cannot vouch for idleness (an inhibitor such as a video or a call,
       or an unreadable hypridle log). So a missing, stale or foreign report means not idle;
     - no herdr-app overlay or dialog is open: `herdr-app status` answered within 5 s and its `.overlays` is exactly
       `[]`. An error, a timeout or any other shape means not safe.
   - The restart keeps every terminal running (hc core), as it did three times today. It logs one journal line with
     the RSS before.
   - It lives in `home/development/herdr-app.nix` behind an option, `programs.herdrApp.trim.enable`, default on
     wherever herdr-app is installed. The RSS threshold and the check interval are options too. The idle time is
     not: it is the guarded upgrade heartbeat's fixed 15 minutes. (Amended after the plan review: that listener
     cannot honour another value.)
   - It acts only on the owner's window: the one process listening on `$HOME/.config/herdr-app/herdr-app.sock`, with
     every `herdr-app` call pinned to that home (`HERDR_APP_HOME`). It skips if the listener changed between the
     measurement and the restart.
   - It stays until upstream fixes the timer leak; the option's description says so and links this issue.
   - Limit: during a long stretch of active use with no 15-minute idle gap, nothing restarts, and the window can
     pass 400 MB. Only the upstream fix removes that case. The fewer ticks from part 2 slow the growth meanwhile.
4. **Stranded timers after a sync.** Same stopgap: the guarded restart clears them. The upstream report covers the
   bug itself.

## Alternatives rejected

- **Edit or clone the upstream mods to slow their timers.** Sync overwrites edits, clones split from upstream fixes,
  and gitview and spaces are features the owner uses. The intent forbids removing features for speed without asking.
- **A fixed restart every N hours.** It would restart mid-typing. The guard restarts only when idle and large.
- **Rewriting our mods to be event-driven only.** The herdr API offers no agent-status or focus events for these,
  so the timers stay, only slower.
- **Do nothing until upstream fixes it.** Input lag returns within hours, and the owner asked for a fix now.

## Risks

- **Frequent restarts.** At 400 MB a window can reach the threshold in under an hour, so an idle evening may see a
  few restarts. Each one is invisible while idle.
- **Restart at a bad time.** Restarting while the owner reads something would close any open dialog and redraw the
  window. The idle and no-overlay guards limit this. The restart never stops terminals or agents.
- **Idle detection.** If the idle report is missing, stale or about another session, the trim does nothing and logs
  why. It never restarts blind. Hosts without the guarded upgrade (p510) never restart.
- **Slower reviewer turn detection.** It moves from 250 ms to 1 s. A turn shorter than 1 s could be missed. Agent
  turns last seconds to minutes.
- **p510.** It runs herdr-app only after the first launch. The trim unit sees no process and exits. Deploying to
  p510 waits for the owner's go.
- **Managed guidance.** It says agents must never restart the owner's app. This is the owner's own timer, approved
  in the intent, not an agent action.

## Verification

- O1: the findings above, with the probe files and samples attached to the issue. Already done; the probe can be
  re-run by anyone with the two `main.js` files.
- O2: after the change is on p620, sample the owner's window's RSS and CPU every 10 minutes for 2 hours of normal
  use, with `journalctl --user -u herdr-app-trim` for restarts. Pass if:
  - every sample is under 400 MB, or over it only until the next idle gap, after which the trim restarted it back to
    about 200 MB;
  - CPU stays under 20%.

  A stretch of active use with no idle gap that passes 400 MB is reported as the known limit, not a pass.
- O3: the owner's check after 2 hours: no noticeable input lag.
- O4: builds for p620 and razer pass, and after the deploys `systemctl --user list-timers herdr-app-trim.timer`
  shows the timer on both. p510 after the owner's go.
- Mods: `node test.mjs` for plan-progress and actions, and `herdr-app check` on reviewer, plan-progress and actions,
  pass after the tick changes.
