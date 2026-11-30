---
status: approved
issue: 3305
spec: spec/2026-11-30-3305-validation-deploy.md
coders:
  1: codex # Separate shell validation logic and its fixtures.
  2: agy # Isolated checkout-sync change and existing regression harness.
  3: codex # Mechanical package-set alias cleanup.
  4: coder # Own the shared entry points and integrate after the other steps.
reviewers:
  - agy # Review the draft plan for shell and operational edge cases.
  - claude # Review the final diff independently of the implementation team.
files:
  - plan/2026-11-30-3305-validation-deploy.md
  - Justfile
  - checks/default.nix
  - scripts/check-nix-syntax.sh
  - scripts/validate-config.sh
  - scripts/test-validation.sh
  - scripts/README.md
  - scripts/sync-remote-checkout.sh
  - scripts/test-sync-remote-checkout.sh
  - scripts/test-quick-deploy.sh
  - flake.nix
  - home/development/cursor-code.nix
  - home/development/vscode.nix
  - hosts/p510/nixos/plex.nix
  - modules/development/go.nix
  - modules/services/recyclarr.nix
dependencies: []
---

# Plan: Reliable validation and quicker deploy checks

Run steps 1–3 in parallel with separate file ownership. Step 4 integrates
their work. Preserve full validation, retain the existing deployment guards,
and verify that using the default package set directly preserves the fleet's
system derivations. Work in the task worktree. Run p510 checks in
evaluation-only mode and exercise all deployment branches with mocks.

## Steps

1. **Share syntax validation and fix both validator modes.**
   Create `scripts/check-nix-syntax.sh` as a Bash script operating on
   its working directory. Use GNU find to prune Git metadata and root
   `result*` paths and pass Nix files as arguments to a Bash parser loop.
   Use `nix-instantiate --store dummy:// --parse`; suppress successful
   parse output, retain diagnostics, and propagate find and parse failures.
   In `scripts/validate-config.sh:49,241,268,309,395`, call the helper
   from the repo root and select the test list and dependencies by mode.
   Quick mode checks dependencies, flake structure, syntax, and the
   system output path on p620, razer, and p510. Use the existing timeout,
   `--no-update-lock-file`, and `--option allow-import-from-derivation false`.
   Full mode keeps the flake check, host builds, Home Manager option probes,
   secret checks, package builds, and connectivity checks. Preserve package
   selection and the per-package timeout. Treat enumeration failure and any
   build failure as fatal for the package test, including when subsequent
   builds succeed. Successful empty enumeration still passes.
   Update the quick-mode coverage in `scripts/README.md:28` and the CLI
   help. Add `scripts/test-validation.sh` for parser fixtures and mocked
   full and quick modes. Assert that quick mode only evaluates the three
   configurations and that enumeration and early package failures survive
   into the final summary and status.
   **Check** with `bash -n` and the fixture test. Keep all package builds,
   secret probes, and network calls mocked in that test.
2. **Fail closed on an unavailable source status.**
   In `scripts/sync-remote-checkout.sh:114`, evaluate the exit status of
   the post-command Git status query explicitly. After a successful wrapped
   command, skip sync when the query fails or reports a dirty checkout.
   Preserve the wrapped command's status, the original tree selection when
   HEAD advances cleanly, and every exit-4 guard. Extend
   `scripts/test-sync-remote-checkout.sh:222` with the existing status-error
   marker and assert the target stays at its original HEAD and SSH is
   skipped. **Check** with `bash scripts/test-sync-remote-checkout.sh`.
3. **Remove the duplicate name for the default package set.**
   In `flake.nix:478` and `:504`, remove both alias bindings and keep the
   Stylix Firefox override. Change the live consumers in
   `home/development/cursor-code.nix:3`, `hosts/p510/nixos/plex.nix:2`,
   `modules/development/go.nix:3`, and `modules/services/recyclarr.nix:1`
   to use `pkgs` directly. Preserve package attributes, paths, and overrides,
   especially SABnzbd's Python override. Update the older separate-package-set
   comment in that module and delete the commented argument in
   `home/development/vscode.nix:4`. **Check** with Nix parsing and a targeted
   search for remaining alias uses. The manager runs the fleet comparison.
4. **Wire the public entry points and remove count-only checks.**
   In `Justfile:103,169,275,401`, keep the quick validator entry point,
   register the fixture tests alongside the guard tests, and have
   `check-syntax` call the shared parser. In quick deploy, evaluate the raw
   `toplevel.outPath` with lock updates and import from derivation disabled.
   Stop on an evaluation error before SSH. Preserve the existing
   running-path lookup, the checkout-sync path for a match, the existing
   host recipe for a mismatch or failed lookup, and the branch and host
   safeguards. Add `scripts/test-quick-deploy.sh` mocking Nix, SSH,
   checkout sync, and the nested host recipe. Cover match, mismatch,
   failed lookup, and failed evaluation. In `checks/default.nix:62,81,128`,
   make the syntax derivation run the shared parser inside the source
   tree with pinned Nix available. Delete the two count-only checks and
   preserve the format, dead-code, lint, security, and remote-build VM checks.
   **Check** with the targeted syntax derivation, the mock tests, and
   enumeration of the remaining flake check names. A Git flake sees new
   files only after the manager stages them.

## Tests

- Run the fixture scripts, `just check-syntax`, `just test-guards`,
  shell syntax and formatting checks on changed files, and Git's whitespace
  check. A malformed Nix fixture must make both the helper and the Just
  recipe fail. The quick-deploy tests must observe zero real SSH or host
  recipe calls and assert the expected mocked calls.
- Run `just validate-quick`. Expect all three real host evaluations to
  succeed without a host build. Build only the targeted flake syntax
  check to verify its parser runs in the sandbox. Enumerate flake check
  names to verify the two removals and the retained checks.
- From a baseline at the task's branch point and from the candidate
  worktree, run the existing `scripts/config-snapshot.sh` with
  `SNAP_NO_BUILD=1` for p620, razer, and p510 and compare the results.
  Its revision override holds `system.configurationRevision` constant.
  Expect identical system derivations for all three hosts.
- Review the complete diff against this plan with a reviewer from a
  provider independent of the implementation. Run no live host operations.

## Rollback

Revert the implementation commits on the task branch or through a revert PR
after merge. These changes add no runtime state and need no migration.

## Deviations

- The validator honors `TMPDIR` so fixture logs stay in the test directory.
  The shared banner now applies to both modes, and the dependency probe
  drops the unused `nixos-rebuild` executable.
- `scripts/test-nhs-checkout-sync.sh` failed on the baseline because its
  mocked output predated the URL parser from #3301. Update the fixture
  to print a GitHub-shaped PR URL followed by a hint so the planned
  guard suite can run and verify the parser contract. Production NHS
  behavior is unchanged.
- Keep Nix's normal evaluation settings for import from derivation in
  both quick paths. The pinned OmaBroadcast package on p620 enumerates
  FFmpeg patches from a fixed-output source fetched during evaluation.
  Disabling import from derivation made p620 fail the live validation.
  The two paths use `nix eval` and do not request host or package builds.
