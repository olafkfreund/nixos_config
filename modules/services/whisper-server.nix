# whisper-server — local Whisper transcription HTTP API
#
# Wraps `whisper-server` from pkgs.whisper-cpp. Used by `voice-input` clients
# on razer + p620 to convert speech-to-text via a hold-to-talk hotkey.
#
# Default deployment: p620 hosts the server (it has the CPU/GPU budget),
# razer reaches it over the tailnet. p510 is irrelevant — headless.
#
# Service surface:
#   POST http://p620:9300/inference  multipart  file=@audio.wav  →  transcript
#
# Designed to be cheap to run idle: the binary memory-maps the model and
# only burns CPU when a request comes in. `vulkan = true` runs it on the GPU.
{ config
, lib
, pkgs
, ...
}:
let
  cfg = config.features.whisper-server;
  pkg = if cfg.vulkan then pkgs.whisper-cpp-vulkan else pkgs.whisper-cpp;

  # Shared by the server and the model fetch, so both own /var/lib/whisper.
  hardening = {
    DynamicUser = true;
    User = "whisper";
    StateDirectory = "whisper";
    StateDirectoryMode = "0750";
    ProtectSystem = "strict";
    ProtectHome = true;
    PrivateTmp = true;
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectControlGroups = true;
    RestrictAddressFamilies = [ "AF_INET" "AF_INET6" "AF_UNIX" ];
    RestrictNamespaces = true;
    LockPersonality = true;
    NoNewPrivileges = true;
    SystemCallFilter = [ "@system-service" "~@privileged" ];
  };
in
{
  options.features.whisper-server = {
    enable = lib.mkEnableOption "Whisper.cpp HTTP transcription server";

    port = lib.mkOption {
      type = lib.types.port;
      default = 9300;
      description = "TCP port for the HTTP inference endpoint.";
    };

    model = lib.mkOption {
      type = lib.types.str;
      default = "base.en";
      example = "small.en";
      description = ''
        ggml model name (passed to whisper-cpp-download-ggml-model). Sizes:
          tiny.en   ≈  40 MB, fastest, lowest accuracy
          base.en   ≈ 150 MB, good balance for short dictation
          small.en  ≈ 500 MB, more accurate, slower
          medium.en ≈ 1.5 GB
      '';
    };

    openFirewallOnTailscale = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Open the service port in the firewall on tailscale0. The unit's own
        address filter still limits peers to loopback, the tailnet and
        `allowedSubnets`.
      '';
    };

    allowedSubnets = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "192.168.1.0/24" ];
      description = "Extra CIDR ranges the server answers, beyond loopback and the tailnet.";
    };

    vulkan = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Use the Vulkan build and give the service the DRM render nodes.
        Without device access it silently falls back to the CPU.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # The server's address filter would block the download, so it runs here.
    # No RemainAfterExit: it reruns on every server start; the file check keeps that cheap.
    systemd.services.whisper-model-fetch = {
      description = "Download the whisper.cpp model";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];

      # A failed fetch fails the server's start job, so the retry lives here.
      # Downloads into a scratch directory and renames into place, so an
      # interrupted transfer never leaves a partial model that looks present.
      script = ''
        cd /var/lib/whisper
        model=${lib.escapeShellArg cfg.model}
        file="ggml-$model.bin"
        rm -rf .fetch.*
        for try in $(seq 1 10); do
          if [ -f "$file" ]; then
            exit 0
          fi
          tmp=$(mktemp -d -p . .fetch.XXXXXX)
          if ${pkg}/bin/whisper-cpp-download-ggml-model "$model" "$tmp" && [ -s "$tmp/$file" ]; then
            mv "$tmp/$file" "$file"
            rm -rf "$tmp"
            exit 0
          fi
          rm -rf "$tmp"
          echo "model download failed (try $try of 10)"
          [ "$try" -lt 10 ] && sleep 30
        done
        exit 1
      '';

      serviceConfig = hardening // {
        Type = "oneshot";
        TimeoutStartSec = "15min";
        PrivateDevices = true;
      };
    };

    systemd.services.whisper-server = {
      description = "whisper.cpp HTTP inference server";
      wantedBy = [ "multi-user.target" ];
      requires = [ "whisper-model-fetch.service" ];
      after = [ "whisper-model-fetch.service" ];

      environment = lib.mkIf cfg.vulkan {
        MESA_SHADER_CACHE_DIR = "/var/cache/whisper";
      };

      serviceConfig = lib.mkMerge [
        (hardening // {
          ExecStart = ''
            ${pkg}/bin/whisper-server \
              --model /var/lib/whisper/ggml-${cfg.model}.bin \
              --host 0.0.0.0 \
              --port ${toString cfg.port} \
              --threads 4
          '';

          PrivateDevices = !cfg.vulkan;
          MemoryDenyWriteExecute = false; # whisper-cpp JITs

          # Loopback, the Tailscale IPv4 and IPv6 ranges, and any extra subnets.
          IPAddressDeny = "any";
          IPAddressAllow = [ "localhost" "100.64.0.0/10" "fd7a:115c:a1e0::/48" ] ++ cfg.allowedSubnets;

          # Sized for base.en — bump MemoryMax if you switch to small/medium.
          # TasksMax needs to be generous: whisper-server spawns a thread
          # pool for HTTP serving plus worker threads; a tight cap (e.g. 64)
          # causes std::terminate("Resource temporarily unavailable") when
          # pthread_create returns EAGAIN.
          MemoryMax = "1G";
          TasksMax = 256;

          Restart = "on-failure";
          RestartSec = 5;
        })
        (lib.mkIf cfg.vulkan {
          DevicePolicy = "closed";
          DeviceAllow = [ "char-drm rw" ];
          SupplementaryGroups = [ "render" ];
          CacheDirectory = "whisper";
        })
      ];
    };

    networking.firewall.interfaces.tailscale0 = lib.mkIf cfg.openFirewallOnTailscale {
      allowedTCPPorts = [ cfg.port ];
    };
  };
}
