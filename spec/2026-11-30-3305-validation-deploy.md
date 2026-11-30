---
status: approved
issue: 3305
intent: intent/2026-11-30-3305-validation-deploy.md
---

# Spec: Reliable validation and quicker deploy checks

## Design

1. Use one shell script for parsing Nix in `just check-syntax`, the
   standalone validator, and the flake syntax check. Keep parser diagnostics,
   skip Git metadata and build result paths, and fail if the scan or any
   parse fails. Use the dummy Nix store so the parser can run in the flake
   check sandbox.
2. Keep the full validator's package selection and per-package timeout.
   Return failure if enumeration fails or any package build fails, even if a
   later package succeeds. An empty package list remains a pass when
   enumeration succeeds.
3. Check the exit status of the post-command `git status` after a successful
   deploy command. Skip sync when Git reports an error or a dirty tree.
   Preserve the wrapped command's exit status, the behavior of syncing the
   recorded tree when HEAD advances cleanly, and the exit-4 checks.
4. Quick validation checks flake structure, parses Nix, and evaluates the
   system output paths for all three hosts. Keep evaluation timeouts and
   disable lock updates and import from derivation. Run full flake checks,
   host and package builds, secret decryption, Home Manager option probes,
   and connectivity checks in full mode. Check dependencies for the
   selected mode and document its coverage.
5. In quick deploy, evaluate the expected system output path before
   reading the target's running path. A match keeps the existing checkout
   sync path. A mismatch or unreadable target path delegates to the
   existing host recipe. Evaluation failure stops before SSH. Keep the
   branch, host, and deployment guards.
6. Remove the count-only package-duplication and performance checks.
   Keep the formatter, dead-code, lint, security, and remote-build VM
   checks, and implement the syntax check described above.
7. Switch the remaining `pkgs-unstable` consumers to `pkgs` and remove
   both alias definitions. Preserve the package attributes and overrides,
   including the SABnzbd Python override. Update current comments that
   describe a separate package set.

## Alternatives rejected

- Separate parser loops would duplicate exit handling and exclusions across
  three entry points.
- A one-host build in quick validation would keep an expensive step and
  exclude other hosts from evaluation.
- Caching the quick-deploy prebuild would keep a build that path comparison
  can often skip.
- Replacement analysis tools are outside scope. The repository already
  documents how to time evaluation directly.

## Risks

- The syntax check needs the shared script and pinned Nix available in its
  sandbox. Verify this with a targeted check build.
- Quick validation loses build coverage. Keep the full mode and the existing
  host build recipes available.
- The package alias reaches the p510 media stack and shared user modules.
  Compare system derivations with the revision held constant to check that
  package selection is preserved.
- Deployment logic affects shared hosts. Exercise control flow with mocked
  Nix, SSH, and host recipe calls.

## Verification

- Use valid and invalid Nix fixtures to verify parser and Just exit
  statuses. Build the targeted flake syntax check with the pinned Nix.
- Mock the validator. Verify that enumeration errors and an early failed
  package build cause failure, and that quick mode evaluates all three hosts
  without calling builds or full-mode checks.
- Extend the checkout-sync harness and run deployment guard tests. Mock
  quick deploy with matching paths, mismatched paths, and a failed
  evaluation. Assert that a match keeps sync, a mismatch invokes the host
  recipe once, and evaluation failure stops before SSH.
- Compare baseline and candidate system derivations for all three hosts
  using the existing snapshot tool in evaluation-only mode with the revision
  held constant. Check the remaining flake check names.
- Run formatting, syntax checks, and the Git whitespace check. Keep p510
  verification evaluation-only and test deployment paths with mocks.
