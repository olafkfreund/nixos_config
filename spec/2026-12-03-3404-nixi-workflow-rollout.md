---
status: approved
issue: 3404
intent: intent/2026-12-03-3404-nixi-workflow-rollout.md
---

# Roll out Nixi workflow controls to p620 and razer

## Design

- Update only the root `nixi-companion` input in `flake.lock` to the merged
  application revision from [PR #162][application]. The current effective
  revision is `31ba655`. Follow `nodes.root.inputs` to identify the lock node
  and confirm that the companion under `inputs.nixarchy` follows it. Keep the
  separate `nixi` input and unrelated pins at their existing revisions.
- Add `Nixi Actions` to `programs.nixarchy.menu.extraEntries` in
  `hosts/common/nixos/omarchy-keys.nix`, which p620 and razer already import.
  Invoke `nixi-companion actions`, the same command as the package's
  `data/nixi-actions.desktop` entry for the stock app launcher.
- Add `ci-watch` and `night-shift` to the existing companion plugin list in
  `hosts/common/nixos/omarchy-nixi-companion.nix`. Keep `plugins_on` and the
  shared Look and notification settings as they are. The plugins are available
  in Settings and start disabled unless the user has enabled them. MeetingAI
  uses the application's opt-in setting. Keep per-host overrides intact.

## Alternatives considered

- Updating the whole flake would expand the closure changes and complicate
  attribution if a host regresses.
- A separate picker wrapper would duplicate the packaged entry point and risk
  differing focus behavior between the menu and the app launcher.

## Risks

- The shared pin also supplies the WhatsApp bridge on p620 and razer and the
  Nixi status service on all three hosts. Check bridge and status service health
  after activation on the two targets. The p510 status derivation can pick up
  the shared pin on a future fleet update. This rollout does not build or
  activate p510.
- A successful system activation can leave an already-running companion on the
  old revision. Compare the running revision with the packaged one. If they
  differ, coordinate a companion-only restart after checking the agent bus.
- Record the current system generations before activation. If a target fails
  verification, restore its previous generation and pause the rollout. If p620
  fails, resolve it before moving to razer.

## Verification

1. Require green application CI for the revision being merged. Check that the
   fleet lock resolves that source on both hosts, and that the evaluated
   configuration exposes one managed `Nixi Actions` entry and both plugins.
   Confirm that the packaged stock launcher runs the same command.
2. From the fleet worktree, run `just validate`, `just test-host p620`, and
   `just test-host razer`. Review the resulting closure changes, including the
   companion, bridge, and status packages.
3. In a disposable graphical microVM, open the picker through the managed menu,
   verify keyboard focus returns on dismissal, and use Cue Preview to check the
   Skull tie and weather. Confirm CI Watch and Night Shift can be enabled and
   disabled, and that MeetingAI starts off in a fresh profile. Keep graphical
   input on the guest.
4. After the fleet PR merges, confirm p620 has no conflicting job and announce
   the activation on the agent bus. Deploy p620 from the merged fleet revision.
   Verify its system generation, running Nixi revision, launcher entry, plugin
   manifests, and bridge and status service health without driving the desktop.
   Repeat for razer using `just deploy-via-p620 razer` after p620 passes and the
   razer activation has been announced.

[application]: https://github.com/olafkfreund/nixoarchy-snowflake/pull/162
