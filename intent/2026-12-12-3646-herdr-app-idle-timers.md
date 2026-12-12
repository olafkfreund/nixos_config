---
status: approved
issue: 3646
author: olafkfreund
---

# Intent: herdr-app idle mod timers

## Problem

herdr-app still lags while typing after #3606. On p620 its main UI thread wakes about 171 times a second and uses
about 13% CPU, and RSS keeps rising (324 → 356 MB in 52 minutes). Mod JS runs on that thread. The `freund` layout's
mods poll on short timers whether or not their view is shown: gitview every 100 and 300 ms, spaces every 250 ms,
plan-progress every 2.5 s, freund-agents redraws the whole sidebar every 5 s, the reviewer panel reloads git state
every 10 s while hidden, and a gitlab slot polls for a GitHub-only owner.

## Proposed outcome

- **O1.** herdr-app's UI thread does less idle work: fewer wakeups a second and less CPU than the 171/s and 13%
  measured before, under the same conditions.
- **O2.** Nothing the owner sees stops updating: plan progress, the agents sidebar, the reviewer and gitview still
  show changes, at worst some seconds later.
- **O3.** The owner no longer notices typing lag.

## Affected users and systems

The owner's herdr-app window on p620, razer and p510 (the `freund` layout, synced by herdr-app-sync). Repo-owned mods
in `home/development/herdr-app/mods/`, the gitview package in `pkgs/herdr-gitview`, the `freund` layout.

## Constraints

- Upstream mods are changed only by patches in this repo; the spaces mod is inside the herdr-app binary and is
  reported upstream instead.
- No visible feature is removed except the gitlab slot, which the owner does not use.
- p510 deploys only with the owner's OK.

## Open questions

None.
