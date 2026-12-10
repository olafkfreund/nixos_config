---
status: approved
issue: 3606
author: olafkfreund
---

# Intent: stop herdr-app slowing down as it runs

## Problem

The longer herdr-app runs, the more CPU its UI thread uses and the more memory it holds, until typing in Herdr
terminals lags. On p620, a fresh restart starts at about 15% CPU and 200 MB. After 72 minutes it is at 24% and
520 MB, growing about 4.5 MB a minute. In an earlier run it reached 30-50% and 2 GB after 75 minutes.
`herdr-app do app.restart` resets it, so the cost is in the app process, which runs the mods. The terminals are not
the cause.

Issue #3604 stopped one source: the Actions mod polled `gh` while its panel was hidden. The growth continued after
that fix. The `freund` layout loads 18 mods, several on timers of 100 ms to 5 s, and nobody has measured which of them,
or the app itself, grows.

## Proposed outcome

- **O1.** The mod or app code that makes herdr-app's CPU or memory grow with uptime is identified, with measurements
  per mod.
- **O2.** After the fix, herdr-app on p620 with the `freund` layout stays under 20% UI-thread CPU and under 400 MB
  RSS after 2 hours of normal use, with no steady upward trend.
- **O3.** Typing in a Herdr terminal shows no noticeable lag after 2 hours of uptime (the owner's check).
- **O4.** The fix is on p620 and razer, and on p510 with the owner's go.

## Affected users and systems

- The owner, on p620 first (46 worktrees, many agents), and razer and p510.
- herdr-app mods under `home/development/herdr-app/mods/`: ours are `plan-progress`, `reviewer`, `actions`,
  `freund-tabs`, `freund-agents` and `splits`. Upstream mods are in `~/.config/herdr-app/mods/`.

## Constraints

- Measuring may disable mods one at a time in the live app on p620. Each change is announced on the bus first, and
  the owner's terminals keep running (`app.restart`).
- A fault in an upstream mod (gitview, spaces, issues and others) is fixed by our own override or reported upstream,
  never by editing the synced copy in place, which the next sync overwrites.
- No feature the owner uses is removed to buy speed without asking.
- p510 is built and deployed only with the owner's go.

## Open questions

- If the growth is inside herdr-app itself rather than a mod, is a report upstream plus a workaround (for example, a
  scheduled restart) acceptable? Recommendation: yes, as a stopgap only.
