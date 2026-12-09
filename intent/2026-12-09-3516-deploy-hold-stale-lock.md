---
status: approved
issue: 3516
author: olafkfreund
---

# Intent: a killed deploy must not hold the deploy lock

## Problem

`scripts/deploy-hold.sh` takes the host's deploy lock (`/run/lock/nixos-deploy.lock`) as a transient
unit that runs `flock -n LOCK sleep infinity` with `RuntimeMaxSec=12h`. It releases the lock only from
its own exit trap. When the deploying shell is killed outright (SIGKILL, a closed pane, a lost
terminal or ssh session), the trap never runs, and the lock stays held for up to 12 hours.

While it is held, every `nhs`, `just <host>`, `just quick-deploy` and `just deploy-via-p620` is
refused, and so is the guarded nightly upgrade (`scripts/guarded_upgrade.py`), which takes the same
lock. On p620 on 2026-12-09, `deploy-hold-1796805711-3287334-8819` held the lock after its deploy
(PID 3287334) had gone, and it had to be stopped by hand.

## Proposed outcome

- A hold whose deploy has gone ends by itself within a few minutes, without anyone stopping it.
- A deploy that is still running keeps its lock for its whole run, including while a switch drops
  the network to the target for a while.
- Everything else `deploy-hold.sh` does stays the same: one lock shared with the guarded upgrade, a
  deploy stopped if its hold ends, the runner-drain refusal, the release on normal exit.

## Affected users and systems

- `scripts/deploy-hold.sh`, used by the Justfile deploy recipes and `nhs` on p620, razer and p510.
- Its test, `DeployHold` in `scripts/test_guarded_upgrade.py`.
- The guarded upgrade only shares the lock file; it does not change.

## Constraints

- Must never release the lock while its deploy is still running: two switches at once on one host
  is the failure the lock exists to stop (nixarchy#1946).
- Works for a remote target (razer, p510) as well as the local host.
- p510 is not built or deployed as part of this task.

## Open questions

- How long may a dead deploy keep the lock? Proposed: about 5 minutes, long enough to ride out a
  network restart during a switch.
