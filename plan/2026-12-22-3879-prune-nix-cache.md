---
status: approved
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

- **O1.** Root's cache, and that of every user whose service manager runs, is removed by the next weekly run once it
  has more than 2,000 packs. A user who is logged out without lingering gets it at the next login.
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
- A run during an evaluation can make that one evaluation fail. Running it again downloads what is missing, so it needs
  the network. This is accepted: renaming first keeps the moment short, and a check for running `nix` processes would
  not be a lock. The same clearing by hand on 2026-12-22 had no other effect.
- Rejected: `git gc` (slow on this many packs, and the cache keeps growing), deleting in place (an evaluation could see
  half a cache), one root unit for all users (root would follow paths a user can replace), a prune only at boot (these
  hosts run for weeks).

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a large cache is removed | VM test, for root and for a user | pre-merge |
| O2 a small or missing cache is fine | VM test: `Result=success` in both cases, the small cache unchanged | pre-merge |
| O3 root stays out of users' caches | VM test: inside root's unit a user's cache cannot be opened, while root's own large cache is pruned | pre-merge |
| O4 the timers are active | `list-timers` for root and for the owner on every host after the deploy; the VM test checks the same first | post-merge |

## Steps

1. modules/storage/garbage-collection.nix, checks/nix-cache-prune.nix (new), checks/default.nix: the script, both
   services, both timers and the VM test → verify by `nix build .#checks.x86_64-linux.nix-cache-prune -L`
   Deps: none
   Traps: start the real packaged units, with their sandbox, not the script. A path in `ReadWritePaths` that does not
   exist fails the unit with 226/NAMESPACE, so it needs the `-` prefix, and a missing `~/.cache` must work too.
   `ProtectSystem=strict` and a writable `~/.cache/nix` for the user unit; `ProtectHome=true` hides `/root` as well as
   `/home`, so root's unit uses `ProtectHome=tmpfs` with an optional writable bind of `/root/.cache/nix` only. The test
   must prove both sandboxes: from inside root's unit a user's file cannot be opened, and from inside the user unit
   writing a file beside the cache fails as read-only. Test exactly 2,000 packs (kept) and 2,001 (removed), a run
   started by the timer, and a leftover renamed folder. Hardening otherwise as `nix-generation-cleanup`. The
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

- Root's unit sets `HOME=/root` and uses `BindPaths` for its cache.
- The user unit also needs `ReadOnlyPaths=%h`: `ProtectSystem=strict` leaves the home directory writable there.
- The folder being deleted has one fixed name, so that nothing else with a similar name is ever removed.

## Evidence

- 1: e56d106c8
- 1: `nix build .#checks.x86_64-linux.nix-cache-prune -L` → rc 0
- 1: `the same test with the symlink check removed` → fails in the symlink case, as it should
- 2: `markdownlint AGENTS.md docs/architecture/infrastructure-notes.md` → rc 0
- O1: `nix build .#checks.x86_64-linux.nix-cache-prune -L` → 2,001 packs removed for root and for a user
- O2: `nix build .#checks.x86_64-linux.nix-cache-prune -L` → 2,000 packs and a missing cache kept, Result=success
- O3: `nix build .#checks.x86_64-linux.nix-cache-prune -L` → the user's cache is not visible in root's unit
- O1: `just test-host p620` → rc 0
- O1: `just test-host razer` → rc 0

## Review triage

- codex r1: 5 findings
- codex r1 F1 [blocker] no scheduler for a logged-out user => fixed (plan/2026-12-22-3879-prune-nix-cache.md)
- codex r1 F2 [blocker] a retry needs the network, and the task is heavy => fixed (plan/2026-12-22-3879-prune-nix-cache.md)
- codex r1 F3 [blocker] the O3 test permits a false pass => fixed (plan/2026-12-22-3879-prune-nix-cache.md)
- codex r1 F4 the user sandbox needs an enforcement check => fixed (plan/2026-12-22-3879-prune-nix-cache.md)
- codex r1 F5 O4 is only proven after the deploy => fixed (plan/2026-12-22-3879-prune-nix-cache.md)
- codex-diff r1: 4 findings
- codex-diff r1 F1 [blocker] a link at /root/.cache could aim root at another home => rejected: only root can make it
- codex-diff r1 F2 [blocker] cleanup matches any name with the prefix => fixed (38329c501)
- codex-diff r1 F3 a linked objects folder is counted => fixed (e56d106c8)
- codex-diff r1 F4 the root symlink test had a target the unit cannot see => fixed (38329c501)
