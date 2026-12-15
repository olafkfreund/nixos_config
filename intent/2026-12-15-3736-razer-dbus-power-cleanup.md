---
status: approved
issue: 3736
author: Olaf K-Freund
---

# Intent: razer: remove duplicate D-Bus service registrations and dead power config

## Problem

A 7-day journal review on razer (2026-12-15) found two problems.

**Duplicate D-Bus registrations bury real errors.** About 19,800 of the ~20,100
`err`-priority journal lines were dbus-broker "Ignoring duplicate name … in service
file" messages:

- user bus: gnome-keyring, gcr, ibus, xdg-desktop-portal-gtk;
- system bus: upower, power-profiles-daemon, polkit, rtkit, sysprof, cups-pk-helper.

Each service file is reachable twice. Every bus reload logs the whole set again, and
that happens 30–100 times a day. Real errors, such as the openrazer greeter failure
or the audio DMA errors, are lost in the noise.

**Razer's power config contradicts itself and carries dead blocks.**

- `hosts/razer/nixos/cpu.nix` sets `powerManagement.cpuFreqGovernor = "powersave"`
  and `powertop.enable = true`.
- `hosts/razer/nixos/power.nix` overrides both with `mkForce`: `"ondemand"` and
  `false`.
- `ondemand` does not exist under intel_pstate. The running governor is `powersave`,
  and power-profiles-daemon sets the real performance level.
- `services.tlp` (in `cpu.nix`) and `services.auto-cpufreq` (in `power.nix`) are
  `enable = false` but keep long settings blocks that nothing reads.

A reader cannot tell from the files what actually controls CPU power on razer.

## Proposed outcome

- **O1.** After a deploy and a user-bus reload on razer, the journal has no
  dbus-broker "Ignoring duplicate name" lines, on either the user bus or the system bus.
- **O2.** Razer's config holds one statement of who controls CPU power:
  power-profiles-daemon. It has no `cpuFreqGovernor`, no `powertop` setting, and
  no disabled `tlp` or `auto-cpufreq` blocks.
- **O3.** Runtime behaviour is unchanged:
  - the governor is still `powersave`;
  - power-profiles-daemon is active and switches profiles;
  - D-Bus services still activate: gnome-keyring secrets, portals, ibus, upower;
  - USB input devices are not suspended, since powertop stays off.

## Affected users and systems

- razer (laptop), the owner's desktop session and the greeter session.
- If the duplicates come from a shared module (`modules/` or `home/`), p620 and
  p510 build the changed code too.

## Constraints

- p510 must not be built or deployed without the owner's OK.
- Keep `usbcore.autosuspend=-1` and powertop disabled. They were added on purpose
  to stop input devices from being suspended.
- Do not change the NVIDIA PRIME mode, the hibernate targets or the openrazer
  greeter failure. Those are separate decisions from the same review.
- Deploy razer with `just deploy-via-p620 razer`, after a bus announcement.

## Open questions

1. p620 was unreachable during the review. If the duplicate registrations come from
   a shared module, should this task fix them for every host, or stay razer-only?
   Recommended: fix them at the source for every host. The change only removes
   duplicates.
