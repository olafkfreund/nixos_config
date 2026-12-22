---
status: draft
issue: 3878
tiers:
  1: "standard — larger than 40 lines; behaviour-preserving, checked by comparing evaluated values"
  2: "light — one condition and two deleted lines, checked by evaluation"
  3: "standard — new timer that deletes a cache folder, checked by a script test and one real run"
reviewers:
  - codex # plan review, agent-team mode
  - codex (diff) # diff review by a provider other than the implementer
files:
  - home/development/productivity.nix
  - hosts/razer/configuration.nix
  - modules/nix/nix.nix
  - modules/nix/cache-prune.sh
  - modules/nix/cache-prune.test.sh
  - Justfile # run the new test with the other script tests, if that is where they are listed
  - .github/workflows/ci.yml # same reason
  - AGENTS.md # rule 2 exception for the new unit
  - docs/architecture/infrastructure-notes.md
  - plan/2026-12-22-3878-config-simplify.md
dependencies: []
---

# Plan: small simplifications and a scheduled Nix download cache prune

## Why

The 2026-12-22 config review found dead code in `productivity.nix`, settings on razer that never apply, and
Obsidian installed on p510 although that host turns it off. It also found the main cause of slow evaluation:
Nix writes one pack file per download into `~/.cache/nix/tarball-cache-v2` and never compacts them
(NixOS/nix 16396). On p620 that folder had 22,864 packs, and a full p620 evaluation used 307 s of CPU time,
against 113 s with a fresh cache. It was cleared by hand on p620 and razer on 2026-12-22 and will grow back.

## Proposed outcome

- **O1.** `productivity.nix` holds no code for tools that are switched off, and the user's packages, aliases,
  variables and files on p620 and razer are unchanged.
- **O2.** Obsidian and `quick-note` follow `features.programs.obsidian`, so p510 no longer gets them.
- **O3.** Razer's effective `max-jobs` and `cores` are unchanged after its overridden lines are gone.
- **O4.** Each week, a download cache with more than 2,000 pack files is removed for root and the owner, and a
  smaller one is left alone.
- **O5.** The scheduled prune runs successfully on p620 after the deploy.

## Design

- **productivity.nix.** Replace the private `cfg` switches (lines 11-93) and the seven `optional` lists (95-155)
  with the packages that are switched on. Delete the Taskwarrior, Timewarrior and Flameshot branches and the
  scripts only they use (158-342). Keep the outer `features.development.productivity` gate.
- **Obsidian.** Gate the package, `quick-note` and its help lines on `osConfig.features.programs.obsidian`.
- **razer.** Delete `max-jobs` and `cores` (`hosts/razer/configuration.nix:211-212`): they are `mkDefault`, and
  `modules/nix/nix.nix:43-44` sets both without it. `keep-outputs` and `keep-derivations` are effective
  settings and stay.
- **Cache prune.** One weekly system unit in `modules/nix/nix.nix` that runs `cache-prune.sh` over
  `/root/.cache/nix` and the owner's `~/.cache/nix`. For each: count the packs; above 2,000, rename the folder,
  then delete the renamed one, so no process sees a half-deleted cache. It exits early if root or the owner is
  running `nix`. Nix downloads again what it needs: 16 s for a small evaluation, about 3 minutes for a full one.
- The unit runs as root because it cleans two homes. `ProtectSystem = "strict"`, `NoNewPrivileges` and
  `ReadWritePaths` limited to the two cache folders; `DynamicUser` and `ProtectHome` cannot apply, so
  `AGENTS.md` rule 2 gets an exception.
- Rejected: `git multi-pack-index` or `repack`. A geometric repack of p620's cache had not finished after
  several minutes, and `repack -a -d` wipes this repository because it has no refs. Rejected: tmpfiles ageing,
  which deletes single packs and leaves a broken cache.
- Risk: an evaluation that starts during the rename can fail once; running it again works.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 same user environment on p620 and razer | evaluated packages, `shellAliases`, `sessionVariables` and file names identical before and after | pre-merge |
| O2 Obsidian follows the host setting | evaluated package names on p510 lack Obsidian, and p620 and razer keep it | pre-merge |
| O3 razer build settings unchanged | evaluated `nix.settings.max-jobs` and `cores` identical before and after | pre-merge |
| O4 large cache removed, small one kept | `cache-prune.test.sh` | pre-merge |
| O5 the unit runs on p620 | `cmd@p620: systemctl start nix-cache-prune.service && systemctl show -p Result nix-cache-prune.service` | post-merge |

## Steps

1. home/development/productivity.nix:11-684: simplify as in Design. Save the evaluated values named in O1
   first. → verify the before and after values for p620 and razer are identical.
   Deps: none
   Traps: keep every `mkDefault`; the daily dashboard file stays, without its disabled sections.
   Skills: home-manager
2. home/development/productivity.nix, hosts/razer/configuration.nix:211-212: gate Obsidian on the host setting
   and delete razer's two lines. → verify O2 and O3 by evaluation on all three hosts.
   Deps: 1
   Traps: p510 is evaluated only; `osConfig` must be an argument of the module.
   Skills: none
3. modules/nix/cache-prune.sh, its test, modules/nix/nix.nix, AGENTS.md and the infrastructure notes: add the
   weekly unit. → verify the test covers above and below the limit, a missing folder, and a running `nix`; then
   `just test-host p620` and `just test-host razer` build.
   Deps: none
   Traps: a `writeShellApplication` lists every tool it calls; the threshold is one constant, not an option.
   Skills: none

## Post-merge

1. Deploy p620 (`just p620`) and razer (`just deploy-via-p620 razer`). Ask the owner before p510.
2. Run O5 on p620.

## Tests

- `just check-syntax`, `just validate-quick`, `modules/nix/cache-prune.test.sh` → pass.
- `just test-host p620` and `just test-host razer` → build.

## Rollback

`git revert` the squash commit and deploy.

## Deviations

None yet.

## Evidence

## Review triage
