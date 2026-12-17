---
status: approved
issue: 3812
intent: intent/2026-12-17-3812-gc-first-enable.md
---

# Spec: GC is safe to enable, and the manual GC does what it says

## Owner decisions

The intent was approved on 2026-12-17 without answers to its open questions, so
these use the recommended defaults. Change them before approving this spec if
you want otherwise.

1. `aggressiveCleanup` is removed (only p510 sets it, to false).
2. The 14-day age rule stays: a host idle for two weeks keeps only its current system.
3. The GC log files go; the journal is the only log.

## Design

Research by Fable, Codex and agy (read-only, same brief, 2026-12-17) agreed on
the core of this design.

### 1. The cleanup writes no files (O1)

`modules/storage/garbage-collection.nix`:

- `nix-generation-cleanup` logs to the journal only. Delete the `LOG_FILE`,
  `LOG_DIR`, `mkdir` and `exec > >(tee …)` lines, and drop `/var/log/nix-gc`
  from `ReadWritePaths`, which becomes `[ "/nix/var/nix/profiles" "/run/lock" ]`.
  With no path under `/var/log` in the sandbox, a host without the folder cannot
  hit 226/NAMESPACE.
- Delete the `tmpfiles.rules` entry for `/var/log/nix-gc`. Existing folders on
  p620, razer and p510 stay; nothing reads them.
- `nix-gc`: delete the `postStop` report and the `journal+console` output. The
  journal already holds `nix-collect-garbage`'s "N store paths deleted, X freed"
  line, and a skipped or failed run then writes no report (O2).

### 2. Skip only on a held lease (O2, O4)

In both lock checks, the cleanup's script and `nix-gc`'s script in
`modules/nix/flake-settings.nix`, use `flock -n -E 200 9`. Exit 200 (lease
held) becomes the documented skip, 75. Any other `flock` failure exits 1, and
the unit fails. Opening the lock file is already fatal: a failed `exec 9>` ends
the script with 1.

The timer is unchanged. `Persistent=true` stays, so razer catches up after
sleep. A catch-up that fires during a leased switch skips in both units and
counts as success. The next daily run collects.

### 3. One manual path: `nix-gc-now` and `just gc [HOST]` (O3)

- `nix-gc-now` (on every host with the module):
  1. Run `sudo systemctl start nix-gc.service`. This is synchronous; it pulls in
     `nix-generation-cleanup` first.
  2. Read `ExecMainStatus` of both units. If either is 75, print
     "skipped: HOST's deploy lease is held", the holder files
     (`/run/lock/deploy-hold-*.who` of active holds), or "a holder that writes no
     file (guarded upgrade or agent-deploy)", and exit 75.
  3. Otherwise print the GC's "freed" line from the journal and exit 0.
  4. A failed start exits non-zero as before.

  Delete the `sleep 2`, the `systemctl status` call and the `#!/bin/bash` lines
  inside `writeShellScriptBin`.
- `just gc HOST=""` (Justfile): a bash recipe.
  1. Default `HOST` to `$(hostname)`.
  2. Post "gc start on HOST" to `#agents` (best effort, as `deploy-hold.sh` does).
  3. Run `nix-gc-now`, locally or over `ssh HOST`.
  4. Post the end with its exit code, and exit with it.

  It does not wrap the run in `deploy-hold.sh`: the units take the lease
  themselves, and an outer hold makes them skip. That was the 3810 no-op. It
  also stops running `nix-collect-garbage --delete-old`, so `keepGenerations` is
  kept.
- `scripts/test-justfile-leases.py`: `gc` moves from the deploy-hold list to a
  new `SELF_LEASED` set. Such a recipe must call `nix-gc-now` and must not
  contain `deploy-hold.sh` or `nix-collect-garbage`.

### 4. Remove `aggressiveCleanup`

Delete the option, the `mkIf (!cfg.aggressiveCleanup)` around the cleanup, and
`aggressiveCleanup = false;` in `hosts/p510/configuration.nix`. Delete the
history comment at the cleanup's `wantedBy` and fix "Weekly" in its heading.

### 5. Docs (O5)

- AGENTS.md rule 2: say that nixpkgs' `nix-gc` keeps its upstream unit
  unhardened but takes the deploy lease through its script (3784).
- AGENTS.md, Commands: add `just gc [HOST]`. It runs the host's GC units, which
  take the lease themselves; never wrap them in `deploy-hold.sh`.
- The `gc` recipe's comment says the same.

## Alternatives rejected

- **`LogsDirectory = "nix-gc"`** (all three researchers' first answer): fixes
  the race, but keeps log files that duplicate the journal and never rotate.
  With decision 3 no folder is needed.
- **`ReadWritePaths = [ "-/var/log/nix-gc" ]`:** starts, but the first run cannot
  write its log.
- **Ordering after `systemd-tmpfiles-resetup`:** a boot unit; it does not order a
  switch.
- **`Persistent=false` or a randomized delay:** razer would rarely collect, or
  still sometimes collide.
- **Wrapping the units in `deploy-hold.sh`, or passing `DEPLOY_HOLD_UNIT` to
  them:** an outer hold makes them skip, and `systemctl start` carries no caller
  environment.
- **`flock -w` (wait):** a 12-hour guarded-upgrade hold would leave the unit
  activating for hours.

## Risks

- **Between the cleanup and `nix-gc`**, the lease is free for a moment. A deploy
  can take it, and then `nix-gc` skips. `nix-gc-now` reports that as 75; the
  timer collects next day.
- **`just gc HOST` over ssh** needs `nix-gc-now` on HOST, so it works only after
  that host has this change deployed. It needs passwordless sudo, which all
  three hosts have.
- **Removing an option** breaks any config that sets it. Only p510 does, and that
  line goes in the same commit.
- **Logs:** the old `summary.log` and `generation-cleanup.log` stay on disk
  unused. Only the journal holds new runs.
- **p510** is deployed only with the owner's OK.

## Verification

- **O1:**
  - In the `gc-lease` VM check, a new subtest removes `/var/log/nix-gc` and
    starts `nix-gc.service`; both units succeed.
  - `nix eval` of each host's cleanup `ReadWritePaths` has no `/var/log` path.
  - The red check: the same subtest fails on main with 226/NAMESPACE.
- **O2:**
  - The existing held-lease subtest still passes: both units exit 75 and keep
    every generation.
  - New: `/var/log/nix-gc/summary.log` is not written, and the unit has no
    `postStop`.
- **O3:**
  - VM subtest: `nix-gc-now` exits 75 under a held lease and names the holder,
    then exits 0 once the lease is free, leaving 10 generations.
  - `test-justfile-leases.py` passes, and fails when `gc` uses `deploy-hold.sh`.
  - Post-merge: `just gc razer` exits 0 and prints the freed line. A
    `just gc razer` during a hold exits 75 with the holder.
- **O4:** VM subtest: with the lock path replaced by a directory, `nix-gc` and the
  cleanup end with `Result=exit-code`, not success.
- **O5:** grep AGENTS.md for the corrected rule-2 line and the `just gc` line.
