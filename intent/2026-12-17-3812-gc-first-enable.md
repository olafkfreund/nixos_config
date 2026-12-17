---
status: approved
issue: 3812
author: olafkfreund
---

# Intent: GC is safe to enable, and the manual GC does what it says

## Problem

Enabling `storage.garbageCollection` on razer (3810) showed three faults in
`modules/storage/garbage-collection.nix` and the `just gc` recipe:

1. The first switch that enables the module fails (exit 4). `nix-generation-cleanup`
   lists `/var/log/nix-gc` in `ReadWritePaths`; the folder comes from a tmpfiles rule
   that ran one second after the new daily timer started the unit, so systemd
   failed to build the sandbox (226/NAMESPACE). p620 and p510 only escaped because
   older runs had made the folder.
2. A manual GC run the way the 3779 and 3810 plans say,
   `deploy-hold.sh HOST -- systemctl start nix-gc.service`, deletes nothing: since
   3784 both GC units take the deploy lease themselves, see it held by the outer
   wrapper and skip with exit 75, which systemd counts as success. Nothing says it
   skipped.
3. `just gc` runs `nix-collect-garbage --delete-old` under the lease. That deletes
   every old generation, ignoring `keepGenerations`.

Smaller faults the research found:

- A lock error and a held lock both end as a silent "skip" (75).
- `nix-gc`'s `postStop` writes a "Garbage Collection Report" after a skip or a failure.
- `aggressiveCleanup = true` only turns the count cleanup off; nothing deletes more.
- AGENTS.md rule 2 says `nix-gc` "keeps its upstream unit apart from that lease",
  but since 3784 it takes the lease.

A GC catch-up that fires during a switch is not a fault: both units take the
lease, so they skip and the next daily run collects.

## Proposed outcome

- **O1.** The first switch that enables the module on a host without
  `/var/log/nix-gc` succeeds, and the cleanup runs.
- **O2.** A GC catch-up that starts during a leased deploy skips without failing
  the deploy and writes no GC report.
- **O3.** `just gc [HOST]` runs the module's cleanup and GC on that host, keeps
  `keepGenerations`, and exits non-zero, naming the holder, when it skipped
  because the lease was held. `nix-gc-now` reports a skip the same way.
- **O4.** A lock error (not a held lease) fails the unit instead of passing as a skip.
- **O5.** AGENTS.md and the GC docs describe the lease behaviour and the manual
  path as they are.

## Affected users and systems

p620, razer and p510 (all three enable the module); anyone who runs `just gc` or
`nix-gc-now`; the `gc-lease` VM check.

## Constraints

- Keep `Persistent=true`: razer is often asleep at midnight and must catch up.
- No new lease mechanism: the units keep taking `/run/lock/nixos-deploy.lock` themselves.
- p510 deploys only with the owner's OK.
- The plans of 3779 and 3810 are approved and closed; correct the procedure in docs,
  not by editing those plans.

## Open questions

1. Remove `aggressiveCleanup` (only p510 sets it, to false), or make it really
   delete all old generations? The research recommends removing it.
2. The 14-day age rule (`nix.gc.options`) can leave fewer than `keepGenerations` on
   a host not deployed for 14 days. Keep it as is (a host idle for two weeks keeps
   only its current system), or drop the age rule where the module is on?
3. In scope or later: the log files never rotate and duplicate the journal;
   `journal+console` prints GC output on the console; `tee` can drop the last
   log lines. The research suggests dropping the log files and using the journal.
