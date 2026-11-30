---
status: approved
issue: 3305
author: olafkfreund
---

# Intent: Reliable validation and quicker deploy checks

## Problem

Local validation can exit successfully after a syntax error or a failed
package build. The flake syntax check counts files without parsing them.
Quick validation still starts builds, and quick deploy builds before
checking whether the target already runs the desired system. A successful
deploy command can also advance the target checkout even when the source
status check fails.

Two flake checks report source counts as package duplication and performance
analysis. The `pkgs-unstable` alias implies a second package set even though
it now points to the default one.

## Proposed outcome

1. The syntax recipe and flake syntax check parse Nix files and fail on errors.
2. A package build failure makes the full validator fail.
3. Remote checkout sync skips when the source status cannot be verified.
4. Quick validation checks syntax and evaluates host configurations without building.
5. Quick deploy compares the expected and running paths before building.
6. Full flake validation drops the two count-only checks.
7. NixOS and Home Manager consumers use the existing package set directly.

Verify the failure paths with isolated fixtures and the fleet configuration
with evaluation. Check that retiring the alias preserves the system
derivations when the revision is held constant.

## Affected users and systems

One fleet operator, local validation and deployment tooling, and the shared
flake for p620, p510, and razer.

## Constraints

Work in an issue branch and isolated worktree. Preserve the existing host
deployment safeguards and full validation entry point. Keep p510
verification evaluation-only unless the owner separately authorizes a build.
Exercise deployment logic with mocks. Live activation is outside this task.

## Open questions

None.
