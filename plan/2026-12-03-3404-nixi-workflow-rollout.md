---
status: draft
issue: 3404
spec: spec/2026-12-03-3404-nixi-workflow-rollout.md
coders: {}
tiers:
  1: "standard — scoped lock update with source and closure checks"
  2: "light — declarative menu row and two packages using existing options"
  3: "standard — fleet builds and disposable graphical acceptance"
reviewers:
  - claude (plan) — check the shared pin, verification, and rollback sequence
  - claude (diff) — independently check the Codex implementation against the plan
files:
  - flake.lock
  - hosts/common/nixos/omarchy-keys.nix
  - hosts/common/nixos/omarchy-nixi-companion.nix
  - plan/2026-12-03-3404-nixi-workflow-rollout.md
dependencies:
  - flake.lock
---

# Roll out Nixi workflow controls to p620 and razer

Pin the tested companion once for the two desktop hosts. Expose the existing
picker in the managed Omarchy menu and install CI Watch and Night Shift for
local opt-in. Keep host and user settings intact. MeetingAI stays opt-in.

## Steps

1. Update `flake.lock` at `nodes.root.inputs.nixi-companion` (currently
   `nixi-companion_2`). After application CI passes and
   [Nixi PR #162][application] merges, record its merge SHA. In the fleet task
   worktree run `nix flake update nixi-companion` and confirm that its
   `locked.rev` equals that SHA. If the update resolves another SHA, stop
   before committing and resolve the intended revision. Compare the JSON with
   the baseline and check that the nested `inputs.nixarchy` companion follows
   the root, the separate `nixi` pin is intact, and the diff is limited to the
   intended input. Keep p510 off the build and deployment list. It imports the
   status module from the shared pin, so a future p510 generation may carry an
   updated status derivation. Record the reviewed lock diff as evidence.
   - Deps: none
   - Traps: Work in the task worktree. Follow lock references instead of
     choosing a node by its display name. Keep unrelated pins intact.
2. At `hosts/common/nixos/omarchy-keys.nix:280` add one `apps.nixi-actions`
   entry to `programs.nixarchy.menu.extraEntries`. Label it `Nixi Actions`
   and set `action = "nixi-companion actions"`. Verify the packaged
   `share/applications/nixi-actions.desktop` still executes that command.
   At `hosts/common/nixos/omarchy-nixi-companion.nix:138` add `ci-watch`
   and `night-shift` to the existing example plugin list. Keep `plugins_on`,
   Look, notifications, and local settings intact. Evaluate the menu entry and
   Home Manager companion plugin list for p620 and razer. Record both results.
   - Deps: 1
   - Traps: p620 and razer already import both modules. Use the existing menu
     and plugin options. Local per-plugin overrides keep precedence.
3. Run the fleet validation and disposable graphical acceptance under **Tests**
   and record the commands and results. Review the closure changes for both
   desktops, including the companion, WhatsApp bridge and status service.
   Have Claude review the implementation diff, record the disposition of its
   findings, and open the fleet PR with `Closes #3404`, the three artifact
   links, and the current output of `scripts/check_plan_evidence.py --pr-body`
   for this plan. Verify code, evidence, and fleet CI before merging.
   - Deps: 2
   - Traps: Use a disposable graphical microVM for desktop input. Avoid a
     p510 host build or activation. The app's version number alone cannot
     distinguish builds. Verify the source revision.

## Post-merge

1. Deploy the tested fleet merge from a worktree at the merged main revision.
   Capture the current system generations and running package/service state
   for both targets before activation. Check the agent bus and p620 runner for
   conflicting work, and announce the target and estimated duration before
   each activation. On p620, run `just p620` under the repository's bus guard.
2. Verify p620's activated generation, the packaged and running Nixi revisions,
   the menu entry and plugin manifests, and WhatsApp bridge and Nixi status
   service health. If the process still reports the previous app revision,
   coordinate a companion-only restart on the bus and verify again. Inspect
   package and process state with a shell on the real hosts.
3. After p620 passes, run `just deploy-via-p620 razer` under the bus guard and
   repeat the same checks. Record both generations and the effective running
   revisions in the rollout issue. Apply the rollback on a failed target and
   pause before continuing.

## Tests

- `just validate`, `just test-host p620`, and `just test-host razer` pass in
  the fleet worktree. Compare the built closures to the previous fleet
  revision and confirm the relevant lock and package provenance.
- Open the picker from the managed menu in a disposable graphical microVM.
  Verify keyboard focus returns to the original app after dismissal. In Cue
  Preview, check that the Skull tie clears the teeth and weather leaves the
  calendar legible. In a fresh profile, verify both example plugins are
  installed and disabled, toggle each on and back off, and verify MeetingAI
  starts off. Use the packaged build and generated menu from the fleet branch.

## Rollback

If activation or verification fails, pause the rollout. After announcing the
rollback, restore the recorded previous system generation on the affected host
using NixOS and verify its generation, package revision, and service health.
If the fleet change needs reverting, revert the merge through a fleet PR.

## Deviations

None yet.

## Evidence

Pending implementation.

## Review triage

[application]: https://github.com/olafkfreund/nixoarchy-snowflake/pull/162
