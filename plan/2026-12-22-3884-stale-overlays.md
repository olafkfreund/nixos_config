---
status: approved
issue: 3884
tiers:
  1: "standard — deletions in five files; each stock package is already built by nixpkgs, checked by builds"
  2: "light — two doc tables, checked by markdownlint"
reviewers:
  - codex # plan review, agent-team mode
  - codex (diff) # diff review by a provider other than the implementer
files:
  - overlays/cmake-compat.nix
  - overlays/python-compat.nix
  - overlays/upstream-fixes.nix
  - overlays/default.nix
  - modules/services/system/default.nix
  - README.md
  - docs/architecture/overlays.md
  - plan/2026-12-22-3884-stale-overlays.md
dependencies: []
---

# Plan: remove package overrides that nixpkgs no longer needs

## Why

The overlays carry about 45 overrides that work around nixpkgs build failures. An overridden package never matches
the public cache, so each update builds it, and what depends on it, on p620. On 2026-12-22 the stock version of
every override removed below was compared at our locked nixpkgs: each stock package is either already on
cache.nixos.org, or identical to ours, which means the override does nothing.

## Proposed outcome

- **O1.** p620, razer and p510 evaluate, and p620 and razer build, without the overrides listed in Design.
- **O2.** The first group in Design comes from cache.nixos.org, the second is unchanged, and p620's system has fewer
  store paths that are not on that cache than the 1,844 of 6,541 it has today.
- **O3.** After the deploy, p620 and razer have no failed units, and on p620 ollama answers, Azure CLI loads its
  k8s extension, and devmon runs. Mounting a real USB stick is not tested.

## Design

- **Removed, stock is cached:** azure-cli, its k8s-extension, fabric, reuse, mkdocs-literate-nav, pyopenjtalk-plus,
  langfuse, optuna, cheetah3, torchcodec, click-threading, frictionless, plotly, wandb, rewaita, goobook, ollama,
  ollama-rocm, udevil, all of `cmake-compat.nix` (clblast, cld2, ctranslate2, birdtray, allegro,
  ltrace, mu, cxxopts, pamixer), and the `dontCargoUseSystemLibs` entries for lan-mouse, newsflash,
  rustdesk-flutter, slumber, taskwarrior3, termusic, topgrade, viddy and voxtype.
- **Removed, already without effect** (same output path as stock): typescript-language-server, opencode, obsidian,
  language-docker, spdx, pywal16, better-adb-sync, hplip, mcp-proxy (stock already uses mcp 1.x).
- **Removed, nothing uses it:** the empty `python311.doc`. The stock documentation attribute comes back.
- **Kept:**
  - playerctl, gnome-keyring, quickshell: our own patches and additions.
  - litellm with `expression`, arr-suite-mcp on mcp 1.x: they need the change to run.
  - gtksourceview5: Stylix patches it, so it is always built here, and its tests hang on p510.
  - aggregateModules: NixOS/nixpkgs 575192 is still open.
  - ollama-cuda: unfree, so nixpkgs never builds it and the cache says nothing about its tests.
  - splashboard: our own package, not in nixpkgs.
  - gnome-shell: Stylix adds the patch our filter strips, so it is still needed and always built here.
  - SABnzbd's own cheetah3 setting in `hosts/p510/nixos/plex.nix:68-79`.
- **Out of scope**, because they add or change software: agent-mcp, fastmcp4, citrix-workspace, agent-guard,
  custom-packages and the flake-input overlays.
- Rejected: version-gating each entry. The entries are not needed at this lock, and git keeps them.
- Risk: a later nixpkgs update breaks one again. The nightly test build catches that before a deploy, and the entry
  can come back from git.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 hosts evaluate and build | evaluation of all three hosts, `just test-host p620` and `just test-host razer` | pre-merge |
| O2 fewer packages built here | narinfo lookup of each package in the first group, equal output paths for the second, and a lookup of p620's whole closure before and after | pre-merge |
| O3 services work after the deploy | failed units on both hosts, one ollama reply, `az k8s-extension --help`, and the devmon user unit active on p620 | post-merge |

## Steps

1. overlays/upstream-fixes.nix, overlays/python-compat.nix, overlays/cmake-compat.nix, overlays/default.nix,
   modules/services/system/default.nix:1-7: remove the overrides listed in Design; delete `cmake-compat.nix` and its
   import. → verify O1 and O2.
   Deps: none
   Traps: `mcp1Python3Packages` stays for arr-suite-mcp; `python314.override` is in two files and both sets
   apply, so remove both; correct the comment of the kept gnome-shell filter; p510 is evaluated only.
   Skills: none
2. README.md:39-40, docs/architecture/overlays.md:19: drop `cmake-compat.nix`. → verify markdownlint and that no
   doc names the deleted file.
   Deps: 1
   Traps: pre-push markdownlint checks whole files.
   Skills: none

## Post-merge

1. Deploy p620 (`just p620`) and razer (`just deploy-via-p620 razer`). Ask the owner before p510.
2. Check O3.

## Tests

- `just check-syntax`, `just validate-quick` → pass.
- `just test-host p620` and `just test-host razer` → build.

## Rollback

`git revert` the squash commit and deploy, or restore the one entry that is needed.

## Deviations

None yet.

## Evidence

- 1: `just test-host p620, just test-host razer` → both exit 0
- 1: `nix build rewaita newsflash` → both build with the theme-patched gtksourceview5
- 2: `markdownlint-cli2 README.md docs/architecture/overlays.md` → 0 errors, no doc names cmake-compat.nix
- O1: `nix eval toplevel.drvPath on p620, razer and p510` → exit 0 on all three
- O2: `compare 62 packages with stock nixpkgs` → 53 equal stock; the rest are kept or use a theme-patched library
- O2: `narinfo lookup of p620's closure` → 6537 paths, 1813 not cached, was 6541 and 1844

## Review triage

- codex r1: 7 findings
- codex r1 F1 [blocker] cache check and no-op check mixed up => fixed (f65cac676)
- codex r1 F2 python311.doc is not a no-op => fixed (f65cac676)
- codex r1 F3 name the p510 cheetah3 setting that stays => fixed (f65cac676)
- codex r1 F4 az version and devmon status prove too little => fixed (f65cac676)
- codex r1 F5 both python314 override sets apply => fixed (f65cac676)
- codex r1 F6 mark the other overlays as out of scope => fixed (f65cac676)
- codex r1 F7 the GNOME patch is not from nixpkgs => fixed (f65cac676)
- codex-diff r1: 0 findings
