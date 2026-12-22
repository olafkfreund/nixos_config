---
status: draft
issue: 3879
coders:
  1: agy # independent of the other tasks, passes its own VM check, and agy scouted the design
tiers:
  1: "standard — one small script and four units, with a new VM test"
  2: "light — documentation only"
reviewers:
  - codex # plan review
  - codex (diff) # a provider other than the implementer
files:
  - modules/storage/garbage-collection.nix
  - checks/nix-cache-prune.nix # new: the VM test
  - checks/default.nix
  - AGENTS.md # the hardening exceptions list
  - docs/architecture/infrastructure-notes.md
  - plan/2026-12-22-3879-prune-nix-cache.md
dependencies: []
---

# Plan: prune Nix's download cache on a schedule

## Why

Nix writes one pack file per download into `~/.cache/nix/tarball-cache-v2` and never merges them (NixOS/nix 16396).
On p620 the owner's cache reached 22,864 packs, and one evaluation then used 307 s of CPU instead of 113 s. It was
cleared by hand on 2026-12-22. Hours later it already held 331 packs.

## Proposed outcome

- **O1.** Every user's and root's cache with more than 2,000 packs is removed within a week, without anyone acting.
- **O2.** A cache below the limit is not touched, and a missing cache is not an error.
- **O3.** Root never opens or deletes anything in a user's cache.
- **O4.** The timers are active on every host, with a next run set.

## Design

- One script in `modules/storage/garbage-collection.nix`, behind the existing `storage.garbageCollection.enable`:
  count `*.pack` in `objects/pack`; at 2,000 or fewer, stop. Above it, rename the folder to a new name beside it, then
  delete the renamed one. It first deletes renamed folders that an interrupted run left behind.
- It runs as two units of the same name, `nix-cache-prune`: a system service for root's own cache, and a systemd
  **user** service (`systemd.user.services`), which every user's own service manager runs for that user's cache.
- Weekly, `Persistent = true`, with a random delay of up to one hour.
- A run during an evaluation can make that one evaluation fail; running it again works. This is accepted: renaming
  first keeps the moment short, and a check for running `nix` processes would not be a lock.
- Rejected: `git gc` (slow on this many packs, and the cache keeps growing), deleting in place (an evaluation could see
  half a cache), one root unit for all users (root would follow paths a user can replace), a prune only at boot (these
  hosts run for weeks).

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a large cache is removed | VM test, for root and for a user | pre-merge |
| O2 a small or missing cache is fine | VM test: `Result=success` in both cases, the small cache unchanged | pre-merge |
| O3 root stays out of users' caches | VM test: root's run leaves a user's large cache in place | pre-merge |
| O4 the timers are active | VM test: next run set for both; after the deploy, `list-timers` on every host | pre-merge |

## Steps

1. modules/storage/garbage-collection.nix, checks/nix-cache-prune.nix (new), checks/default.nix: the script, both
   services, both timers and the VM test → verify by `nix build .#checks.x86_64-linux.nix-cache-prune -L`
   Deps: none
   Traps: start the real packaged units, with their sandbox, not the script. A path in `ReadWritePaths` that does not
   exist fails the unit with 226/NAMESPACE, so it needs the `-` prefix, and a missing `~/.cache` must work too.
   `ProtectSystem=strict` and a writable `~/.cache/nix` for the user unit; `ProtectHome=true` hides `/root` as well as
   `/home`, so root's unit needs an exception for its cache. Hardening otherwise as `nix-generation-cleanup`. The
   test's user needs lingering for a user manager. Follow a symlink named `tarball-cache-v2` nowhere: treat it as
   nothing to do. Never run the script on a host.
   Skills: none
2. AGENTS.md:46-65 and docs/architecture/infrastructure-notes.md: add `nix-cache-prune` to the exceptions with its
   reason (each user's own files, and root's own), and one bullet that says when it runs → verify by markdownlint
   Deps: 1
   Traps: 120 characters per line.
   Skills: none

## Post-merge

1. Deploy with the batch, then check both timers on every host.

## Tests

`just check-syntax`, the VM test, `just test-host p620` and `just test-host razer`.

## Rollback

Revert the commit and deploy. The cache itself needs no rollback: Nix downloads again what it needs.

## Deviations

None yet.

## Evidence

None yet.

## Review triage

None yet.
