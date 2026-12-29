---
status: approved
issue: 3992
tiers:
  1: "light — overlay entries and one attribute, with a build as check"
  2: "light — one line removed from a package list"
  3: "light — one overlay entry and a lock entry, with a run of devenv as check"
  4: "light — no edit, two full builds"
reviewers:
  - codex (diff) # agent-team diff review
files:
  - plan/2026-12-28-3992-packages-new-nixpkgs.md
  - overlays/upstream-fixes.nix
  - overlays/default.nix
  - pkgs/rescreenshot-mcp/default.nix
  - hosts/common/nixos/omarchy-voice-pkgs.nix
  - hosts/razer/configuration.nix
  - pkgs/aurynk/default.nix
  - modules/development/cargo.nix
  - flake.nix
  - flake.lock
dependencies:
  - flake.nix
  - flake.lock
---

# Plan: p620 and razer build with nixpkgs 08188e72

## Why

The daily flake update (#3960) does not build p620 or razer. Seven packages and `devenv` fail with nixpkgs `08188e72`.
GitHub's checks do not see it, because they only evaluate. Most of the failures are not fixed in newer nixpkgs either,
so every daily update would fail in the same way.

## Proposed outcome

- **O1.** p620 and razer build completely with the daily update.
- **O2.** `devenv` 2.4.0 works after the update: it downloads its inputs instead of hanging.
- **O3.** All affected tools stay installed, except `cargo-ui`.

## Design

- `buku`, `awsume`, `better-adb-sync` and `proton-vpn` get `dontCheckPythonMetadata = true` in
  `overlays/upstream-fixes.nix`. nixpkgs does the same for `buku` (NixOS/nixpkgs#608405). Our own `aurynk` gets it in
  its package file.
- `material-color-utilities` gets `packaging` as a build input, which the `wheel` module now needs.
- `cargo-ui` is dropped from `modules/development/cargo.nix`. Its generated interface code does not compile with the new
  Rust, in at least five places. A repair would mean patching the Slint compiler it uses. `cargo` and `cargo-update` stay.
- `devenv` uses the repair from olafkfreund/nixarchy-devenv#69 (Nix 2.35's recipes and the curl 8.24 patch), so there is
  one copy of it.

Rejected: waiting for nixpkgs, because newer nixpkgs still fails for three of the packages; holding nixpkgs back,
because that also holds back security fixes.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 p620 and razer build completely | full build of both with the daily update merged in | pre-merge |
| O2 devenv downloads its inputs | `devenv info` in a new project with an empty cache | pre-merge |
| O3 the tools stay installed | the package list of both builds | pre-merge |

## Steps

1. `overlays/upstream-fixes.nix` and `pkgs/aurynk/default.nix`: the repairs of the six Python packages. Verify by
   building each with nixpkgs `08188e72`.
   Deps: none
   Traps: a package set has its own Python; `material-color-utilities` needs `pythonPackagesExtensions`.
2. `modules/development/cargo.nix`: remove `pkgs.cargo-ui`. Verify with a search for the name.
   Deps: none
3. `overlays/upstream-fixes.nix`, `flake.nix` and `flake.lock`: `devenv` from the repair in nixarchy-devenv. Verify with
   `devenv info`.
   Deps: olafkfreund/nixarchy-devenv#69 merged
4. Merge the branch of #3960 into a throwaway worktree with steps 1 to 3 and build p620 and razer, one after the other.
   Repair what is left in the same way, or stop and ask if it is more than a flag. Rerun `agent-mcp` and `herdr-team`,
   which failed on an overloaded machine.
   Deps: 1, 2, 3

## Post-merge

1. Update #3960 to the new main and merge it once its checks pass.
2. Ask the owner before the update is installed on p620 and razer. No reboot of p620 before about 2026-12-31.

## Tests

`just check-syntax`, the builds of step 4, and `devenv info` with an empty cache.

## Rollback

Revert the commit. The overlay entries can go once nixpkgs builds these packages without them.

## Deviations

- Step 4 found two more packages with the same fault, `ranger` and `turtle`. They get the same entry in the overlay.
- Step 3 also touches `overlays/default.nix`, because the repair comes from a flake input.
- Step 4 found `rescreenshot-mcp`: it builds with clang 21 instead of 23 (`pkgs/rescreenshot-mcp/default.nix`).
- Step 4 found `llama-cpp` with Vulkan (whisper-server uses it). This is more than a flag: a 19-line backport of
  NixOS/nixpkgs#605331. The owner approved it on 2026-12-28.
- Step 4 found that `omarchy-voice` skips our overlay. `hosts/common/nixos/omarchy-voice-pkgs.nix` now also passes
  `whisper-cpp-vulkan`, which uses the repaired `llama-cpp`.
- On 2026-12-28 the owner approved that file, and further one-line repairs of the same kind that the full builds need.
- Step 4 found that `pbpctrl` on razer does not compile with the new Rust. The owner approved removing it on 2026-12-28:
  it does not work with the Pixel Buds A-Series, and the bar plugin has its own bridge and does not call it.

## Evidence

- 1: `nix build --file pk.nix` → rc 0 for all eight Python packages with nixpkgs 08188e72
- 2: `git grep cargo-ui` → no hit outside the plan
- 3: `devenv info` → rc 0 in 15 s, in a new project with an empty cache
- 4: `nix build --keep-going .#nixosConfigurations.p620.config.system.build.toplevel` → rc 0 with #3960 merged in
- 4: `nix build --keep-going .#nixosConfigurations.razer.config.system.build.toplevel` → rc 0 with #3960 merged in
- 4: `nix build --max-jobs 1` → rc 0 for agent-mcp, github-runner and herdr-team; they had failed from the load
- O1: `nix build .#nixosConfigurations.{p620,razer}.config.system.build.toplevel` → rc 0 for both, with #3960 merged in
- O2: `devenv info` → rc 0 in 15 s, in a new project with an empty cache
- O3: `nix store diff-closures /run/current-system p620` → of the tools only cargo-ui is gone

## Review triage

- codex-diff r1: 2 findings
- codex-diff r1 F1 on the current nixpkgs six applications miss the cache => rejected: small, and #3960 follows
- codex-diff r1 F2 material-color-utilities changes even where wheel is older than 0.48 => fixed (overlays/upstream-fixes.nix)
