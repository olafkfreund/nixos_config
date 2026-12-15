---
status: draft
issue: 3736
spec: spec/2026-12-15-3736-razer-dbus-power-cleanup.md
tiers:
  1: "light — one always-on block in one module, about 10 lines, checked by nix eval on two hosts"
  2: "light — delete one list entry and its comment in one file, checked by eval of the D-Bus config"
  3: "standard — about 60 deleted lines across two host files (over the light size), mechanical, checked by nix-query and the razer build"
reviewers:
  - codex       # agent-team plan review: not every step is light
  - codex-diff  # agent-team diff review; Codex, since the manager (Claude) implements every step
files:
  - modules/system/logging.nix
  - modules/services/gnome/gnome-services.nix
  - hosts/razer/nixos/cpu.nix
  - hosts/razer/nixos/power.nix
  - plan/2026-12-15-3736-razer-dbus-power-cleanup.md
dependencies: []
---

# Plan: razer: remove duplicate D-Bus service registrations and dead power config

## Summary

**D-Bus noise, every host.** Most "Ignoring duplicate name" errors come from
upstream NixOS:

- `nixos/modules/services/system/dbus.nix` adds `config.system.path` to
  `services.dbus.packages`, on top of each module's own package.
- The user bus also reads `XDG_DATA_DIRS`.
- The copies resolve to the same file, and dbus-broker logs each one at `err` on
  every reload. It has no option to stop that.

So we silence the message instead of fighting upstream:

- **System bus:** `LogFilterPatterns = "~^Ignoring duplicate name"` on
  `systemd.services.dbus-broker`.
- **User bus:** the same pattern on the system unit `systemd.services."user@"`.
  - `LogFilterPatterns` is ignored on per-user units (`systemd.exec(5)`, and a
    transient-unit test on razer).
  - journald reads it from the message's first system unit (`cg_path_get_unit_path`
    in `journald-client.c`, v262), so a user unit's messages use the filter on
    `user@<uid>.service`.
  - That filter is written when the unit starts, so the user-bus half takes effect
    at the next login or reboot.
- Both go in the always-on block of `modules/system/logging.nix`, which
  `modules/core.nix` imports on every host. They are not behind `enableFiltering`.

We also remove the repo's own redundant registration: `gcr_3` in
`modules/services/gnome/gnome-services.nix`. The upstream
`services.gnome.gnome-keyring` module, enabled in the same file, already registers
it (`pkgs.gcr_3`).

**Razer power has one owner: power-profiles-daemon.**

- Delete `powerManagement.cpuFreqGovernor` and `powertop.enable` from `cpu.nix` and
  `power.nix`.
- Delete the disabled `services.tlp` block (`cpu.nix`) and the disabled
  `services.auto-cpufreq` block (`power.nix`).
- Remove `cpu.nix`'s now-redundant `powerManagement.enable = true`. `power.nix`
  keeps it.

What this changes at runtime:

- `"ondemand"` does not exist under intel_pstate, and `cpufreq.service` failed every
  boot trying to set it. With no governor, NixOS drops that unit, and intel_pstate
  keeps its default, `powersave`, which is what runs today.
- The `powertop.enable` default is `false`, so powertop stays off.
- `usbcore.autosuspend=-1`, the sleep targets, `fix-suspend-issues`, thermald and
  upower are unchanged.

**Out of scope:** the NVIDIA PRIME mode, hibernate, the openrazer greeter failure,
and other hosts' power config. p510 is not built without the owner's OK and is not
deployed.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 no dbus-broker "Ignoring duplicate name" lines on user or system bus after deploy | pre-merge: eval shows the pattern on both units for razer and p620. post-merge on razer after the deploy and a re-login or reboot, then `systemctl --user daemon-reload`: `journalctl -b -u dbus-broker -g 'Ignoring duplicate'` and the `--user` form report no entries | post-merge |
| O2 razer config states one CPU power owner, no governor, powertop, tlp or auto-cpufreq | `nix-query.py value powerManagement.cpuFreqGovernor --host razer` is null and the grep in step 3 finds only the PPD note | pre-merge |
| O3 runtime unchanged: governor powersave, PPD switches, D-Bus services activate, powertop off | post-merge on razer: `scaling_governor` is powersave, `powerprofilesctl` set and get round-trips, `systemctl status cpufreq.service` reports not found, `busctl --user` activates secrets, portal and IBus, `upower -e` lists the battery, powertop is inactive | post-merge |

## Steps

1. `modules/system/logging.nix:16-31` (the first, always-on attrset of `mkMerge`):
   after the `systemd.coredump.settings.Coredump` block, add the filter on both
   units, with a comment of at most two lines on why it sits on `user@` and not
   the user unit:

   ```nix
   systemd.services = {
     dbus-broker.serviceConfig.LogFilterPatterns = "~^Ignoring duplicate name";
     "user@".serviceConfig.LogFilterPatterns = "~^Ignoring duplicate name";
   };
   ```

   → verify by
   `nix eval .#nixosConfigurations.razer.config.systemd.services.dbus-broker.serviceConfig.LogFilterPatterns`
   and the same for `"user@"`, each printing the pattern, and both again for p620.
   Then check the generated drop-ins:
   `nix build .#nixosConfigurations.razer.config.systemd.units."user@.service".unit`
   and `grep LogFilterPatterns result/user@.service` (or the `overrides.conf`
   drop-in) shows the line.
   Deps: none.
   Traps:
   - The unit attribute name is `"user@"`, which NixOS renders as `user@.service`.
     Check that the line lands in a drop-in and does not replace the upstream
     template unit.
   - Do not touch `enableFiltering`.
   - The bus hook matches words in command text. Write commit bodies to a file
     and pass them with `-F`.
   Skills: nixos-services.
2. `modules/services/gnome/gnome-services.nix:3-9`: remove `gcr_3` and its 3-line
   comment from `services.dbus.packages`, leaving `gnome-settings-daemon`
   → verify by `nix eval --json .#nixosConfigurations.razer.config.services.dbus.packages --apply 'map (p: p.name or "")'`,
   which still includes `gcr-3.41.2` (from the gnome-keyring module) exactly once,
   and the razer build in step 3.
   Deps: none.
   Traps: none.
   Skills: none.
3. Razer power cleanup:
   - `hosts/razer/nixos/cpu.nix`: delete lines 5-10 (the `powerManagement` block)
     and lines 14-44 (the TLP comment and the `services.tlp` block). Keep the
     microcode and `services.thermald` lines.
   - `hosts/razer/nixos/power.nix`:
     - delete lines 33-50 (the `auto-cpufreq` comment and block);
     - delete the stale lines 53-55 ("moved to …" and "removed - moved below");
     - in `powerManagement` (lines 57-62), delete the `cpuFreqGovernor` and
       `powertop.enable` lines, keep `enable = true`, and replace the "Set CPU
       governor on boot" comment with one line: power-profiles-daemon owns CPU
       power, and intel_pstate defaults to powersave;
     - drop `lib` from the argument set if nothing else uses it (only lines 60-61
       do today).

   → verify by:
   - `python3 -I scripts/nix-query.py value powerManagement.cpuFreqGovernor --host razer`
     prints `null`, and `... value powerManagement.powertop.enable --host razer`
     prints `false`;
   - `grep -nE 'tlp|auto-cpufreq|cpuFreqGovernor|powertop' hosts/razer/nixos/cpu.nix hosts/razer/nixos/power.nix`
     finds nothing except a reference in the new PPD comment, if any;
   - `nix eval .#nixosConfigurations.razer.config.systemd.services --apply 'builtins.hasAttr "cpufreq"'`
     prints `false`;
   - `just check-syntax`, then `just test-host razer` builds.

   Deps: none.
   Traps:
   - `power.nix:60`'s comment claims `powersave` caused input-device problems. The
     `ondemand` it set never applied (cpupower fails), so razer has run `powersave`
     all along. The input fix that works is `usbcore.autosuspend=-1`, which stays.
   - deadnix fails on an unused `lib`.
   - Never `home-manager switch`.

   Skills: none.

## Post-merge

1. Announce on `#agents:freundcloud.org.uk`, then deploy razer from main with
   `just deploy-via-p620 razer`. p620 picks up the logging change at its next
   normal deploy. Do not touch p510.
2. Ask the owner to log out and back in, or reboot razer, so `user@1000.service`
   restarts with the filter. Then run `systemctl --user daemon-reload` to force a
   user-bus reload.
3. Check O1 and O3 on razer with the commands in the Done when table. Tick them
   on issue #3736 and close it.

## Tests

- Steps 1–3 checks above: each prints the expected value.
- `just check-syntax` and `just test-host razer`: pass.
- `nix eval .#nixosConfigurations.p620.config.systemd.services.dbus-broker.serviceConfig.LogFilterPatterns`
  prints the pattern. This evaluates p620 without building it.
- Debug one-liner for real collisions, since the filter hides them: for each
  `<servicedir>` in `/etc/dbus-1/{session,system}.conf`, compare `readlink -f` of
  every `*.service` that shares a name. Recorded here for later use, not run as a
  gate.

## Rollback

Revert the merge commit and redeploy razer. The user-bus filter goes away at the
next login. Nothing is stateful.

## Deviations

None yet.

## Evidence

## Review triage
