---
status: approved
issue: 3894
tiers:
  1: "standard — two commands swapped for ones with the same output, with a regression test; no lease or guard changes"
reviewers:
  - codex (diff) # the managed policy asks for a diff review by another provider
files:
  - Justfile
  - scripts/test-quick-deploy.sh
  - plan/2026-12-22-3894-deploy-eval-cache.md
dependencies: []
---

# Plan: deploys evaluate the target once

## Why

`just deploy-via-p620 razer` evaluates razer twice. The two `nixos-rebuild` calls share Nix's evaluation cache, but the
signing step before them uses `nix eval --raw ….drvPath`, which does not use it: 58 s on every run, also when nothing
changed. `quick-deploy` has the same problem with `….outPath` (66 s).

## Proposed outcome

- **O1.** On an unchanged clean checkout, the signing step and the unchanged check of `quick-deploy` each find their
  path in under 5 seconds once the system has been evaluated.
- **O2.** Both commands give the same path as before, and a failed evaluation still stops the deploy.

## Design

- `nix path-info --derivation <flake attribute>` prints the same `.drv` path and does use the cache, which it also
  fills for the `nixos-rebuild` calls that follow. `quick-deploy` gets the output path from that `.drv` with
  `nix-store --query --outputs`.
- Not changed: signing itself, the deploy lease, the branch guard, the checkout sync, rollback.
- Rejected: building once and passing `--store-path` to `nixos-rebuild`. The second and third calls already take 0.3 s,
  so it would change the deploy path for nothing.
- Rejected, from the same review: caching downloads in CI. On the last run host checks took 153 to 274 s, while the
  job that evaluates only the secrets, downloads included, took 42 s. Evaluation is the cost, not the download.
- Left alone: `scripts/sync-remote-checkout.sh:122` evaluates only after a switch that ended with exit code 4.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the cached form is fast | timing both commands on p620, second run | pre-merge |
| O2 same path, and failures stop | comparing old and new output for razer; `just test-guards` | pre-merge |

## Steps

1. Justfile:432 and :491, scripts/test-quick-deploy.sh:44 and its `nix` stand-in: the two commands → verify by
   `just test-guards` and by the timings
   Deps: none
   Traps: `quick-deploy` must still stop when the evaluation fails, inside a command substitution too. The stand-in
   must fail the first command, not only the second.
   Skills: none

## Post-merge

1. Deploy razer with `just deploy-via-p620 razer` as part of the batch.

## Tests

`just check-syntax`, `just test-guards`.

## Rollback

Revert the commit.

## Deviations

None yet.

## Evidence

- 1: 8187b548f
- O1: `time nix path-info --derivation .#…razer…toplevel` → 0.12 s, was 58 s
- O1: `time nix-store --query --outputs $(nix path-info --derivation …)` → 0.17 s, was 66 s
- O2: `nix eval --raw ….drvPath` → the same two paths as the new commands
- O2: `just test-guards` → rc 0

## Review triage

- codex-diff r1: 1 findings
- codex-diff r1 F1 quick-deploy compares a list if the system has several outputs => rejected: all three hosts have one
