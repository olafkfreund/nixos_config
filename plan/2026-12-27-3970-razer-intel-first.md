---
status: approved
issue: 3970
tiers:
  1: "standard — session and driver settings in four razer files; evaluation, a build and an EGL probe check it"
  2: "standard — one small user service with a self-check for its state logic; no root unit and no second writer"
  3: "standard — adds two opt-in boot entries; an evaluation proves the default entry's parameters do not change"
  4: "light — documentation"
reviewers:
  - codex (plan) # agent-team is on and steps 1 to 3 are standard
  - codex (diff) # fresh diff review; the manager (Claude Code) implements
files:
  - hosts/razer/variables.nix
  - hosts/razer/nixos/nvidia.nix
  - hosts/razer/nixos/nixarchy.nix
  - hosts/razer/nixos/power.nix
  - hosts/razer/nixos/boot.nix
  - hosts/razer/configuration.nix
  - modules/services/voice-power.nix
  - AGENTS.md # hardening exception for the new user unit
  - docs/architecture/infrastructure-notes.md
  - plan/2026-12-27-3970-razer-intel-first.md
dependencies: []
---

# Plan: razer uses the Intel GPU by default

## Why

On battery, razer (Blade 15 Advanced, Early 2021: i7-10875H, RTX 3080) draws 28-33 W, roughly 2-2.5 hours. The
NVIDIA GPU was awake for 27.4 of 30.6 seconds, although Hyprland's panel is on the Intel GPU. One reading showed it
using 18.5 W while nearly idle (`nvidia-smi` itself wakes it).

## Proposed outcome

- **O1.** Desktop apps start on the Intel GPU, and on battery the NVIDIA GPU is suspended at least 90% of an idle minute.
- **O2.** `nvidia-offload <app>` runs an app on the RTX 3080.
- **O3.** An external monitor still works when plugged in after login and when present at login.
- **O4.** Oma's speech recognition uses NVIDIA on AC power and the CPU on battery, and follows a change of power source.
- **O5.** The default boot entry keeps its three power-related parameters, and two extra entries offer the trial settings.
- **O6.** p510, which shares the NVIDIA profile, is unchanged.
- **O7.** Battery draw before and after is recorded in the issue.

## Design

Measured on razer on 2026-12-27:

| Test | Result |
|---|---|
| `eglinfo` with today's variables | opens `/dev/nvidia*` |
| `eglinfo` without `GBM_BACKEND` and `__GLX_VENDOR_LIBRARY_NAME` | still opens `/dev/nvidia*` |
| `eglinfo` also limited to Mesa's EGL vendor file | opens no `/dev/nvidia*`; renders on Intel |
| 64-bit and 32-bit `eglinfo` with both Mesa vendor files listed | each renders on Intel; neither opens `/dev/nvidia*` |
| `eglinfo` with NVIDIA's EGL vendor file and render offload | renders on the RTX 3080 |
| Whisper with `VK_DRIVER_FILES=/dev/null` | reports "no GPU found" and runs on the CPU |

**Intel by default.** Remove the NVIDIA session variables on razer, change PRIME from `sync` to `offload`, and turn on
fine-grained power management. Apps also need `__EGL_VENDOR_LIBRARY_FILENAMES` set to Mesa's vendor files, both 64-bit
and 32-bit. Hyprland must not start with that variable, because it may need NVIDIA's EGL for the HDMI and DisplayPort
outputs, which are wired to the NVIDIA GPU.

- A Hyprland fragment sets it with `hl.env` on the first `monitor.added` event. The graphics backend has started by then
  (`Compositor.cpp:341`), so the EGL vendors should already be loaded. The event should also come before
  `hyprland.start`, which launches the shell and exports the environment. Step 1 confirms both before anything merges.
- `omarchy-hyprland.service` gets a drop-in with `UnsetEnvironment=` for the variable, so a second login starts clean. Its
  `ExecStopPost` also removes the variable from the user manager, so a later GNOME session does not inherit it.
- O1 covers the Omarchy session only. GNOME keeps its normal driver choice.

**NVIDIA on request.** Our own `nvidia-offload` replaces the nixpkgs one, which does not undo the EGL limit.

**Voice.** Oma already swaps to its small CPU model (`base.en`) when Whisper finds no GPU. On battery we hide the GPU
from that one service. Accuracy on battery is therefore lower than with `large-v3-turbo`. One user service reads the AC
state every 30 seconds and is the only writer, so a quick unplug and replug always settles on the real state. It records
a state as applied only after the restart succeeded, so a failed restart is tried again.

**Boot settings.** `pcie_aspm=off` was added for an NVMe boot race (#464) that cannot be tested reliably, so the default
entry keeps all three parameters. Two specialisations add boot entries:

- `battery`: without `intel_idle.max_cstate=2` and `usbcore.autosuspend=-1`.
- `battery-aspm`: the same, also without `pcie_aspm=off`.

Each takes the parent's list, minus its exclusions, through `lib.mkForce`. A trial evaluation on 2026-12-27 left the
default list identical and removed exactly the named parameters from `battery`. Making either the default is a separate,
later decision with its own approval.

Rejected:

- **Turning NVIDIA off completely:** loses external monitors and CUDA.
- **`AQ_DRM_DEVICES`:** the panel is already driven by Intel, so pinning adds a udev rule for no measured gain.
- **Setting the EGL variable for the whole session:** Hyprland and GNOME would inherit it, which risks external monitors.
- **Switching voice from a udev rule and a root unit:** two quick power changes could leave the wrong state, and it needs
  root access to the user manager.
- **Limiting Vulkan drivers too:** not measured, and it can break 32-bit games.
- **`razer-laptop-control`:** archived, and support for this model is unconfirmed.

Risks, all on razer:

- An external monitor could fail. O3 is checked straight after the reboot; rollback is the previous boot entry.
- Something still unidentified wakes the GPU about every 10 seconds. If O1 fails after step 1, find the process before
  adding settings, and record the result under Deviations.
- Apps that use Vulkan may still open the NVIDIA GPU. Fine-grained mode should let it suspend again when idle.
- Oma restarts within 30 seconds of a power change, which cuts off a sentence in progress.
- A trial boot entry may fail to boot or lose a USB device. Choose the default entry to recover.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 Intel by default, NVIDIA suspended | runtime_suspended_time rises by at least 54000 ms in 60 idle seconds on battery without an external monitor; eglinfo started from a terminal and from the shell launcher names Intel | post-merge |
| O2 nvidia-offload works | eglinfo through nvidia-offload names the RTX 3080 | post-merge |
| O3 external monitor works | hotplug, login with a monitor attached, and a second login | post-merge |
| O4 voice follows the power source | a spoken request is recognised on AC and on battery, and the voice log names Vulkan and CPU respectively, also after a quick unplug and replug | post-merge |
| O5 default boot unchanged, two trial entries | nix eval of the full kernelParams lists, and both entries present in the built system | pre-merge |
| O6 p510 unchanged | p510 toplevel drvPath equal on the merge base and the branch, with system.configurationRevision forced to null on both | pre-merge |
| O7 draw recorded | battery readings before and after, posted on the issue | post-merge |

## Steps

1. `hosts/razer/variables.nix:44-58`, `hosts/razer/nixos/nvidia.nix:5-45`, `hosts/razer/nixos/nixarchy.nix`: Intel by
   default → verify by the O6 command, `just test-host razer`, and an evaluation showing `GBM_BACKEND` is unset.
   - `variables.nix`: drop both uses of `hardwareProfile.extraEnvironment`. Leave the shared profile alone.
   - `nvidia.nix`: `powerManagement.finegrained = true`, `prime.sync.enable = false`, `prime.offload.enable = true`.
     Leave `enableOffloadCmd` off and add a `writeShellScriptBin "nvidia-offload"` that exports
     `__NV_PRIME_RENDER_OFFLOAD=1`, `__VK_LAYER_NV_optimus=NVIDIA_only`, `__GLX_VENDOR_LIBRARY_NAME=nvidia`,
     `NVD_BACKEND=direct` and the NVIDIA EGL vendor file, then runs `exec "$@"`.
   - `nixarchy.nix`: install `~/.config/hypr/gpu-env.lua` with Home Manager, list `hypr.gpu-env` in
     `local.omarchy.keys.fragments`, and add the `omarchy-hyprland.service` drop-in. The variable holds
     `/run/opengl-driver/share/glvnd/egl_vendor.d/50_mesa.json` and the same path under `/run/opengl-driver-32`, joined by
     a colon. The wrapper lists both `10_nvidia.json` files the same way.
   - Before merging, confirm in Hyprland's source that `monitor.added` fires after the backend's EGL setup and before
     `hyprland.start`. If it does not, stop and bring the design back to the owner.
   Deps: none
   Traps: never build p510, only evaluate it; do not edit files under `~/.config/hypr` by hand.
   Skills: none
2. `modules/services/voice-power.nix` (new), `hosts/razer/configuration.nix`, `hosts/razer/nixos/nixarchy.nix:141-143`,
   `AGENTS.md`: voice follows the power source → verify by the self-check, `just test-host razer` and
   `systemd-analyze --user verify` on the built units.
   - `features.voice-power.enable` adds a user service, `voice-power`. `ExecStartPre` writes the first state; the main
     process then checks `/sys/class/power_supply/AC0/online` every 30 seconds.
   - It writes `$XDG_RUNTIME_DIR/voice-power.env` through a temporary file and a rename: `VK_DRIVER_FILES=/dev/null` on
     battery, nothing on AC. An unreadable `AC0` counts as AC, which is today's behaviour. On a change it runs
     `systemctl --user try-restart omarchy-voice.service`.
   - `omarchy-voice` gets `EnvironmentFile=-%t/voice-power.env`, `Wants=` and `After=voice-power.service`, and keeps
     `GGML_VK_VISIBLE_DEVICES=1`.
   - The self-check runs the script against a fake state file and a fake `systemctl`: AC, battery, unreadable, a quick
     flip, and a failed restart that is retried.
   Deps: 1
   Traps: `DynamicUser` does not apply to user units, so add the unit to the exceptions in `AGENTS.md`; keep the other
   hardening. The voice unit allows three starts in 60 seconds, so do not poll faster than every 30.
   Skills: none
3. `hosts/razer/nixos/boot.nix:34-58`, `hosts/razer/nixos/power.nix:37-67`: trial boot entries → verify by evaluating
   `boot.kernelParams` for the default and both specialisations (O5), and `just test-host razer`.
   - Add `specialisation.battery` and `specialisation.battery-aspm`, each with
     `boot.kernelParams = lib.mkForce (lib.subtractLists <exclusions> config.boot.kernelParams)`, where `config` is the
     parent's.
   - Remove the loop in `fix-suspend-issues` that sets every USB device to `on` after resume. It has no effect on the
     default entry, where autosuspend is off, and would undo the trial. `keep-usb-input-active` still protects the
     keyboard and mouse.
   Deps: none
   Traps: Secure Boot (lanzaboote) signs each entry, so parameters cannot be edited at the menu; `configurationLimit`
   stays 2, and `/boot` has 388 MB free. Check that the three entries share one kernel and initrd before deploying.
   Skills: none
4. `docs/architecture/infrastructure-notes.md`: add a razer GPU and battery section: the EGL finding, `nvidia-offload`,
   the voice switch, the two boot entries, and that external monitors and CUDA keep NVIDIA awake → verify by the
   pre-commit markdown check.
   Deps: 1, 2, 3
   Traps: never start a line with an issue number.
   Skills: none

## Post-merge

1. Before deploying, record the baseline for O7: on battery at 50% brightness, idle for 5 minutes, sample `BAT0`
   voltage and current. Do not run `nvidia-smi` while sampling.
2. Deploy with `just deploy-via-p620 razer`, confirm both trial entries with `bootctl list`, then ask the owner to
   reboot into the default entry.
3. Check O1 to O4 and repeat the O7 measurement.
4. The owner tries `battery` for a few days: cold boots, suspend and resume, keyboard, mouse and Bluetooth.
5. If that is clean, the owner tries `battery-aspm` for at least 10 cold boots, checking the journal for NVMe errors.
6. Record both results on the issue. Open a new issue to change the default if they are clean.

## Tests

- `just check-syntax` and `just test-host razer`: pass.
- `nix eval .#nixosConfigurations.razer.config.boot.kernelParams`: contains all three parameters; `battery` lacks two of
  them and `battery-aspm` lacks all three.
- `nix eval --raw .#nixosConfigurations.p510.config.system.build.toplevel.drvPath`, with the revision
  forced to null through `extendModules`: the same on the merge base and here. Evaluation only.

## Rollback

Choose the previous generation in the boot menu, or revert the PR and redeploy razer. No data is changed.

## Deviations

- Step 1: `nvidia-offload` unsets `__EGL_VENDOR_LIBRARY_FILENAMES` instead of listing NVIDIA's two vendor files. NVIDIA's
  EGL does not start for 32-bit Wayland programs on razer, with or without this change. With only NVIDIA listed they
  would fail; the default order falls back to Intel as it does today. 32-bit GLX does reach the RTX 3080.
- Step 1, found after the first deploy: the dGPU never slept, because `power/control` stayed `on`. The NixOS rule that
  sets `auto` matches the driver's `bind` event, and on razer that happens in the initrd. `nvidia.nix` now also sets it on
  the `add` event, which udev replays later in the boot.
- Post-merge 1: the owner chose to skip the baseline measurement for O7.
- Step 1, reverted in part on 2026-12-28 with the owner's approval: the dGPU no longer sleeps. Sleep was switched on at
  07:11; from 07:28 the driver logged GSP failures, then Xid 119 and 154, and the suspend at 15:24 hung razer. A second
  freeze at 18:39 left no log, so its cause is not proven. The driver has open reports of the same failure
  (NVIDIA/open-gpu-kernel-modules issues 1686 and 1048) and no known fix. `nvidia.nix` sets
  `NVreg_DynamicPowerManagement=0x00`, turns `finegrained` off and drops the `add` rule. Intel stays the default GPU.
  The suspended-GPU half of O1 is dropped, and O7 will show a smaller saving. Check this instead, after a reboot:
  `power/control` says `on`, `/proc/driver/nvidia/params` says `DynamicPowerManagement: 0`, and the kernel log has no Xid.

## Evidence

- 1: a42a096c5
- 1: `nvidia-offload eglinfo -B -p wayland` → NVIDIA GeForce RTX 3080 (64-bit); without the wrapper, Mesa Intel UHD
- 1: `nvidia-offload glxinfo -B` → NVIDIA GeForce RTX 3080 for 64-bit and 32-bit
- 1: `udevadm trigger --action=add --settle /sys/bus/pci/devices/0000:01:00.0` → power/control changed from on to auto
- 1: `nix eval --json .#nixosConfigurations.razer.config.boot.kernelParams` → has NVreg_DynamicPowerManagement=0x00, also in both trial entries (sleep reverted)
- O1: `cat /sys/bus/pci/devices/0000:01:00.0/power/runtime_suspended_time` → rose by 60394 ms in 60 seconds with control at auto
- 2: a42a096c5
- 2: 5971d6001
- 2: `nix build --print-build-logs <voice-power derivation>` → voice-power check: ok
- 3: da7137a9f
- 3: 5971d6001
- 3: `just test-host razer` → exit 0
- 4: d2574a53e
- O5: `comm -3 result/kernel-params /run/current-system/kernel-params` → no difference (each split into sorted lines)
- O5: `readlink -f result/{,specialisation/*/}{kernel,initrd}` → one kernel and one initrd; battery lacks two parameters, battery-aspm three
- O6: `cmp p510.base p510.new` → identical toplevel drvPath for the merge base and the branch, revision forced to null

## Review triage

- codex-plan r1: 8 findings
- codex-plan r1 F1 [blocker] the shell and user services start before the EGL setting, and a second login inherits it => fixed (plan/2026-12-27-3970-razer-intel-first.md)
- codex-plan r1 F2 [blocker] the EGL setting breaks 32-bit programs => fixed (plan/2026-12-27-3970-razer-intel-first.md)
- codex-plan r1 F3 [blocker] the voice switch can lose the final power state => fixed (plan/2026-12-27-3970-razer-intel-first.md)
- codex-plan r1 F4 [blocker] the udev command, privileges and module location are not designed => fixed (plan/2026-12-27-3970-razer-intel-first.md)
- codex-plan r1 F5 [blocker] steps 2 and 3 should be heavy => rejected: step 2 no longer has a root unit or concurrent writers; step 3 leaves the default entry unchanged, which an evaluation proves, and the owner opts in to each trial
- codex-plan r1 F6 [blocker] comparing p510 derivations fails because each embeds the git revision => fixed (plan/2026-12-27-3970-razer-intel-first.md)
- codex-plan r1 F7 the parameter filter is ambiguous and boot entries are not proven => fixed (plan/2026-12-27-3970-razer-intel-first.md)
- codex-plan r1 F8 the O1 and O4 checks can pass wrongly => fixed (plan/2026-12-27-3970-razer-intel-first.md)
- codex-diff r1: 2 findings
- codex-diff r1 F1 a power flip after a failed restart leaves the voice file in the wrong state => fixed (5971d6001)
- codex-diff r1 F2 the USB input guard never matches a device, so the trial entries would not protect the keyboard and mouse => fixed (5971d6001)
- codex-diff r2: 0 findings
