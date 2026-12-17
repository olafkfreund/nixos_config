---
status: approved
issue: 3810
tiers:
  1: "light — two settings in one host file, checked by evaluation and a build"
reviewers:
  - "codex (diff) — agent-team diff review by a fresh run, given only the plan, the diff and the reviewer contract"
files:
  - plan/2026-12-17-3810-razer-generations.md
  - hosts/razer/configuration.nix
dependencies: []
---

# Plan: bound razer's system generations

## Why

razer kept 171 system generations on 2026-12-17, the oldest from 2026-11-29, and
its `/` is at 86% (133G free). Unlike p620 (3779) and p510 (3772), razer does not
enable `storage.garbageCollection`, so only the weekly `--delete-older-than 14d`
GC runs (last 2026-12-14). On a host deployed several times a day the age rule
cannot bound the count.

## Proposed outcome

- **O1.** razer keeps at most 10 system generations up to the current one, plus
  any newer than the current one (after a rollback).
- **O2.** razer runs that cleanup and the GC daily, and the first run frees space.

## Design

Copy p620's setting. In `hosts/razer/configuration.nix`:

- `storage.garbageCollection = { enable = true; keepGenerations = 10; };`
  The module is already imported on razer (through `modules/performance.nix`)
  and is off. Enabling it adds `nix-generation-cleanup` (runs with
  `nix-gc.service`, `nix-env --delete-generations +10`, under the deploy lease
  since 3784) and the GC report.
- `nix.gc.dates = lib.mkForce "daily"`: `modules/nix/flake-settings.nix` sets
  `"weekly"` at normal priority, so a plain value would conflict.

10, as on p620: razer is deployed from p620 several times a day by agents and
the guarded upgrade, so it keeps a working day of rollback points.

Rejected:

- Enabling the module for every host in a shared file: all three hosts now set
  it, but each with its own count; a shared default is a separate change.
- A shorter age rule alone: it cannot bound the count.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 razer keeps at most 10 generations up to the current one | `nix eval` of razer: keepGenerations 10 and the cleanup unit's script runs `--delete-generations +10` | pre-merge |
| O2 razer cleans daily and the first run frees space | `nix eval` of razer: the nix-gc timer's OnCalendar is only daily; after the deploy, one nix-gc run under the lease leaves at most 10 generations and `df /` drops | post-merge |

## Steps

1. `hosts/razer/configuration.nix`, with the other host settings near the end:
   add `storage.garbageCollection` (enable, keepGenerations 10) and
   `nix.gc.dates = lib.mkForce "daily"`, with a one-line comment naming 3810.
   → verify by `nix eval` of `storage.garbageCollection.keepGenerations` and
   `systemd.timers.nix-gc.timerConfig.OnCalendar`, and `just test-host razer`.
   Deps: none
   Traps: `lib` is already in the file's arguments; no GC or deploy outside the
   lease.
   Skills: none

## Post-merge

1. Pull main and deploy razer (`just deploy-via-p620 razer`, which takes the lease).
2. Run the GC once under razer's lease:
   `DEPLOY_HOLD_LABEL=nix-gc-3810 ./scripts/deploy-hold.sh razer -- ssh razer sudo systemctl start nix-gc.service`
   from p620,
   then check that `nix-generation-cleanup` succeeded, at most 10 generations
   remain, the timer says daily, and `df -h /` is lower than 86%.

## Tests

- `nix eval .#nixosConfigurations.razer.config.storage.garbageCollection.keepGenerations` → 10
- `nix eval --json .#nixosConfigurations.razer.config.systemd.timers.nix-gc.timerConfig.OnCalendar` → ["daily"]
- `just test-host razer` → rc 0

## Rollback

Revert the commit and deploy razer. Deleted generations do not come back, but
the current system and the 9 before it are kept.

## Deviations

None yet.

## Evidence

- 1: `nix eval .#nixosConfigurations.razer.config.storage.garbageCollection.keepGenerations` → 10
- 1: `just test-host razer` → rc 0
- O1: `grep -o "delete-generations +[0-9]*" <razer nix-generation-cleanup ExecStart>` → delete-generations +10
- O2: `nix eval --json .#nixosConfigurations.razer.config.systemd.timers.nix-gc.timerConfig.OnCalendar` → ["daily"]

## Review triage

- codex-diff r1: 2 findings
- codex-diff r1 F1 count generations at or before the current one => rejected: the post-merge check counts that way
- codex-diff r1 F2 compare free space with a baseline taken just before the GC => rejected: the post-merge run does so
