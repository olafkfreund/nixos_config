---
status: approved
issue: 3890
tiers:
  1: "light — one follows line and the lock change it causes, checked by host builds"
  2: "light — moves an identical list into one file, checked by comparing the built systems"
reviewers:
  - codex (diff) # the managed policy asks for a diff review by another provider
files:
  - flake.nix
  - flake.lock
  - hosts/common/nixos/gstreamer.nix # new
  - hosts/p620/configuration.nix
  - hosts/razer/configuration.nix
  - plan/2026-12-22-3890-meetingai-follows-gstreamer.md
dependencies:
  - flake.nix
  - flake.lock
---

# Plan: nixarchy-meetingai follows nixarchy, one GStreamer list

## Why

`nixarchy-meetingai` brings a second `nixarchy` into `flake.lock`, and with it a second Hyprland and extra nixpkgs
copies. It uses that `nixarchy` only for one test helper. Separately, p620 and razer carry the same eight GStreamer
packages and the same long comments in two files.

## Proposed outcome

- **O1.** `flake.lock` holds one `nixarchy` and one Hyprland tree.
- **O2.** p620 and razer install exactly the same packages as before.

## Design

- Add `inputs.nixarchy.follows = "nixarchy";` to the input and let Nix drop the nodes nothing uses. No input is updated.
- Move the list and its comments into `hosts/common/nixos/gstreamer.nix`, imported by path in both hosts. p510 does not
  import it. The Citrix module keeps its own list: it goes into that package, not into the system.
- Rejected: a feature flag for the list, because an import says the same with less code.
- Risk: the order of `environment.systemPackages` changes, which changes the hash of the system but not its content.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 one nixarchy and one Hyprland | no `nixarchy_2` or `hyprland_2` node in `flake.lock` | pre-merge |
| O2 same packages | `nix store diff-closures` between the systems before and after shows nothing on p620 and razer | pre-merge |

## Steps

1. flake.nix:192-197 and flake.lock: the follows line, then `nix flake lock` → verify by listing the lock nodes and
   checking that every remaining input keeps its revision
   Deps: none
   Traps: do not run `nix flake update`; no other revision may change.
   Skills: none
2. hosts/common/nixos/gstreamer.nix (new), hosts/p620/configuration.nix:475-502, hosts/razer/configuration.nix:312-339
   → verify by `just test-host p620`, `just test-host razer` and the closure comparison
   Deps: 1
   Traps: explicit import by path in each host; the PipeWire note belongs to the list, so it moves too.
   Skills: none

## Post-merge

1. Deploy with the batch.

## Tests

`just check-syntax`, both host builds and the closure comparison.

## Rollback

Revert the commit and deploy.

## Deviations

None yet.

## Evidence

- 1: 75dbcf14bb
- 2: 75dbcf14bb
- O1: `jq .nodes flake.lock` → no `nixarchy_2` or `hyprland_2`; 141 locked inputs, was 205; no new revision
- O2: `nix store diff-closures` against the running systems → no difference on p620 or razer

## Review triage

- codex-diff r1: 0 findings
