{ config
, pkgs
, lib
, ...
}: {
  hardware = {
    nvidia = {
      modesetting.enable = true;
      powerManagement.enable = true;
      powerManagement.finegrained = false; # see NVreg_DynamicPowerManagement below
      nvidiaPersistenced = false;
      # This machine has a GeForce RTX 3080 Laptop (GA104M, Ampere) -- read off
      # the running system, not the RTX 2070 Super / Turing this comment used to
      # claim. Open kernel modules are the supported path for Ampere and newer,
      # so the setting was right even while the reason given for it was not.
      open = true;
      nvidiaSettings = true;
      # beta (595.45.04) fails to build against kernel 7.1 — it includes
      # linux/of_gpio.h, removed in 7.x. latest (610.43.02) handles the removal.
      #
      # The Turing firmware (*_tu10x) is deleted: the GA104 only loads the
      # ga10x files, and the tu10x ones cost 14 MiB in every initrd on a
      # 511 MiB ESP -- the margin that lets boot.nix keep two generations
      # (#1954). Drop the override if razer ever gets a Turing card. `rm`
      # has no -f on purpose: if a driver renames the files, the build
      # fails instead of quietly keeping them.
      package = config.boot.kernelPackages.nvidiaPackages.latest.overrideAttrs (old: {
        # shortcut: re-patch the bin/ tools in two patchelf calls; patchelf 0.19.2 breaks the combined call (NixOS/nixpkgs#576412), drop once fixed upstream
        postFixup = (old.postFixup or "") + ''
          rm $firmware/lib/firmware/nvidia/*/*tu10x*
          for orig in $bin/origBin/*; do
            f=$bin/bin/$(basename $orig)
            rp=$(patchelf --print-rpath $f); int=$(patchelf --print-interpreter $f)
            install -m755 $orig $f
            patchelf --set-rpath "$rp" $f
            patchelf --interpreter "$int" $f
          done
        '';
      });

      prime = {
        sync.enable = false;
        offload.enable = true;
        intelBusId = "PCI:0:2:0";
        nvidiaBusId = "PCI:1:0:0";
      };
    };

    graphics = {
      enable = true;
      enable32Bit = true;
      extraPackages = with pkgs; [
        # Vulkan support
        # vulkan-validation-layers dropped: debug-only layer, broken build on
        # nixpkgs 1.4.350.0 (update_deps.py git-clones in the sandbox).
        vulkan-loader
        vulkan-tools

        # Video acceleration
        libva-vdpau-driver
        nvidia-vaapi-driver

        # Intel iGPU video decode (Optimus: the Intel chip drives the panel and
        # should do video, leaving the dGPU idle). Without this there is NO
        # Intel VA-API driver in the closure at all — /run/opengl-driver/lib/dri
        # had neither iHD nor i965 — so browsers and players fell back to
        # software decode and burned battery.
        #
        # Deliberately NOT paired with LIBVA_DRIVER_NAME=nvidia: forcing VA-API
        # at the dGPU on a hybrid laptop defeats exactly this. Leave the driver
        # unset so libva picks per-device.
        intel-media-driver

        # # CUDA support
        # cudaPackages.cudatoolkit
        # cudaPackages.cudnn
      ];
    };

    # Docker NVIDIA support
    nvidia-container-toolkit.enable = true;
  };

  environment = {
    systemPackages = with pkgs; [
      # nvidia-vaapi-driver
      libva
      libva-utils
      # Runs one app on the RTX 3080. The nixpkgs wrapper does not undo the Mesa-only EGL list from nixarchy.nix (#3970).
      (writeShellScriptBin "nvidia-offload" ''
        export __NV_PRIME_RENDER_OFFLOAD=1
        export __VK_LAYER_NV_optimus=NVIDIA_only
        export __GLX_VENDOR_LIBRARY_NAME=nvidia
        export NVD_BACKEND=direct
        unset __EGL_VENDOR_LIBRARY_FILENAMES # back to the default order: NVIDIA first, then Mesa
        exec "$@"
      '')
      # nvtop
      # mesa-demos
      # clinfo
      # virtualglLib
      # vulkan-loader
      # vulkan-tools
    ];
  };
  # Kernel parameters for better NVIDIA performance and stability
  boot = {
    kernelParams = [
      "nvidia-drm.modeset=1" # Required for Wayland
      "nvidia-drm.fbdev=1" # Fixes external-monitor flicker on niri: without a DRM
      # fbdev the NVIDIA driver drops the surface in the vblank callback on the
      # second dGPU-driven CRTC ("missing surface in vblank callback").
      "nvidia.NVreg_PreserveVideoMemoryAllocations=1" # Helps with suspend/resume
      "nvidia.NVreg_TemporaryFilePath=/tmp" # Fix for temp file issues
      # Keep the dGPU awake: its firmware can fail to restart after runtime sleep, and then suspend hangs the machine
      # (#3970, NVIDIA/open-gpu-kernel-modules#1686). Explicit, because the driver default turns sleep on for Ampere.
      "nvidia.NVreg_DynamicPowerManagement=0x00"
    ];

    # Early load NVIDIA modules
    initrd.kernelModules = [ "nvidia" "nvidia_modeset" "nvidia_uvm" "nvidia_drm" ];
  };

  # The CDI generator must not take docker/podman down or fail a switch
  # (#2853). After an nvidia bump the new driver can't talk to the loaded
  # kernel module until reboot, so don't re-run it at switch; the old spec
  # stays valid until then. Runtime wiring as on p510 (resilience.nix).
  systemd.services.nvidia-container-toolkit-cdi-generator = {
    restartIfChanged = false;
    requiredBy = lib.mkForce [ ];
    wantedBy = [ "docker.service" "podman.service" ];
    before = [ "docker.service" "podman.service" ];
  };

  # Create proper device nodes for NVIDIA.
  # Note the 0664 + video group: some configs float around using MODE="0666",
  # which makes the GPU nodes world-writable. Group ownership is enough.
  services.udev.extraRules = ''
    KERNEL=="nvidia_uvm", GROUP="video", MODE="0664"
    KERNEL=="nvidia*", GROUP="video", MODE="0664"
  '';

  # The NVIDIA shader cache grows without bound and is pure derived data —
  # prune anything untouched for a week. tmpfiles rather than a bespoke
  # service+timer: the `e` type is documented to accept shell-style globs and
  # apply age-based cleanup, which is exactly this job. (`d` does NOT glob —
  # a common mistake.) Cleanup runs via systemd-tmpfiles-clean.timer.
  systemd.tmpfiles.rules = [
    "e /home/*/.cache/nvidia - - - 7d"
  ];

  # Remove global Firefox/Chromium configs to avoid conflicts
  # These will be handled in individual user configurations
}
