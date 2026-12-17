---
status: approved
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
  unit's `ExecMainStatus` is 75; it exits 1 when either unit's `Result` is not
  `success` (the cleanup is only `Wants=`, so its failure does not fail the start).
  Otherwise it prints this run's freed line and exits 0.
- `just gc HOST=""` posts start and end to `#agents` (best effort) and runs
  `nix-gc-now` locally or over ssh, with no `deploy-hold.sh` and no
  `nix-collect-garbage`. `test-justfile-leases.py` gets a `SELF_LEASED = {"gc"}` rule.
- AGENTS.md: rule 2 says `nix-gc` takes the lease through its script; Commands
  adds `just gc [HOST]`.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the first switch that enables the module succeeds and the cleanup runs | `gc-lease` VM subtest: no `/var/log/nix-gc`, both units exit 0 and the folder is not made again (red on main) | pre-merge |
| O2 a GC catch-up during a leased deploy skips without failing and writes no report | `gc-lease` held-lease subtest: both exit 75, Result success, `nix-gc` has no ExecStopPost, no summary.log | pre-merge |
| O3 `just gc [HOST]` keeps keepGenerations and exits non-zero naming the holder on a skip | `gc-lease` subtests for `nix-gc-now` (75 with holder; 1 on a cleanup failure; 0, freed line, 12 to 10 generations); `test-justfile-leases.py`; `just gc razer` after the deploy | post-merge |
| O4 a lock error fails the unit instead of passing as a skip | `gc-lease` subtests: lock path is a directory, both units Result exit-code; both built scripts use `flock -n -E 200` | pre-merge |
| O5 AGENTS.md and the recipe describe the lease and the manual path as they are | three separate greps: AGENTS.md rule 2, AGENTS.md `just gc`, the `gc` recipe comment | pre-merge |

## Steps

1. `checks/gc-lease.nix`: extend the held-lease subtest and add subtests after
   the existing two.
   - Held-lease subtest (existing): also assert `show("nix-gc", "ExecStopPost") == ""`
     and that `/var/log/nix-gc/summary.log` does not exist (remove it first).
   - "no log folder": `rm -rf /var/log/nix-gc`, `fixture()`, start
     `nix-gc.service`; both units `ExecMainStatus == "0"`, 10 generations, and
     `/var/log/nix-gc` does not exist afterwards.
   - "nix-gc-now":
     - `before = fixture()`.
     - Hold the lease with `systemd-run --unit=deploy-hold-t flock LOCK sleep infinity`.
       Wait until `flock -n LOCK true` fails, as the existing test does, then
       write `/run/lock/deploy-hold-t.who`.
     - `nix-gc-now` exits 75, prints the who line, and `gens() == before`.
     - Remove the `.who`: it exits 75 and prints the no-holder-file message.
     - Stop the hold: it exits 0, prints a "freed" line, and `gens() == 10`.
   - "cleanup failure": `fixture()`, then a runtime drop-in
     `/run/systemd/system/nix-generation-cleanup.service.d/fail.conf` with an
     empty `ExecStart=` and `ExecStart=/bin/sh -c 'exit 1'`, then `daemon-reload`.
     `nix-gc-now` exits 1. Remove the drop-in and `daemon-reload` again.
   - "lock error":
     - Replace the lock file with a directory. `systemctl start nix-gc.service`
       fails, and both units show `Result=exit-code`. Restore the file.
     - Assert that both units' built scripts contain `flock -n -E 200`.
     - A non-contention `flock` failure cannot be produced from outside once the
       open succeeds. So the `-E` handling is checked by its text, and the open
       failure by behaviour.

   → verify red on today's module:
   `nix build .#checks.x86_64-linux.gc-lease` fails in the held-lease subtest
   (ExecStopPost is set) or in "no log folder".
   Deps: none
   Traps: never run GC on a host, only in the VM; `machine.fail` for
   `systemctl start` of a failing oneshot; stop every hold before the next subtest.
   Skills: none
2. `modules/storage/garbage-collection.nix` (whole file),
   `modules/nix/flake-settings.nix:21-30`, `hosts/p510/configuration.nix:327`.
   Make the spec's parts 1, 2 and 4, and `nix-gc-now` as described above. Delete
   the `#!/bin/bash` lines, the history comment and the `PROFILE and LOG_DIR`
   comment, and fix the "Weekly" heading.
   → verify by `nix build .#checks.x86_64-linux.gc-lease` (all subtests pass),
   `nix eval` of each host's cleanup `ReadWritePaths`, and `just test-host p620`
   and `just test-host razer`. p510 is evaluated with `nix eval`, not built,
   without the owner's OK.
   Deps: 1
   Traps:
   - `writeShellScriptBin` adds its own shebang.
   - Both lock scripts run under `set -e`, so write
     `rc=0; flock -n -E 200 9 || rc=$?`, then map 200 to 75 and anything else to 1.
   - Keep `SuccessExitStatus = [ 75 ]` on both units.
   - In `nix-gc-now`, read the freed line with
     `sudo journalctl _SYSTEMD_INVOCATION_ID=<nix-gc InvocationID>`, plus `|| true`.
   - In the `.who` loop, use `if systemctl is-active …; then …; fi`, not `&&`.
   Skills: nixos-standards
3. `Justfile` `gc` recipe and `scripts/test-justfile-leases.py`.
   - The recipe's comment says the units take the lease themselves and must
     never be wrapped in `deploy-hold.sh`.
   - The recipe captures `nix-gc-now`'s exit code (`rc=0; … || rc=$?`), posts the
     end, then exits with that code.
   - `SELF_LEASED = {"gc"}`: a self-leased recipe's non-comment lines must call
     `nix-gc-now` and contain neither `deploy-hold.sh` nor `nix-collect-garbage`.
     `gc` leaves `DISRUPTIVE`, and a delegating recipe may call a self-leased one.

   → verify by `python3 -I scripts/test-justfile-leases.py` (passes; red: the
   new rule fails on the old recipe), `just --dry-run gc razer`, and `just test-guards`.
   Deps: 2
   Traps: the coder guard and the bus guard match the recipe name `gc`; keep the
   name. The bus post is best-effort, as in `deploy-hold.sh`.
   Skills: none
4. `AGENTS.md`: the rule-2 sentence about `nix-gc`, and a `just gc [HOST]` line
   under Commands. → verify by
   `grep -n "takes the deploy lease through its script" AGENTS.md`,
   `grep -n "just gc" AGENTS.md`, and `python3 -I scripts/test-rule-text.py`.
   Deps: 3
   Traps: lines of at most 120 characters; no line starting with an issue number.
   Skills: none

## Post-merge

1. Deploy p620 (`just quick-deploy p620`) and razer (`just deploy-via-p620 razer`).
   p510 only with the owner's OK.
2. `just gc razer` and `just gc p620`: exit 0, freed line printed, at most 10
   generations at or before the current one.
3. Start a hold on razer in the background
   (`./scripts/deploy-hold.sh razer -- sleep 120`), and wait until
   `ssh razer flock -n /run/lock/nixos-deploy.lock true` fails. Then
   `just gc razer` exits 75 and names the holder.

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

- 1 red: `nix build .#checks.x86_64-linux.gc-lease` → on today's module: AssertionError, nix-gc ExecStopPost is nix-gc-post-stop

- 1: `nix build .#checks.x86_64-linux.gc-lease` → all 6 subtests pass after step 2
- 2: `nix build .#checks.x86_64-linux.gc-lease` → rc 0, 6 subtests finished
- 2: `nix eval` of p620 nix-generation-cleanup ReadWritePaths → ["/nix/var/nix/profiles","/run/lock"]
- 2 red: `nix build .#checks.x86_64-linux.gc-lease` → on today's module: AssertionError, nix-gc ExecStopPost is nix-gc-post-stop
- O1: `nix build .#checks.x86_64-linux.gc-lease` → "no log folder" subtest passes: both units exit 0, no folder made
- O2: `nix build .#checks.x86_64-linux.gc-lease` → held-lease subtest: both exit 75, no ExecStopPost, no summary.log
- O4: `nix build .#checks.x86_64-linux.gc-lease` → lock error: both units fail; both use flock -n -E 200
- 3: `python3 -I scripts/test-justfile-leases.py` → ok: 12 disruptive recipes each take one lease
- 3: `just test-guards` → rc 0
- 3 red: `python3 -I scripts/test-justfile-leases.py` → old recipe: FAIL gc: does not run nix-gc-now
- 2: `just test-host p620` → rc 0
- 4: `grep -n "takes the deploy lease through its" AGENTS.md` → line 53 (rule 2)
- 4: `python3 -I scripts/test-rule-text.py` → ok: rule text agrees in 4 files
- O5: `grep -n "just gc" AGENTS.md` → line 160, the Commands entry
- O5: `grep -n "never wrap this in deploy-hold.sh" Justfile` → line 402, the gc recipe comment
- 2: `just test-host razer` → rc 0
- 4: `grep -n "takes the deploy lease through its script" AGENTS.md` → line 54 after the rewrap
- 3: `just gc 'a$(id)'` → gc: not a host name, exit 2

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] nix-gc-now reports success when only the cleanup failed => fixed (bc0c37f49)
- codex-plan r1 F2 [blocker] the directory case fails before flock, so it does not test -E => fixed (bc0c37f49)
- codex-plan r1 F3 [blocker] the nix-gc-now subtest starts at 10 generations => fixed (bc0c37f49)
- codex-plan r1 F4 [blocker] the holds must be proven held before nix-gc-now runs => fixed (bc0c37f49)
- codex-plan r1 F5 assert no ExecStopPost, not only the missing log file => fixed (bc0c37f49)
- codex-plan r1 F6 the recipe comment and three separate O5 greps => fixed (bc0c37f49)
- agy-plan r1: 7 findings
- agy-plan r1 F1 [blocker] the lock-error subtest is green on main and skips -E => fixed (bc0c37f49)
- agy-plan r1 F2 [blocker] no fixture before nix-gc-now; check ExecMainStatus 0 => fixed (bc0c37f49)
- agy-plan r1 F3 [blocker] nix-gc-now exits 0 when the cleanup failed => fixed (bc0c37f49)
- agy-plan r1 F4 a 3772 test may read LOG_DIR => rejected: 3772's test was a manual run, nothing reads it
- agy-plan r1 F5 the no-report subtest depends on order and omits ExecStopPost => fixed (bc0c37f49)
- agy-plan r1 F6 set -e traps in flock -E, the journal read and the .who loop => fixed (bc0c37f49)
- agy-plan r1 F7 just gc exit-code capture and comment filtering in the lease test => fixed (bc0c37f49)
- codex-diff r1: 5 findings
- codex-diff r1 F1 status reads can mix two overlapping GC runs => rejected: the lease guards the collection itself
- codex-diff r1 F2 HOST is interpolated into bash => fixed (06954059e)
- codex-diff r1 F3 a hold ending mid-read prints a blank holder => fixed (06954059e)
- codex-diff r1 F4 the lease rule accepts any mention of nix-gc-now => fixed (06954059e)
- codex-diff r1 F5 the rule-2 phrase spans two lines => fixed (06954059e)
