---
status: approved
issue: 3765
author: olafkfreund
---

# Intent: guarded upgrade works overnight while the owner stays logged in

## Problem

Razer has not upgraded unattended since 2026-12-09, and p620 has not staged a
new closure since then. Two independent faults cause this.

1. **The idle report goes silent.** The Omarchy shell's idle plugin
   (`shell/plugins/services/idle/screensaver.py`) and the `guarded-idle-report`
   hypridle (`modules/nix/guarded-upgrade.nix`) both claim
   `org.freedesktop.ScreenSaver`, and whichever starts first gets it. On
   2026-12-15 at 20:38, a switch restarted `guarded-idle-report` while the shell
   kept running, so the shell kept the name. `guarded-idle-beat` trusts
   inhibitor state only when its own hypridle owns the name, so after that it
   writes no report until the next login. Razer was idle from 00:01 to 08:14,
   yet the gate deferred with "a session is open and no fresh idle report says
   it is idle" (12-10 to 12-13, then 12-16).
2. **p620's window collides with nixarchy's nightly CI.** The nixarchy
   `nightly` job runs from 03:08 to about 04:30, then `nightly VM image` runs
   until about 04:57, which covers p620's whole 04:00–05:00 window. p620
   deferred with "runners busy, missing or offline" every night from 12-10 to
   12-16. On 12-14 and 12-15 razer passed its idle check, but deferred with "p620
   staged a different razer closure".

Both hosts have the shell's stay-awake switched on. Stay-awake is not a
Wayland idle inhibitor, so it does not stop the gate today.

## Proposed outcome

- **O1.** With the owner logged in, the host idle for 15 minutes, no app
  holding a ScreenSaver inhibit and stay-awake on, a fresh idle report exists,
  including after a switch has restarted `guarded-idle-report`.
- **O2.** While an app holds a ScreenSaver inhibit, while something other than
  the shell's `screensaver.py` owns `org.freedesktop.ScreenSaver`, or when
  `omarchy-shell idle status` fails, no idle report exists.
- **O3.** When the runners are busy with nixarchy's nightly CI at the start of
  p620's window, p620 waits for them and stages in the same window, rather than
  deferring to the next night.
- **O4.** Razer's nightly run starts after p620 has had its chance to stage,
  and on a night when both hosts sit idle with the owner logged in, both end
  on the new `main` closure.

## Affected users and systems

- Hosts p620 and razer (the guarded upgrade runs only on these two).
- Files `modules/nix/guarded-upgrade.nix`, `scripts/guarded_upgrade.py`, its
  tests in `scripts/test_guarded_upgrade.py`, and
  `docs/applications/guarded-upgrade.md`.
- The owner, whose machines stay logged in overnight.
- The nixarchy CI runners on p620, which must not be interrupted mid-job.

## Constraints

- Fail closed: if the inhibitor state cannot be read and trusted, report
  nothing, as the beat does today.
- Never activate while a runner is busy (keep the existing drain logic).
- Stay inside one bounded activation window; do not hold the deploy lock while
  waiting.
- p510 is untouched.
- The `guarded-idle-*` and `nixos-upgrade` units keep their documented
  hardening exceptions; nothing new is added to that list.

## Open questions

None. The owner chose on 2026-12-16: stay-awake does not block the upgrade,
and p620 waits for runners within a later window, with razer after p620.
