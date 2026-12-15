---
status: approved
issue: 3736
intent: intent/2026-12-15-3736-razer-dbus-power-cleanup.md
---

# Spec: razer: remove duplicate D-Bus service registrations and dead power config

Scope decision (intent open question 1, approved with the recommendation): fix the
D-Bus noise at the source for every host. The power cleanup stays razer-only.

## Findings that shape the design

**Most of the D-Bus duplicates come from upstream NixOS, by design.**

- nixpkgs `nixos/modules/services/system/dbus.nix:148-151` sets
  `services.dbus.packages = [ cfg.dbusPackage config.system.path ]`.
- Every NixOS module that also adds its package to `services.dbus.packages`, such
  as upower, polkit, rtkit, udisks, NetworkManager or power-profiles-daemon,
  therefore registers each service file twice: once from the package and once
  through `system-path`.
- On the user bus, dbus-broker also reads `XDG_DATA_DIRS`
  (`/etc/profiles/per-user/olafkfreund/share`, `/run/current-system/sw/share`). That
  adds a third copy for anything also installed per user.
- Resolved through symlinks, every copy on razer is the same file. The one
  exception is `org.razer.service`, where two openrazer builds differ. dbus-broker
  keeps the first copy and logs the rest at `err` on each reload. It has no option
  to silence this.
- Reloads follow switches and Home Manager activations (13 on the system bus this
  boot), so the noise grows with deploy frequency. Every NixOS host has it.

**The repo adds one redundant registration of its own.**

- `modules/services/gnome/gnome-services.nix:3-9` puts `gcr_3` and
  `gnome-settings-daemon` in `services.dbus.packages`.
- The upstream `services.gnome.gnome-keyring` module, enabled in the same file,
  already registers gcr.
- The user log shows gcr's prompter names three times, which is the highest count
  of any.

**Power.**

- `powerManagement.cpuFreqGovernor` resolves to `"ondemand"`, from
  `hosts/razer/nixos/power.nix:60`. The CPU uses intel_pstate, which offers only
  `performance` and `powersave`, so `cpufreq.service` fails on every boot with
  `cpupower: Error setting new values`.
- The kernel then keeps intel_pstate's own default, `powersave`, which is what runs
  today.
- `powertop.enable` resolves to `false` (`power.nix:61`, `mkForce`).
- `services.tlp` (`cpu.nix:18-…`) and `services.auto-cpufreq` (`power.nix:34-50`)
  are disabled, and nothing else reads their settings.

## Design

1. **Silence the duplicate-name message in journald** on both buses, using
   `LogFilterPatterns = "~^Ignoring duplicate name"` (systemd 253+; razer runs 262).
   The leading `~` makes journald discard matching messages. Every other message
   is still logged.
   - **System bus:** a drop-in on `dbus-broker.service`
     (`systemd.services.dbus-broker.serviceConfig.LogFilterPatterns`).
   - **User bus:** a drop-in on the system unit `user@.service`
     (`systemd.services."user@".serviceConfig.LogFilterPatterns`), not on the user
     unit. `systemd.exec(5)` says the setting works "only in system services, not
     in per-user services".
     - A transient user-unit test on razer confirmed that the user-unit form is
       ignored, while the system form works.
     - journald finds the filter by walking a message's cgroup up to its first
       system unit (`cg_path_get_unit_path` in `journald-client.c`, v262). A user
       unit's messages therefore use the filter on `user@<uid>.service`.
     - The pattern then covers every unit under the user manager. That is
       acceptable: only dbus-broker writes this text.
     - The xattr is written when the unit starts, so the user-bus part takes
       effect at the next login or reboot, not at switch time.
   - The pattern drops the trailing `'` from the earlier draft. A transient-unit
     test proved the unquoted form works, and that avoids any quoting in the unit
     file.
   - It goes in the always-on block of `modules/system/logging.nix`, next to the
     coredump cap. `modules/core.nix` imports that file on every host. It is not
     behind `enableFiltering`: it only changes logging, and the approved scope is
     every host.
2. **Remove the repo's redundant D-Bus registration.** Delete `gcr_3` from
   `services.dbus.packages` in `modules/services/gnome/gnome-services.nix`, along
   with its now-stale comment. Keep `gnome-settings-daemon`: no other source
   registers it as a D-Bus service.
3. **Razer power: one owner.** Delete these, leaving power-profiles-daemon,
   thermald and upower as the stated controllers:
   - `powerManagement.cpuFreqGovernor` and `powertop.enable` from both
     `hosts/razer/nixos/cpu.nix` and `hosts/razer/nixos/power.nix`;
   - the `services.tlp` block in `cpu.nix`;
   - the `services.auto-cpufreq` block in `power.nix`.

   Also delete the now-wrong comments around them. Add one line in `power.nix`
   saying power-profiles-daemon owns CPU power. Keep `powerManagement.enable`,
   `usbcore.autosuspend=-1`, the sleep targets and `fix-suspend-issues` unchanged.

   The `powertop.enable` default is `false`, so removing the `mkForce false` keeps
   powertop off. With no governor set, NixOS does not create `cpufreq.service`, and
   intel_pstate stays on `powersave`.

## Alternatives rejected

- **Filter `system-path` or the per-package entries out of `services.dbus.packages`
  with `mkForce`.** This rewrites an upstream list that every module feeds. A
  service whose package is not in `systemPackages` would silently stop
  activating, and the result breaks on nixpkgs changes. That risk is too large for
  a logging problem.
- **Remove packages from `environment.systemPackages` or `home.packages` to avoid
  the second copy.** Most of the doubles come from upstream modules this repo
  doesn't control, so this would not reach O1.
- **Lower journald's `MaxLevelStore` or filter by priority.** That would also hide
  real dbus-broker errors.
- **Keep `cpuFreqGovernor = "powersave"` instead of deleting it.** It works, but it
  restates the kernel default and keeps a second power owner beside
  power-profiles-daemon, which O2 rules out.

## Risks

- **The filter hides a future duplicate that matters.** One example is two
  different openrazer builds both claiming `org.razer`.
  Mitigation: the pattern matches only the "Ignoring duplicate name" text. The
  plan records a one-liner for checking collisions with real paths resolved, for
  use when debugging.
- **`LogFilterPatterns` silently does nothing** if the drop-in lands on the wrong
  unit, for example on `dbus.service` while dbus-broker is the implementation.
  The user-bus half has not been tested live. A runtime `set-property` cannot
  set the option, and a real test needs a new login.
  Mitigation: post-merge, O1 is checked on the journal, after a reboot or a
  re-login, not on the config.
- **The `user@.service` filter drops a user unit's own line that starts with
  "Ignoring duplicate name".**
  Mitigation: the pattern is anchored to the start of the line. Only D-Bus
  launchers write it.
- **Removing `gcr_3` drops the gcr prompter on a host that has GNOME services but
  not gnome-keyring.**
  Mitigation: `gnome-keyring.enable = true` sits in the same module, so both are
  always together. The build check confirms `org.gnome.keyring.SystemPrompter`
  is still in the D-Bus config.
- **Governor removal on razer.** If the kernel default were not `powersave`, CPU
  behaviour would change.
  Mitigation: today's runtime already shows that default, because the
  `ondemand` setting fails. O3 checks it again after deploy.
- **Hosts.** The filter module builds on p620, razer and p510. p510 is
  build-checked only with the owner's OK and is not deployed as part of this task.

## Verification

- O1:
  - Pre-merge: `nix eval` shows `LogFilterPatterns` on
    `systemd.services.dbus-broker` and `systemd.services."user@"` for razer and
    p620. `just test-host razer` builds.
  - Post-merge on razer, after `just deploy-via-p620 razer` and a **reboot**.
    Razer lingers the owner (`hosts/razer/configuration.nix:311`), so a re-login
    does not restart `user@1000.service`. Then:
    - capture a journal cursor;
    - run `sudo systemctl reload dbus-broker.service` and
      `systemctl --user reload dbus-broker.service`; both must succeed (the user
      broker is `Type=notify-reload`);
    - `journalctl --after-cursor=<c> -u dbus-broker -g 'Ignoring duplicate'` and
      the `--user` form return no entries.

    Control: on the same reload, without the filter, the duplicates are logged
    today.
- O2:
  - Pre-merge: `python3 -I scripts/nix-query.py where powerManagement.cpuFreqGovernor --host razer`
    reports no definition in `hosts/razer/`, and `nix-query.py value` gives
    `null`.
  - `grep -nE 'tlp|auto-cpufreq|cpuFreqGovernor|powertop' hosts/razer/nixos/{cpu,power}.nix`
    finds only the power-profiles-daemon note.
- O3, post-merge on razer:
  - `scaling_governor` is `powersave`;
  - `systemctl is-active power-profiles-daemon` reports `active`. Then
    `powerprofilesctl set` a supported profile other than the current one, and
    `get` reports it. Restore the original profile afterwards;
  - `systemctl status cpufreq.service` reports "could not be found" (the unit is
    gone, so no boot error);
  - `org.freedesktop.DBus.StartServiceByName` on the user bus succeeds for
    `org.freedesktop.secrets`, `org.freedesktop.portal.Desktop` and
    `org.freedesktop.IBus`. A reply of 1 means it started now, 2 that it was
    already running; either is a pass. `upower -e` lists the battery;
  - `systemctl is-active powertop` reports `inactive`.
