{ config, lib, pkgs, ... }:
let
  # A trial boot entry: this host's kernel parameters without the named ones.
  without = params: {
    configuration.boot.kernelParams = lib.mkForce (lib.subtractLists params config.boot.kernelParams);
  };
in
{
  # Boot optimizations
  boot.loader.systemd-boot = {
    enable = true;
    # razer boots via lanzaboote, which writes a SIGNED kernel + initrd per
    # generation into a 511 MiB /boot that cannot grow without live media.
    # The initrd is large because NVIDIA stays in it for early KMS (PRIME
    # sync); nvidia.nix drops the unused Turing firmware to hold it at
    # ~117 MiB (#1954). Budget one initrd PER GENERATION: in practice every
    # nixpkgs bump produces a distinct one, even on the same kernel.
    #
    # The number that matters is limit + 1, not limit: the installer copies
    # the new kernel + initrd in BEFORE removing old ones. Only nhs runs the
    # ESP guard (scripts/check-boot-space.sh); deploy-via-p620, quick-deploy
    # and `just razer` do not, so the peak has to fit on its own.
    #
    #   per generation ~ 117 MiB initrd + 14 MiB kernel = ~131 MiB
    #   limit = 2, steady ~ 265 MiB used, ~246 MiB free (guard wants 200)
    #   limit = 2, peak   ~ 395 MiB, ~115 MiB headroom
    #   overflows only if the initrd grows past ~155 MiB
    #
    # History: 3 overflowed mid-install on 2026-08-12 with 149 MiB initrds,
    # leaving razer running a generation /boot could not boot. 1 was the
    # fix, at the cost of the boot-menu fallback. 2 is back because the
    # initrd shrank (149 -> 131 -> 117 MiB). If it grows again, the guard
    # falls back to one generation on nhs runs; the real fixes remain a
    # bigger ESP or dropping NVIDIA from the initrd.
    configurationLimit = 2;
    editor = false; # Disable bootloader editing for security
  };
  boot.loader.efi.canTouchEfiVariables = true;

  # For Razer with i7-10875H
  boot.kernelParams = [
    "intel_pstate=active" # Use Intel P-state driver
    "intel_idle.max_cstate=2" # Limit C-states for better responsiveness when needed
    "i915.enable_fbc=1" # Enable framebuffer compression
    "i915.enable_guc=2" # Enable graphics microcontroller
    # NVMe boot-race mitigations for kernel 7.0.x (issue #464):
    #   - pcie_aspm=off prevents L1 substates from delaying PCIe link training
    #     during the concurrent reset of two NVMe controllers (Samsung +
    #     Kingston). =default proved insufficient on 7.0.3 — Kingston's 8s
    #     D3 entry latency lost the race and triggered "Device not ready".
    #   - nvme_core.io_timeout=60 doubles the wait for CSTS.RDY so a slow
    #     controller becomes benign rather than fatal.
    # Removed: nvme.noacpi=1 — historically a Razer suspend workaround, but
    # actively harmful on 7.0.x because it suppresses the ACPI _PS0/_PR3
    # notifications the new pci_dev_wait() needs to know D3cold→D0 finished
    # before the NVMe driver issues its reset sequence.
    "pcie_aspm=off"
    "nvme_core.io_timeout=60"
    "button.lid_init_state=open" # Lid open state on boot
    # mitigations=auto (kernel default) — not "off". This host runs Secure Boot;
    # disabling every CPU vulnerability mitigation while hardening the boot chain
    # is a contradictory posture. Restore mitigations unless a measured perf need
    # justifies dropping them.
    "mitigations=auto"
  ];

  # Opt-in battery trials (#3970). The default entry keeps all three parameters; pcie_aspm=off guards the NVMe boot race
  # (#464), so it is tried apart from the other two.
  specialisation = {
    battery = without [ "intel_idle.max_cstate=2" "usbcore.autosuspend=-1" ];
    battery-aspm = without [ "intel_idle.max_cstate=2" "usbcore.autosuspend=-1" "pcie_aspm=off" ];
  };

  # For improved boot time
  boot.initrd.compressor = "zstd";
  boot.initrd.compressorArgs = [ "-19" "-T0" ];

  # Belt-and-braces: ensure NVMe-core is available in initrd. Linux 7.0
  # split some functionality from the main `nvme` module into `nvme_core`;
  # `nvme` (already from hardware-config) handles PCIe transport.
  boot.initrd.availableKernelModules = [ "nvme_core" ];

  # The hardware clock forgets the date across reboots, and this driver copies it to the system clock when it loads.
  # In the initrd that happens before systemd restores the last saved time, not after it.
  boot.initrd.kernelModules = [ "acpi_tad" ];

  # Kernel: trying linuxPackages_latest (7.0.1) on razer because 6.18.24 has a
  # boot regression with nvidia-open-595.58.03 + RTX 3080 Laptop (Ampere) — gen
  # 2443 was built with 6.18.24 + nvidia-open and failed to boot. 6.18.22 is
  # known-good (gen 2438, currently running). 6.17/6.19 are EOL'd in nixpkgs.
  # If 7.0.1 also fails to boot, fall back to pinning 6.18.22 via a separate
  # nixpkgs flake input. See: https://github.com/nixos/nixpkgs/issues/493618
  # Razer needs the latest kernel for hardware support (eGPU, Optimus, etc).
  # The previous override on this line also patched the openrazer kernel
  # module for the kernel-7.0.9 hid_report_raw_event() API change
  # (openrazer @ff30624). That fix has now landed in nixpkgs' packaged
  # openrazer, so reapplying our patch on top fails with "Reversed (or
  # previously applied) patch detected". Override slimmed to just the
  # kernel selection.
  # See: https://github.com/openrazer/openrazer/issues/2808
  boot.kernelPackages = pkgs.linuxPackages_latest;

  boot.plymouth.enable = true;
  boot.kernel.sysctl."vm.nr_hugepages" = 1024;
  # boot.kernel.sysctl = {
  #   "vm.max_map_count" = 1048576; # Helps with memory-mapped files for large models
  # };

  # Blacklist nova_core to prevent conflicts with proprietary NVIDIA drivers (nixpkgs #473350)
  boot.blacklistedKernelModules = [ "nova_core" ];
}
