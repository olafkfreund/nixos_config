{ config
, pkgs
, lib
, hostUsers
, hostTypes
, inputs
, ...
}:
let
  vars = import ./variables.nix { };
  fleet = import ../common/fleet.nix;
in
{
  # Use workstation template and add P620-specific modules
  imports = hostTypes.workstation.imports ++ [
    # Hardware-specific imports
    ./nixos/hardware-configuration.nix
    ./nixos/screens.nix
    ./nixos/power.nix
    ./nixos/boot.nix
    ./nixos/amd.nix
    ./nixos/usb-power-fix.nix # Fix USB mouse freezing issues
    ./nixos/aqc107-link-pin.nix # Pin Aquantia AQC107 to 1G to dodge AER flapping
    ./nixos/dns-fallback.nix # systemd-resolved with public DNS fallback (issue #564)
    ./nixos/schedule-watchdog.nix # starts nixarchy workflows GitHub skipped (nixarchy#1942)
    ./nixos/tailscale-serve.nix # Tailscale Serve for /router (LiteLLM, Phase 2)
    ./nixos/cpu.nix
    ./nixos/memory.nix
    ./nixos/load.nix
    ./themes/stylix.nix # Re-enabled after upstream cache fix
    ./nixos/nixarchy.nix # Omarchy desktop, as an extra session
    ./nixos/omabroadcast.nix # OmaBroadcast live video app, testing (#3087)
    ../common/nixos/dev-workstation.nix

    # P620-specific additional modules
    ../../modules/development/default.nix
    ../../modules/security/secrets.nix
    ../../modules/secrets/api-keys.nix
    ../../modules/security/agent-user.nix # coding agents as their own user, without sudo (#3677)
    ../../modules/containers/docker.nix
    ../../modules/containers/k3d.nix # k3d (k3s in Docker) cluster — ArgoCD + factory/fides workloads
    ../../modules/scrcpy/default.nix
    ../../modules/services/ollama.nix # local Ollama coding-model server (RX 7900 XTX, ROCm)
    ../../modules/services/litellm-router.nix # Anthropic-compat proxy → Ollama (Phase 2)
    ../../modules/services/whisper-server.nix # voice-input transcription HTTP API (port 9300, loopback + tailnet)
    ../../modules/services/meeting-transcribe.nix # meet CLI: record → whisperX → Ollama summary
    ../../modules/services/audible-sync.nix # audible-sync: download + decrypt Audible library to .m4b
    ../../modules/services/nixarchy-runner.nix # Self-hosted CI for nixarchy's VM checks
    ../../modules/services/wakapi.nix # editor time tracking, loopback only (#3425)
    ../../modules/nix/guarded-upgrade.nix
    ../../modules/programs/agent-voice.nix
    ../../modules/programs/agent-usage.nix
    ../../modules/programs/claude-swarm-reaper.nix
  ];
  host.class = "workstation";
  # Stages razer's closure each night and switches p620 itself after draining
  # its CI runners; the drain was tested live on 2026-11-27 (nixarchy#1967).
  features.agentUser.enable = false; # #3677: off by owner decision 2026-12-14 (no manual setup wanted)

  features.guarded-upgrade = {
    enable = true;
    autoActivate = true;
  };

  # nixarchy's install and ISO checks need KVM, an hour, and 16 GB of build
  # directory. See modules/services/nixarchy-runner.nix.
  #
  # p620 joins p510 in the same label pool rather than replacing it: both carry
  # `nixos`/`kvm`/`big`, so GitHub hands a job to whichever is free. That is the
  # point -- p510 alone could take two jobs, and a release build owning it for
  # hours is what made the install check go a day without a CI result.
  # Lowest best-effort I/O priority for builds and the CI VMs they spawn (BFQ,
  # see hardware-configuration.nix). Not "idle": that starves the install
  # checks' 30-minute timeout while syncthing and k3s keep the disk busy.
  nix.daemonIOSchedClass = "best-effort";
  nix.daemonIOSchedPriority = 7;

  services.nixarchy-runner = {
    # VM images agents leave here; the module prunes old ones (#1809).
    vmImageDir = "/mnt/data/vmtest";
    enable = true;

    # Lexar EQ790 1 TB NVMe (#3194). Two runners peaked at about 64 GB;
    # still four runners, drop to 3 if the peak nears the disk size.
    buildDir = "/mnt/build/nix";
    instances = 4;
  };

  # Choose networking profile: "desktop", "server", or "minimal"
  features.networking.profile = "desktop"; # Switch to desktop profile for GNOME NetworkManager integration

  # Consolidated networking configuration
  networking = {
    # Set hostname from variables
    inherit (vars) hostName;

    # Note: Tailscale is enabled via services.tailscale (built-in NixOS module)
    # Custom networking.tailscale module was removed during anti-pattern cleanup

    # NetworkManager DNS handoff to systemd-resolved configured in
    # ./nixos/dns-fallback.nix (issue #564).

    # Pin this host's own Tailscale MagicDNS name as a safety net in case the
    # tailscaled→resolved D-Bus push hasn't fired yet at boot (e.g. during
    # nixos-rebuild switch). Local dev tools whose auth callbacks redirect to
    # the tailnet hostname would otherwise time out.
    extraHosts = ''
      ${fleet.p620.tailnet} p620.tail833f7.ts.net
    '';

    # Firewall disabled - P620 is inside a secure network
    firewall.enable = lib.mkForce false;
  };

  # Tailscale VPN using built-in NixOS service
  services.tailscale = {
    enable = true;
    useRoutingFeatures = "both"; # Can route and accept routes
    openFirewall = true;
  };

  ai.providers = {
    enable = true;
    defaultProvider = "openai"; # P620-specific override: use OpenAI as default instead of Anthropic
    enableFallback = true;
    openai.enable = true;
    anthropic.enable = true;
    gemini.enable = true;
  };

  # Local Ollama coding-model server on RX 7900 XTX (ROCm).
  # Phase 1 of docs/plans/2026-05-22-ollama-p620-litellm-design.md.
  # Defaults: qwen3.6:27b persistent + gemma4:26b on-demand (5min unload).
  # Bound to 0.0.0.0:11434 (all interfaces) with OLLAMA_ORIGINS=* so other
  # hosts on the tailnet can hit it. p620's firewall is disabled, so
  # ollama-ingress-guard (#3391) refuses port 11434 to anything but loopback,
  # the tailnet and allowedSubnets.
  # Model blobs land on /mnt/data (938GB ext4 disk) instead of root /.
  features.ollama-server = {
    enable = true;
    host = "0.0.0.0";
    # The k3d-factory cluster's Docker bridge; update it if the cluster is recreated on another subnet.
    allowedSubnets = [ "172.18.0.0/16" ];
    modelsDir = "/mnt/data/ollama/models";
    # The card is an RX 7900 XT with 20 GB, not 24. qwen3.8:27b (~18GB Q4) plus
    # its 32K KV cache filled it on 2026-11-17 and Hyprland crashed (amdgpu
    # "Failed to pin framebuffer: -ENOMEM"). Keep 3 GiB free for the desktop;
    # whatever does not fit then runs on the CPU, slower but without a crash.
    # MAX_LOADED_MODELS=1 (module) evicts it before loading any on-demand model.
    gpuOverhead = 3 * 1024 * 1024 * 1024;
    persistentModels = [ "qwen3.8:27b" ];
    # qwen2.5:7b is here for p510, not for this host: audiobook-mcp and
    # audiobook-import use it for strict-JSON metadata extraction, and their
    # ollama moved here when p510's was switched off (its 490W PSU cannot
    # carry the GPUs). Dropping it silently breaks audiobook imports.
    onDemandModels = [
      "qwen2.5-coder:14b"
      "gemma4:e4b"
      "gemma4:12b"
      "qwen2.5:7b"
      # MoE: 17.7GB IQ4_XS + 32K KV fits the 24GB card; ollama's own qwen3.6:35b-a3b (21.7GB) spills to CPU (#2467).
      "hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ4_XS"
    ];
    # The model supports 256K but ollama caps every request at 4096 unless
    # told otherwise. 32K is what the ~6GB left above the weights pays for —
    # cheap here because qwen3.8 runs full attention on only 16 of 64 layers,
    # so the KV cache grows far slower with context than a standard 27B.
    contextLength = 32768;
    # Ollama cloud-models access (Ollama Turbo / hosted). Raw key in agenix;
    # the daemon's preStart composes /run/ollama/cloud-env at unit start.
    cloudApiKeyFile = config.age.secrets."api-ollama".path;
  };

  # LiteLLM router — Anthropic-compat proxy fronting Ollama (Phase 2).
  # Loopback + tailnet only (unit address filter); global :4000 closed.
  # Master key stored in agenix (secrets/litellm-master-key.age).
  #
  # Off since 2026-08-28: litellm cannot boot under the fastapi nixpkgs now
  # ships. litellm 1.97.0 (still the newest in nixpkgs AND in unstable) reads
  # fastapi.dependencies.utils.get_flat_dependant, which fastapi 0.141.1 no
  # longer exports. The ImportError is caught and the fallback then dies as
  # `ModuleNotFoundError: No module named 'proxy_server'`, which is what the
  # journal shows and which hides the real cause.
  #
  # Not fixable by moving version. The fastapi>=0.140.7 fix (BerriAI/litellm
  # PR 35773) merged 2026-08-09 and is already inside 1.97.0; what remains is
  # issue 36922, whose fix (PR 38080) is unmerged. Pinning an older fastapi
  # would work but drags a deep, uncached Python rebuild behind it for one
  # leaf service.
  #
  # It had been restart-looping every 5s since the 2026-08-28 08:48 deploy,
  # burning about half a core, and its exit 4 masked genuine unit failures on
  # every p620 deploy. tailscale-serve is mkIf'd on this flag and goes with it.
  # Re-enable once nixpkgs carries a litellm containing PR 38080.
  features.litellm-router.enable = false;

  # Whisper.cpp HTTP transcription server — backend for the `voice-input`
  # client on razer + p620. Port 9300 answers loopback and the tailnet only
  # (unit address filter). whisper-model-fetch downloads ggml-base.en
  # (~150MB) into /var/lib/whisper before the first start.
  features.whisper-server = {
    enable = true;
    model = "base.en";
    vulkan = true;
  };

  # Meeting transcribe — p620 is BOTH a client (records its own meetings)
  # AND the processor (whisperX + Ollama run here, razer offloads via SSH).
  # Diarization auto-enables once `secrets/api-huggingface.age` exists;
  # until then meet-process falls back to plain transcription.
  age.secrets = lib.mkMerge [
    (lib.mkIf (builtins.pathExists ../../secrets/api-huggingface.age) {
      api-huggingface = {
        file = ../../secrets/api-huggingface.age;
        # meet-process runs as the user, not root, and guards diarization on
        # `[[ -r $HF_TOKEN_PATH ]]`. agenix defaults to root:root 0400, so that
        # test failed silently: whisperX ran without --diarize, produced a
        # transcript with no SPEAKER_XX labels, and the summarizer then looped
        # forever trying to fill the SPEAKER_XX fields the prompt demands.
        owner = "olafkfreund";
        mode = "0400";
      };
    })
    {
      nix-signing-key = {
        file = ../../secrets/nix-signing-key-p620.age;
        owner = "root";
        mode = "0400";
      };
    }
  ];
  nix.settings.secret-key-files = config.age.secrets.nix-signing-key.path;
  features.meetingTranscribe = {
    enable = true;
    processHost = "local";
    installProcessor = true;
    huggingfaceTokenFile =
      if builtins.pathExists ../../secrets/api-huggingface.age
      then config.age.secrets."api-huggingface".path
      else null;
    ollamaUrl = "http://localhost:11434";
    userName = "Olaf";
    userEmail = "olaf@freundcloud.com";
  };

  # Audible-sync — download + decrypt your Audible library locally on p620.
  # One-time setup after deploy: `audible quickstart`, then `audible-sync`.
  features.audibleSync.enable = true;

  # AI production dashboard and load testing removed - were non-functional services consuming resources

  # AI alerting removed - was non-functional, handled by DEX5550 monitoring server via Prometheus/Grafana/Alertmanager

  # NVIDIA GeForce NOW cloud gaming (official Flatpak)
  # DISABLED: GeForce NOW Linux beta doesn't support AMD GPUs (p620 has RX 7900)
  # Use browser instead: chromium --app=https://play.geforcenow.com
  modules.services.geforcenow.enable = false;

  # Use the new features system instead of multiple lib.mkForce calls
  features = {
    development.precommit = true; # Activates modules/development/pre-commit.nix.

    virtualization.waydroid.disableGbm = false;

    cloud.azure = true;

    ai.mcp.servers.grafana = true;

    email = {
      enable = true;
      neomutt.enable = false;
      ai.enable = true;
      ai.provider = "openai";
      notifications.enable = true;
      notifications.highPriorityOnly = true;
    };

    programs.yt-x.enable = true; # Terminal YouTube browser

  };

  # k3d cluster — Phase 2 of docs/plans/2026-08-20-k3d-p510-to-p620-migration.md.
  # Migrated off p510, whose 490W PSU cannot power its two GPUs (three hard
  # power cuts on 19/20 Aug 2026). ArgoCD reconstructs all 37 apps from
  # github.com/olafkfreund/factory-gitops, so only PV data moves.
  #
  # p510 keeps running its own copy until Phase 6 — both clusters exist in
  # parallel during the cutover, which is what makes rollback trivial.
  modules.containers.k3d = {
    enable = true;

    # On the BIWIN /mnt/code (Issue #2189): /mnt/data is a QLC disk whose
    # fsync stalls under bulk writes crash-looped postgres. The k3d backups
    # follow storageDir to /mnt/code/k3d/backups.
    #
    # VERIFY AFTER FIRST CREATE that the containers actually bind this path:
    #   docker inspect k3d-factory-server-0     #     --format '{{range .Mounts}}{{.Source}} -> {{.Destination}}{{println}}{{end}}'
    # On p510 this setting never took effect — the containers predate the
    # change and k3d does not re-bind an existing container, so the cluster
    # has been writing to the module default the whole time.
    storageDir = "/mnt/code/k3d/storage";

    # Second node so TFactory can drop its RWO repo PVC (#2438, TFactory
    # #1160). Takes effect only on a cluster recreate: k3d never adds nodes
    # to the running cluster, so this changes nothing until then.
    agents = 1;

    argocd.enable = true;
    tailscaleAuthKey.enable = true;
    factorySecrets.enable = true; # durably seed factory ns Secrets from agenix

    # Per-commit factory images otherwise fill the disk: 651GB was reclaimed by
    # hand on p510 on 2026-08-13. This host is tighter than p510 was — Docker's
    # real store used to be /var/lib/containerd on /, which had grown to 168GB
    # before a 143GB build-cache prune on 2026-08-20. It is now on the Lexar
    # build disk (/mnt/build, #3208). Saturday keeps it off p510's
    # Sunday window so the two hosts do not GC simultaneously.
    imageGc = {
      enable = true;
      dates = "Sat 04:00";
    };

    # Bind the kube API to p620's tailnet IP so kubectl works from any tailnet
    # device (https://100.69.100.115:6443). k3d 5.x does not honour "0.0.0.0"
    # (it produces empty Docker PortBindings), so an explicit IP is required.
    # Tailnet IPs are stable per-device. Auth gates on the kubeconfig bearer
    # token, as on p510.
    #
    # 6443 is free here: the hecate-dev / hecate-remote demo clusters that used
    # ephemeral ports were deleted 2026-08-20.
    apiHostBind = fleet.p620.tailnet;
    apiPort = 6443;
  };

  features.flux.enable = true; # phone link, #2905
  features.agent-usage.enable = true; # weekly agent usage review, #3376 (timer off: two manual weeks first)
  features.wakapi.enable = true; # editor time for the Nexus dashboard, #3425
  features.logging.enableFiltering = true; # Enable logging configuration for noise reduction

  scrcpyWifi.enable = true;

  # Temperature dashboard script
  scripts.tempDashboard.enable = true;

  # Advanced CPU monitoring script for Waybar

  # Dotted paths, NOT a `modules = { ... }` block. This file already sets
  # modules.containers.k3d above, and older Nix rejects mixing the two forms
  # for the same parent: "attribute 'containers' already defined". Nix 2.34
  # merges them happily, which is why this evaluated locally while every CI
  # run failed — CI pins an older Nix via cachix/install-nix-action@v27.
  # Keeping one style throughout removes the version dependency.

  # Docker configuration
  modules.containers.docker = {
    enable = true;
    users = hostUsers; # Use all users for this host
    rootless = false;
    # The store and its volumes live on the Lexar build disk (#3208, #3259).
    dataRoot = "/mnt/build/docker";
    gc = {
      enable = true;
      minFreeSpace = "200GB";
    };
  };
  # Docker uses containerd's image store, which ignores dataRoot (Issue #2182).
  virtualisation.containerd.settings.root = "/mnt/build/containerd";

  # Create system users for all host users
  users.users = lib.genAttrs hostUsers (username: {
    isNormalUser = true;
    description = "User ${username}";
    extraGroups = [
      "wheel"
      "networkmanager"
      "render"
      "ydotool" # /run/ydotoold/socket access for the voice-input client
      "libvirtd" # read-write libvirt socket; without it virt-manager gets "access denied by policy"
    ];
    # Bash is the login shell (see modules/common/base-user.nix); zsh stays
    # installed as the rollback path.
    shell = pkgs.bashInteractive;
    # Run user services even when not logged in so headless user units
    # (e.g. the GNOME Remote Desktop headless service wired by
    # modules/desktop/gnome-remote-desktop.nix) keep working at boot
    # before someone logs in via TTY/SSH/desktop session.
    linger = true;
  });

  # Remove duplicate user configuration - use the one above that handles all hostUsers
  # users.users.${vars.username} is now handled by the genAttrs above

  # Consolidated services configuration
  services = {

    # NixOS Update Checker - Safe update detection and management
    nixos-update-checker = {
      enable = true;
      flakeDir = "/home/olafkfreund/.config/nixos";
      checkInterval = "monthly"; # Check for updates monthly
      enableMotd = false; # MOTD disabled - /etc is immutable in NixOS
    };

    # GNOME Remote Desktop - Enable RDP and VNC access
    gnome.gnome-remote-desktop = {
      enable = true;
    };

    # Avahi for service discovery (helps with remote desktop discovery)
    avahi = {
      enable = true;
      nssmdns4 = true;
      # LAN only: one socket joins mDNS per interface, and Docker's ~30 bridges
      # exhaust igmp_max_memberships (20), leaving avahi deaf on enp1s0 (#2293).
      settings = {
        server.allow-interfaces = [ "enp1s0" ];
        publish = {
          disable-publishing = false;
          publish-addresses = true;
          disable-user-service-publishing = false;
        };
      };
    };

    # X server configuration
    xserver = {
      videoDrivers = [ "${vars.gpu}gpu" ]; # Correct way to set the video driver
    };

    # File systems and services
    nfs.server = lib.mkIf vars.services.nfs.enable {
      enable = true;
      inherit (vars.services.nfs) exports;
    };

    # ClamAV configuration
    clamav = {
      daemon.enable = true; # Enable clamd (ClamAV daemon)
      updater.enable = true; # Enable freshclam (virus database updater)
    };

    # Hardware-specific configurations
    udev = {
      # omgato: Stream Deck (vendor 0fd9) uaccess rule, so deck access does
      # not depend on an unrelated generic hidraw rule (#1978).
      packages = [ pkgs.via pkgs.customPkgs.omgato ];
      extraRules = builtins.concatStringsSep "\n" [
        ''ACTION=="add", SUBSYSTEM=="video4linux", DRIVERS=="uvcvideo", RUN+="${pkgs.v4l-utils}/bin/v4l2-ctl --set-ctrl=power_line_frequency=1"''
        ''KERNEL=="hidraw*", SUBSYSTEM=="hidraw", MODE="0660", TAG+="uaccess"''
      ];
    };
  };


  # System packages
  environment.systemPackages = (with pkgs; [
    rocmPackages.llvm.libcxx
    via
    looking-glass-client
    scream
    vim
    wally-cli
    nix-doc # Interactive Nix documentation tool
    customPkgs.rmux # Rust tmux-compatible multiplexer + typed SDK for agent orchestration
    # Remote desktop
    rustdesk-flutter
    # Messaging applications
    karere # GTK4 WhatsApp client
    # Qt theme control tools for Stylix
    libsForQt5.qt5ct
    kdePackages.qt6ct
    # Custom qwen-code package - disabled due to npm registry network errors (HTTP/2 framing layer issue)
    # (callPackage ../../home/development/qwen-code/default.nix { })
    # yt-x terminal YouTube browser
    inputs.yt-x.packages.${pkgs.stdenv.hostPlatform.system}.default
  ]) ++ (with pkgs.gst_all_1; [
    # GStreamer full plugin set — explicit system-level install so
    # gst-inspect-1.0 / gst-launch-1.0 and ad-hoc media tooling find
    # codecs reliably (GNOME pulls these in transitively but only
    # exposes them inside app wrappers, not on the system GST_PLUGIN_PATH).
    # Tracks nixpkgs-unstable's current GStreamer 1.26.x stable.
    #
    # NOTE: `gstreamer` itself has `meta.outputsToInstall = ["bin"]` —
    # the default add gives ONLY the gst-* CLI tools, NOT the core
    # plugins (coreelements: fakesink, identity, queue, tee, …). We must
    # explicitly add `gstreamer.out` to get libgstcoreelements.so onto
    # GST_PLUGIN_SYSTEM_PATH_1_0. Without it, anything using `fakesink`
    # (e.g. YetAnotherRadio's playbin3 video-sink stub) fails with
    # "GStreamer plugin missing".
    gstreamer
    gstreamer.out
    gst-plugins-base
    gst-plugins-good
    gst-plugins-bad
    gst-plugins-ugly
    gst-libav
    # gst-plugin-pipewire is NOT in gst_all_1 — the PipeWire GStreamer
    # plugin ships inside the pipewire package itself (libgstpipewire.so
    # under pipewire's lib output). The active services.pipewire wires it.
    # gst-vaapi removed in GStreamer 1.28 — VAAPI HW accel now lives in the
    # `va` plugin inside gst-plugins-bad (already listed above).
    gst-plugins-rs
  ]);

  # Hardware features
  hardware = {
    keyboard.qmk.enable = true;
    flipperzero.enable = true;
  };

  # File systems
  #
  # /mnt/media is hosted on p510 over NFSv3. The previous default of
  # `hard` mount semantics meant every process touching this path
  # (file managers, COSMIC indexers, mpd, etc.) blocked indefinitely
  # whenever the link to p510 hiccuped. The on-board AQC107 has been
  # emitting bursts of corrected PCIe AER errors, which manifested as
  # 50%+ IO-pressure stalls and a sluggish desktop.
  #
  # New options:
  #   soft+timeo+retrans  - fail an RPC after 5 s × 3 instead of blocking forever
  #   mount-timeout=15    - bound first access; `bg` would make it infinite (systemd.mount(5))
  #   noauto+automount    - mount on first access, not at boot
  #   idle-timeout        - auto-unmount after 5 min idle so a flap can't
  #                         poison long-running sessions
  #   rsize/wsize         - 1 MiB I/O units (matches what the server already serves)
  #   noatime             - skip atime updates over the wire
  #
  # Read-mostly media share, so `soft` is acceptable here - data
  # corruption from a half-finished write is not in scope.
  fileSystems."/mnt/media" = {
    # LAN IP, not p510.lan: the router change dropped the .lan search domain,
    # so the name no longer resolves and the automount hangs. Keep a DHCP
    # reservation for 192.168.1.64 on the router to stop this drifting again.
    device = "${fleet.p510.lan}:/mnt/media";
    fsType = "nfs";
    options = [
      "noauto"
      "x-systemd.automount"
      "x-systemd.idle-timeout=300"
      "soft"
      "timeo=50"
      "retrans=3"
      "x-systemd.mount-timeout=15"
      "noatime"
      "rsize=1048576"
      "wsize=1048576"
    ];
  };

  # Consolidated systemd configuration
  systemd = {
    # Network configuration now handled by desktop profile (NetworkManager)
    # systemd-networkd conflicts removed

    services = {
      # Network wait services now handled by desktop profile
      fwupd.serviceConfig.LimitNOFILE = 524288;

      # No blank data-root on / when the build disk, which also holds the volumes, is missing (#3259).
      docker.unitConfig.RequiresMountsFor = [ "/mnt/build" ];
      containerd.unitConfig.RequiresMountsFor = [ "/mnt/build" ];

      # Never prune the old copy under a missing /mnt/build bind (#3194).
      nixarchy-vm-image-prune.unitConfig.ConditionPathIsMountPoint = "/mnt/data/vmtest";
    };

    tmpfiles.rules = [ "d /mnt/build/vmtest 0755 olafkfreund users -" ];

  };

  # Storage performance optimization
  storage.performanceOptimization = {
    enable = true;
    profile = "performance";

    filesystemOptimization = {
      enable = true;
      cacheOptimization = true;
    };

    tmpfsOptimization = {
      enable = true;
      # tmpSize = "" on purpose: /tmp stays on disk.
      #
      # This module writes fileSystems."/tmp", which becomes an /etc/fstab entry
      # and a generated tmp.mount -- and that BEATS boot.tmp.useTmpfs in
      # hosts/p620/nixos/boot.nix. Two subsystems were declaring /tmp and only
      # one could win, which is how setting useTmpfs = false in #1636 silently
      # shrank /tmp from 32G to this 16G rather than moving it to disk.
      #
      # Builds go in $TMPDIR and this machine unpacks cef-binary and friends a
      # dozen at a time, so /tmp wants the 916G NVMe, not a slice of RAM.
      # /var/tmp and /dev/shm keep their tmpfs; neither is a build directory.
      tmpSize = "";
      varTmpSize = "2G";
      devShmSize = "50%";
    };
  };

  # AI-powered automated performance tuning removed - was non-functional and consuming resources

  # Agenix identity configuration - use only host keys for system activation
  # This ensures secrets can be decrypted during boot when only root has access
  age.identityPaths = [
    "/etc/ssh/ssh_host_ed25519_key" # Primary host key (Ed25519)
    "/etc/ssh/ssh_host_rsa_key" # Fallback host key (RSA)
  ];

  # Windows app integration - Re-enabled after upstream fix (v0.9.0)
  # features.winboat.enable = true; # DISABLED: Go 1.26 cross-compilation broken with mingw32 GCC 15

  # Package configurations
  nixpkgs.config = {
    permittedInsecurePackages = [
      "olm-3.2.16"
      "python3.12-youtube-dl-2021.12.17"
      "python3.13-youtube-dl-2021.12.17" # newsboat (RSS reader) pulls youtube-dl for URL extraction
      "python3.14-youtube-dl-2021.12.17" # newsboat (RSS reader) pulls youtube-dl for URL extraction
      "libsoup-2.74.3" # Temporary: Required by some GNOME packages until migration to libsoup-3
      "pnpm-10.29.2" # Newly marked insecure after nixpkgs bump on 2026-06-30 — pulled in by dev package set, audit + drop later
    ];
  };

  # ── RDP client, for connecting OUT to the other machines ────────────────
  #
  # For RDP servers elsewhere: our own hosts no longer serve RDP (nixarchy
  # removed hypr-rdp, #2510); between them use gliff. The package ships
  # xfreerdp, wlfreerdp and sdl-freerdp; `nixarchy remote connect` launches
  # sdl-freerdp, because upstream deprecated its Wayland client in the SDL3
  # client's favour and SDL3 needs no Xwayland hop.
  #
  # Reach it from Setup > Remote desktop > Connect to a machine, which
  # forwards a free local port over SSH and opens no port anywhere.
  programs.nixarchy.apps.freerdp.enable = true;

  # Deployed ~13 times a day, so the 14-day age GC alone kept ~220 generations (#3779).
  storage.garbageCollection = {
    enable = true;
    keepGenerations = 10;
  };
  nix.gc.dates = lib.mkForce "daily";
}
