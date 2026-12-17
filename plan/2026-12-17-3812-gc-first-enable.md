---
status: draft
issue: 3812
spec: spec/2026-12-17-3812-gc-first-enable.md
tiers:
  1: "standard — new subtests in an existing VM check, run red on today's module"
  2: "heavy — the GC units' lease handling (concurrency) and an option removal"
  3: "heavy — the manual GC recipe moves off deploy-hold.sh (concurrency)"
  4: "light — two lines of AGENTS.md, checked by grep"
reviewers:
  - "codex (plan) — agent-team plan review (steps 2 and 3 are heavy)"
  - "agy (plan) — the owner asked for agy on this issue"
  - "codex (diff) — agent-team diff review by a fresh run, given only the plan, the diff and the reviewer contract"
files:
  - plan/2026-12-17-3812-gc-first-enable.md
  - checks/gc-lease.nix
  - modules/storage/garbage-collection.nix
  - modules/nix/flake-settings.nix
  - hosts/p510/configuration.nix  # drop aggressiveCleanup = false
  - Justfile  # the gc recipe
  - scripts/test-justfile-leases.py  # SELF_LEASED set
  - AGENTS.md
dependencies: []
---

# Plan: GC is safe to enable, and the manual GC does what it says

All steps by the manager (Claude), in order: each builds on the one before.

Approved decisions (spec):

- Owner defaults: remove `aggressiveCleanup`; keep the 14-day age rule; the
  journal is the only GC log.
- `nix-generation-cleanup` writes no file. `ReadWritePaths` becomes
  `[ "/nix/var/nix/profiles" "/run/lock" ]`. Delete the `/var/log/nix-gc`
  tmpfiles rule, and `nix-gc`'s `postStop` report and `journal+console`.
- Both lock checks use `flock -n -E 200 9`: 200 means skip (75), any other
  failure exits 1. The timer is unchanged; `Persistent=true` stays.
- `nix-gc-now` starts `nix-gc.service`. It exits 75 and names the holder (active
  `/run/lock/deploy-hold-*.who`, or "a holder that writes no file") when either
  unit's `ExecMainStatus` is 75. Otherwise it prints the freed line and exits 0.
- `just gc HOST=""` posts start and end to `#agents` (best effort) and runs
  `nix-gc-now` locally or over ssh, with no `deploy-hold.sh` and no
  `nix-collect-garbage`. `test-justfile-leases.py` gets a `SELF_LEASED = {"gc"}` rule.
- AGENTS.md: rule 2 says `nix-gc` takes the lease through its script; Commands
  adds `just gc [HOST]`.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the first switch that enables the module succeeds and the cleanup runs | `gc-lease` VM subtest: no `/var/log/nix-gc`, both units succeed (red on main) | pre-merge |
| O2 a GC catch-up during a leased deploy skips without failing and writes no report | `gc-lease` held-lease subtest: both exit 75, Result success, no summary.log | pre-merge |
| O3 `just gc [HOST]` keeps keepGenerations and exits non-zero naming the holder on a skip | `gc-lease` subtest for `nix-gc-now` (75 with holder, then 0 and 10 generations); `test-justfile-leases.py`; `just gc razer` after the deploy | post-merge |
| O4 a lock error fails the unit instead of passing as a skip | `gc-lease` subtest: lock path is a directory, both units Result exit-code | pre-merge |
| O5 AGENTS.md and the recipe describe the lease and the manual path as they are | grep of AGENTS.md for the rule-2 and `just gc` lines | pre-merge |

## Steps

1. `checks/gc-lease.nix`: add subtests after the existing two.
   - "no log folder": `rm -rf /var/log/nix-gc`, start `nix-gc.service`; both
     units `Result=success`.
   - "no report on a skip": under a held lease, `/var/log/nix-gc/summary.log`
     does not appear.
   - "nix-gc-now": under a hold written as `systemd-run --unit=deploy-hold-t`
     with a matching `/run/lock/deploy-hold-t.who`, `nix-gc-now` exits 75 and
     prints the who line; after `systemctl stop`, it exits 0 and 10 generations remain.
   - "lock error": replace the lock file with a directory; `nix-gc.service`
     fails and both units show `Result=exit-code`; restore the file.

   → verify red on today's module:
   `nix build .#checks.x86_64-linux.gc-lease` fails in "no log folder".
   Deps: none
   Traps: never run GC on a host, only in the VM; `machine.fail` for
   `systemctl start` of a failing oneshot.
   Skills: none
2. `modules/storage/garbage-collection.nix` (whole file),
   `modules/nix/flake-settings.nix:21-30`, `hosts/p510/configuration.nix:327`.
   Make the spec's parts 1, 2 and 4 and the `nix-gc-now` part of 3. Delete the
   `#!/bin/bash` lines and the history comment, and fix the "Weekly" heading.
   → verify by `nix build .#checks.x86_64-linux.gc-lease` (all subtests pass),
   `nix eval` of each host's cleanup `ReadWritePaths`, and `just test-host p620`
   and `just test-host razer`. p510 is evaluated with `nix eval`, not built,
   without the owner's OK.
   Deps: 1
   Traps: `writeShellScriptBin` adds its own shebang; the `nix-gc` script is a
   NixOS `script` (runs with `set -e`); keep `SuccessExitStatus = [ 75 ]` on both.
   Skills: nixos-standards
3. `Justfile` `gc` recipe and `scripts/test-justfile-leases.py`: the new recipe
   and the `SELF_LEASED` rule.
   → verify by `python3 -I scripts/test-justfile-leases.py` (passes; red: the
   new rule fails on the old recipe), `just --dry-run gc razer`, and `just test-guards`.
   Deps: 2
   Traps: the coder guard and the bus guard match the recipe name `gc`; keep the
   name. Write the bus post best-effort, as `deploy-hold.sh` does.
   Skills: none
4. `AGENTS.md`: the rule-2 sentence about `nix-gc`, and a `just gc [HOST]` line
   under Commands. → verify by `grep -n "just gc" AGENTS.md` and
   `python3 -I scripts/test-rule-text.py`.
   Deps: 3
   Traps: lines of at most 120 characters; no line starting with an issue number.
   Skills: none

## Post-merge

1. Deploy p620 (`just quick-deploy p620`) and razer (`just deploy-via-p620 razer`).
   p510 only with the owner's OK.
2. `just gc razer` and `just gc p620`: exit 0, freed line printed, at most 10
   generations at or before the current one.
3. With a hold on razer (`./scripts/deploy-hold.sh razer -- sleep 60` in the
   background), `just gc razer` exits 75 and names the holder.

## Tests

- `nix build .#checks.x86_64-linux.gc-lease` → all subtests pass
- `python3 -I scripts/test-justfile-leases.py` → pass
- `just test-guards` → rc 0
- `just test-host p620`, `just test-host razer` → rc 0

## Rollback

Revert the merge and deploy. Nothing is migrated: the old log folders stay on
disk, and the option removal comes back with the revert.

## Deviations

None yet.

## Evidence

## Review triage
