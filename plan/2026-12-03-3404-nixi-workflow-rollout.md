---
status: approved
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

[application]: https://github.com/olafkfreund/nixoarchy-snowflake/pull/162

## Steps

1. Update `flake.lock` at `nodes.root.inputs.nixi-companion` (currently
   `nixi-companion_2`). After application CI passes and
   [Nixi PR #162][application] merges, record its merge SHA. In the fleet task
   worktree run `nix flake update nixi-companion` and confirm that its
   `locked.rev` equals that SHA. If main has advanced, use
   `nix flake lock --override-input nixi-companion github:olafkfreund/nixoarchy-snowflake/$sha --output-lock-file "$candidate"`
   with a temporary output path. Inspect the candidate's SHA and verify its
   `original` source still matches `flake.nix` before replacing the lock.
   Compare the JSON with the baseline and check that the nested `inputs.nixarchy` companion follows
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
   Home Manager companion plugin list for p620 and razer. For each `$host` run

   ```bash
   host_config=".#nixosConfigurations.$host.config"
   companion_config="$host_config.home-manager.users.olafkfreund.services.nixi.companion"
   nix eval --json "$host_config.programs.nixarchy.menu.extraEntries"
   nix eval --json "$companion_config.plugins" --apply 'map (p: p.name)'
   ```

   Record both results.
   - Deps: 1
   - Traps: p620 and razer already import both modules. Use the existing menu
     and plugin options. Local per-plugin overrides keep precedence.
3. Run the fleet validation and disposable graphical acceptance under **Tests**
   and record the commands and results. Review the closure changes for both
   desktops, including the companion, WhatsApp bridge and status service.
   Have Claude review the implementation diff, record the disposition of its
   findings, and open the fleet PR with `Closes #3404`, the three artifact
   links, and the current output of `scripts/check_plan_evidence.py --pr-body`
   for this plan. Verify code, evidence, and fleet CI before merging. Merge
   during the announced rollout window after recording the baseline generations
   and checking automatic activation as described under **Post-merge**.
   - Deps: 2
   - Traps: Use a disposable graphical microVM for desktop input. Avoid a
     p510 host build or activation. The app's version number alone cannot
     distinguish builds. Verify the source revision.

## Post-merge

1. Before the fleet merge, capture `readlink /nix/var/nix/profiles/system`,
   `readlink -f /run/current-system`, and the running package and service state
   on each target. Check the bus, p620 runner, and the `nixos-upgrade` units.
   Wait for any active upgrade to finish. Both hosts automatically track main,
   and razer's automatic path requires a verified p620 canary for the same
   SHA. Announce and temporarily pause automatic activation on both hosts
   with their `/var/lib/guarded-upgrade/pause` flags if absent. Record which
   flags this rollout creates and confirm no upgrade is in flight before
   merging. Keep an existing pause flag and check the reason before proceeding.
   Deploy from a worktree at the tested fleet merge on main. Announce the
   target and estimated duration before each activation. On p620, run
   `just p620` under the repository's bus guard.
2. Verify p620's activated generation, menu entry and plugin manifests, and
   WhatsApp bridge and Nixi status service health. Compare the installed
   package's `share/nixi-companion/app/REVISION` with the `REVISION` next to
   the running Nixi server's `app/server.py`. If the process still uses the
   previous revision, coordinate a companion-only restart on the bus and
   verify again. Inspect package and process state with a shell on the real
   hosts.
3. After p620 passes, run `just deploy-via-p620 razer` under the bus guard and
   repeat the same checks. Record both generations and the effective running
   revisions in the rollout issue. Clear the rollout's pause flags after both
   targets pass. On failure, roll back the affected host and leave the automatic
   rollout paused until the failure is resolved or the fleet merge is reverted.

## Tests

- `just validate`, `just test-host p620`, and `just test-host razer` pass in
  the fleet worktree. Compare the built closures to the previous fleet
  revision and confirm the relevant lock and package provenance.
- Build the p620 fleet branch's evaluated Home Manager companion package and
  plugin outputs and its `config.programs.nixarchy.tree`. Take the
  `apps.nixi-actions` row from `default/omarchy/omarchy-menu.jsonc` in that tree.
  Use `nixarchy vm create nixi-rollout-3404 --template nixarchy-desktop` and
  `nixarchy vm run --detach nixi-rollout-3404` per the ai-mirror and
  microvm-sandbox skills. Stage the generated row through `/mnt/host` into the
  guest's `~/.config/omarchy/extensions/omarchy-menu.jsonc`. Use the guest's
  shared Nix store to link the built companion into its session PATH and the
  two package directories under `~/.local/share/nixi-companion/plugins`.
  Confirm the guest command resolves the built package and then open the
  picker from the menu with `mirror-vm`.
  Verify keyboard focus returns to the original app after dismissal. In Cue
  Preview, check that the Skull tie clears the teeth and weather leaves the
  calendar legible. In a fresh profile, verify both example plugins are
  installed and disabled, toggle each on and back off, and verify MeetingAI
  starts off. Save the evidence and stop and remove the disposable guest.

## Rollback

If activation or verification fails, pause the rollout and announce the
rollback. Under `scripts/deploy-hold.sh HOST -- COMMAND`, run the following on
p620 locally or on razer via SSH, with `N` set to its recorded previous system
generation. Then verify the generation, package revision, and service health.

```bash
sudo nix-env --profile /nix/var/nix/profiles/system --switch-generation "$N"
sudo /nix/var/nix/profiles/system/bin/switch-to-configuration switch
```

If the companion process still uses the newer revision, coordinate a
companion-only restart and recheck the running revision. If the fleet change
needs reverting, revert the merge through a fleet PR before resuming automatic
upgrades.

## Deviations

- Step 2 uses `nixarchy.nixi-actions` in the existing Nixarchy submenu. The
  generated `apps` row executes the app launcher, so rows below it cannot be
  reached by browsing. The label, action, and stock launcher are unchanged.
  Use the revised ID for the evaluations and guest menu check.
- Step 3 checks the Skull's tie and rain in Cue Preview. The preview has no
  calendar control, so calendar clearance was verified by the application's
  `test_weather_fit.py` live overlay fixture on the same source tree.

## Evidence

- 1: 050cbf975
- 1: `nix flake update nixi-companion` → root companion locked to `fed3395082daa9ea080d95daf555fea2b9cb1d77`.
- 1: `jq` → the lock diff changes only the selected node's locked fields, and Nixarchy follows the root input.
- 2: 4dfb74417
- 2: `nix eval --json` → both host configurations have one Nixi Actions row and both example packages.
- 2: `rg -Fx 'Exec=nixi-companion actions'` → packaged stock launcher and managed row invoke the same command.
- 3: `just validate` → all checks passed.
- 3: `just test-host p620` → built the revised menu and p620 system closure.
- 3: `just test-host razer` → built the revised menu and razer system closure.
- 3: `nix-store -qR` → both closures include both plugins and retain the bridge and status packages.
- 3: `mirror-vm nixi-rollout-3404` → the generated menu opened the picker and Foot accepted keyboard input after Escape.
- 3: `mirror-vm nixi-rollout-3404` → Skull tie cleared the teeth with rain and MeetingAI started off.
- 3: `mirror-vm nixi-rollout-3404` → both plugins started off and toggled on and back off.
- 3: `nixarchy vm rm nixi-rollout-3404` → disposable guest removed after saving evidence.

## Review triage

- claude-plan r1: 5 findings
- claude-plan r1 F1 [blocker] Rollback needs an exact host command and a running companion check => fixed (plan/2026-12-03-3404-nixi-workflow-rollout.md)
- claude-plan r1 F2 [blocker] The guest needs the built package and managed menu row => fixed (plan/2026-12-03-3404-nixi-workflow-rollout.md)
- claude-plan r1 F3 A moving application main needs a way to lock the merge SHA => fixed (plan/2026-12-03-3404-nixi-workflow-rollout.md)
- claude-plan r1 F4 Automatic upgrades can race the manual canary => fixed (plan/2026-12-03-3404-nixi-workflow-rollout.md)
- claude-plan r1 F5 The menu and plugin evaluations need repeatable commands => fixed (plan/2026-12-03-3404-nixi-workflow-rollout.md)
- claude-diff r1: 2 findings
- claude-diff r1 F1 Lock and evaluation evidence was pending => fixed (plan/2026-12-03-3404-nixi-workflow-rollout.md)
- claude-diff r1 F2 [blocker] Builds and guest acceptance were pending => fixed (plan/2026-12-03-3404-nixi-workflow-rollout.md)
- claude-diff r2: not obtained (timed_out)
