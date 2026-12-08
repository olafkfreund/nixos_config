{ config
, lib
, pkgs
, ...
}:
# GitHub Actions runners for nixarchy's heavy checks.
#
# nixarchy has two checks that cannot run on a hosted runner, and the numbers
# are the reason rather than a preference: checks.install-iso builds a 5.6 GB
# image, boots it, and installs a 15.3 GB closure into a qcow2 -- about an hour
# wall clock and roughly 16 GB of build directory. A GitHub-hosted runner has
# 14 GB of disk and no nested virtualisation worth the name.
#
# Shared by every host that runs one. The two things that genuinely differ per
# machine are `buildDir` -- which disk absorbs those 16 GB -- and the runner's
# name, taken from the hostname. Everything else here was paid for once and
# should not have to be rediscovered on the next host: see the comments on
# `replace`, `extraPackages` and the absent `workDir`, each of which cost an
# evening.
let
  cfg = config.services.nixarchy-runner;
  suffix = i: lib.optionalString (i > 1) "-${toString i}";
in
{
  options.services.nixarchy-runner = {
    enable = lib.mkEnableOption "GitHub Actions runner for the nixarchy repository";

    url = lib.mkOption {
      type = lib.types.str;
      default = "https://github.com/olafkfreund/nixarchy";
      description = "Repository the runner registers against.";
    };

    buildDir = lib.mkOption {
      type = lib.types.path;
      example = "/mnt/games/nix-build";
      description = ''
        Where nix builds. Deliberately has no default: it is the setting that
        decides whether an ISO test finishes or wedges, and the right answer is
        a property of the host's disks rather than something this module can
        guess.

        Pick for sustained write throughput and free space, in that order. A VM
        test that runs out of room does not fail cleanly -- qemu takes an I/O
        error mid-install and the test hangs until something times out, which
        reads as flakiness rather than as a full disk. A slow disk fails the
        same way: an SMR drive collapses to single-digit MB/s once its cache
        band fills, and a 16 GB VM install is exactly that write pattern, so
        pointing builds at the roomiest disk in the machine can reproduce the
        hang it was meant to prevent.

        Note this is set machine-wide, not just for the runner: there is one
        nix daemon, so every build on the host follows. If the store is on a
        different filesystem, build output is copied rather than renamed at the
        end -- real, and the price of not building on the root filesystem.
      '';
    };

    instances = lib.mkOption {
      type = lib.types.ints.positive;
      default = 2;
      description = ''
        How many runners to register, and therefore how many jobs this machine
        will accept at once -- a runner takes one job at a time, so this is the
        only lever there is.

        Two by default. One meant a release build, which owns the machine for
        hours, queued every other check behind it; and because GitHub keeps
        only one pending run per concurrency group, a third arrival cancelled
        the waiting second. The install check went a whole day without a CI
        result on a day it passed repeatedly by hand.

        Raise it only against cores and RAM you can spare while a VM test is
        running. The point is to stop one long job monopolising the machine,
        not to parallelise the queue.
      '';
    };

    extraLabels = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "nixos" "kvm" "big" ];
      description = ''
        Labels the workflow selects on. `nixos` and `kvm` say what the machine
        is; `big` says it has room for the ISO test, so a future lighter runner
        can carry the same `nixos` label without being handed an hour-long job.

        Hosts sharing a label share a queue: GitHub hands a job to whichever
        matching runner is free. That is the point when you add a second
        machine, and it is also why a host that should not receive heavy jobs
        must not claim `big`.
      '';
    };

    minFree = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 100 * 1024 * 1024 * 1024;
      description = ''
        nix.settings.min-free on a runner host, in bytes. The shared 10 GiB
        floor is 1% of p620's store disk: nix collected nothing until an
        install VM was already short of room, and the failure arrived as a
        guest timeout eighty minutes in (nixarchy#663).
      '';
    };

    maxFree = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 200 * 1024 * 1024 * 1024;
      description = "nix.settings.max-free on a runner host, in bytes.";
    };

    vmImageDir = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = "/mnt/data/vmtest";
      description = ''
        Where agents working on nixarchy leave VM disk images (its CLAUDE.md
        section 5 sends them there instead of /tmp). Outside the store, so no garbage
        collection reaches them; it had grown to 144 G. When set, a daily
        timer deletes disk images older than vmImageMaxAgeDays. Only
        *.qcow2, *.img and *.raw: the same directory holds git worktrees,
        and age alone would delete somebody's uncommitted work.
      '';
    };

    vmImageMaxAgeDays = lib.mkOption {
      type = lib.types.ints.positive;
      default = 7;
      description = "Age, by modification time, past which a VM disk image is pruned.";
    };

    tokenFile = lib.mkOption {
      type = lib.types.path;
      default = config.age.secrets."api-github-token".path;
      defaultText = lib.literalExpression ''config.age.secrets."api-github-token".path'';
      description = ''
        A file holding a GitHub personal access token with `repo` scope. Not a
        registration token: those expire in an hour, and this service has to
        re-register itself after a rebuild with nobody present.

        This reuses the host's general GitHub credential rather than carrying
        its own. That secret is `0600 olafkfreund:users` and the runner runs as
        a dynamic user, which looks like it cannot work and does: the module's
        registration step is prefixed `+` in ExecStartPre, so systemd runs it
        as root, and it copies the token into the state directory for the
        service user. The original is then in InaccessiblePaths, so the runner
        process itself never sees it.

        The cost of sharing it is worth knowing: rotating the general token
        deregisters every runner using it, and the symptom is "the nightly
        stopped running" rather than anything that mentions a token.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # A running VM writes its image, so its mtime stays fresh; -xdev keeps the
    # walk off anything mounted beneath the directory.
    systemd = {
      services = lib.mkMerge [
        {
          nixarchy-vm-image-prune = lib.mkIf (cfg.vmImageDir != null) {
            description = "Prune old VM disk images under ${cfg.vmImageDir}";
            unitConfig = {
              ConditionPathIsDirectory = cfg.vmImageDir;
              # Never prune the hidden fallback copy when the VM mount is absent.
              RequiresMountsFor = [ cfg.vmImageDir ];
            };
            serviceConfig = {
              Type = "oneshot";
              User = "olafkfreund";
              ExecStart = "${pkgs.findutils}/bin/find ${cfg.vmImageDir} -xdev -type f ( -name *.qcow2 -o -name *.img -o -name *.raw ) -mtime +${toString cfg.vmImageMaxAgeDays} -print -delete";
              ProtectSystem = "strict";
              ReadWritePaths = [ cfg.vmImageDir ];
              ProtectHome = true;
              PrivateTmp = true;
              PrivateNetwork = true;
              NoNewPrivileges = true;
              ProtectKernelTunables = true;
              ProtectKernelModules = true;
              ProtectControlGroups = true;
              RestrictSUIDSGID = true;
              CapabilityBoundingSet = "";
            };
          };

          # Both of these, and the second is the one that actually decides it now.
          #
          # TMPDIR on the nix-daemon unit was the whole answer until nix grew a
          # `build-dir` setting, which defaults to /nix/var/nix/builds -- on the root
          # filesystem -- and takes precedence. On p510 that made the TMPDIR line go
          # quietly inert across a nix bump: it still read as correct, /home/nix-build
          # had zero entries after months, and every build had moved back to /. The
          # symptom was CI dying of ENOSPC on a machine with three disks, and the
          # error surfaced four levels above the cause as a failed ESP assertion
          # (#1643).
          #
          # Keep both. TMPDIR still governs anything that reads the environment
          # rather than the setting, and dropping it would move that half back to /
          # without any error saying so.
          nix-daemon.environment.TMPDIR = cfg.buildDir;
        }
        (lib.listToAttrs (map
          (i: lib.nameValuePair "github-runner-nixarchy${suffix i}" {
            unitConfig = {
              # A missing build disk must stop CI instead of sending builds to /.
              RequiresMountsFor = [ cfg.buildDir ];
              # The guarded upgrade closes admission with this marker: a start is
              # skipped, a running job is left alone (nixarchy#1967).
              ConditionPathExists = "!/var/lib/guarded-upgrade/runners-closed";
            };
          })
          (lib.range 1 cfg.instances)))
      ];
      timers.nixarchy-vm-image-prune = lib.mkIf (cfg.vmImageDir != null) {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "daily";
          Persistent = true;
          RandomizedDelaySec = "1h";
        };
      };
      # Root-owned and 0755: the daemon writes here as root, and nix refuses a
      # world-writable build directory outright.
      tmpfiles.rules = [
        "d ${cfg.buildDir} 0755 root root -"
        # nixarchy#2158: the nightly VM image's roots and the release staging.
        # 2770 root:kvm, the group every runner's dynamic user joins below.
        "d /nix/var/nix/gcroots/nixarchy-vm-image 2770 root kvm -"
        "d /mnt/build/nixarchy-release 2770 root kvm -"
      ];
    };

    nix.settings.build-dir = cfg.buildDir;

    # The caches nixarchy CI pulls from, trusted at the SYSTEM level, which is
    # the only level that works here.
    #
    # nixarchy's flake carries these in its own nixConfig, and its CI sets
    # accept-flake-config. That promotes them to CLIENT-specified settings,
    # and the daemon discards those from anyone not in trusted-users:
    #
    #   warning: ignoring the client-specified setting 'trusted-public-keys',
    #   because it is a restricted setting and you are not a trusted user
    #
    # printed by every VM job in the 2026-09-09 nightly. The consequence is
    # not cosmetic -- an untrusted key means the substituter is refused, so
    # the runner BUILDS what it could have downloaded. nixarchy's own
    # .github/actions/setup-nix works around it with the installer action's
    # extra-conf, but that writes system nix.conf only when it installs nix,
    # and here nix is already installed, so the action has nothing to write.
    #
    # trusted-users cannot fix it: the runner is a DynamicUser (see the secret
    # note above), so there is no stable name to trust. Trusting the KEYS
    # instead is both what actually applies and the narrower grant -- it
    # authorises two caches rather than authorising a user to set anything.
    #
    # Lists, because nix.settings.substituters and trusted-public-keys merge
    # across modules; modules/nix/nix.nix keeps the global pair and these add
    # to them rather than replacing them.
    nix.settings = {
      min-free = cfg.minFree;
      max-free = cfg.maxFree;
      substituters = [
        "https://nixarchy.cachix.org"
        "https://hyprland.cachix.org"
      ];
      trusted-public-keys = [
        "nixarchy.cachix.org-1:05JOuIlsQOWY2/5DQMq7JEA1hwlhgvmMWowMfka8mMM="
        "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="
      ];
    };

    # One runner runs one job. That is not a setting, it is what a runner is,
    # so "let this host take two jobs at once" means two runner instances.
    #
    # The first instance keeps the name it registered under -- `<host>-nixarchy`
    # with no suffix. Renaming it would leave a stale offline entry behind and
    # re-register a runner that is working, for nothing.
    services.github-runners = lib.listToAttrs (
      map
        (
          i:
          lib.nameValuePair "nixarchy${suffix i}" {
            inherit (cfg) url tokenFile extraLabels;
            enable = true;
            # Drains on request (nixarchy#1967). Not callPackage: that replaces the
            # `.override` the upstream module calls to set nodeRuntimes.
            package = import ../../pkgs/github-runner-drain { inherit pkgs; };
            name = "${config.networking.hostName}-nixarchy${suffix i}";

            # No workDir. It is tempting to move this too and it is the wrong
            # lever: the work directory holds a git checkout, and the sixteen
            # gigabytes belong to the nix build, which happens in the daemon's
            # build directory -- already pointed at cfg.buildDir above. Left
            # unset, the module uses its StateDirectory, which systemd creates
            # with the right ownership for the dynamic user.
            #
            # Setting it cost an evening: a directory made by tmpfiles as
            # root:root is not writable by a DynamicUser, and the runner
            # registers with GitHub successfully before failing to symlink its
            # own _diag into it. So the runner exists in the repository's
            # settings and has never once run.

            # Re-register over a runner that already has this name. Without it
            # the very first real start fails:
            #
            #   √ Connected to GitHub
            #   A runner exists with the same name p510-nixarchy.
            #
            # Authentication succeeds and registration is refused, so the
            # failure reads like a token problem and is not one.
            #
            # It is also the steady-state need, not just a one-off cleanup: a
            # non-ephemeral runner keeps its GitHub-side registration across
            # rebuilds, and the configure step re-runs whenever the unit's
            # config changes.
            replace = true;

            # Not ephemeral. An ephemeral runner unregisters after every job,
            # which is the right shape for untrusted PRs and the wrong one
            # here: this runs against a repository we own, and re-registering
            # costs a token round trip before every job.
            ephemeral = false;

            # A checkout, a flake, and the tools the workflow calls directly.
            # nixos-rebuild is not among them: nothing here rebuilds the host.
            #
            # The rule, because it has now been learned twice: a step shell
            # here has coreutils, git and what is named in this list. Anything
            # else has to be added before a workflow can use it, and the
            # failure is exit 127 at the end of a job that otherwise worked.
            # `gawk` was the first (an ISO built perfectly, then `awk` died);
            # `gh` was the second, one workflow later, killing `gh release
            # create` after both ISOs had built, split and had notes written.
            extraPackages = with pkgs; [
              git
              gawk
              gh
              gnutar
              gzip
              openssh
              coreutils
              jq
            ];

            serviceOverrides = {
              # The VM tests need KVM, and the runner's dynamic user needs to
              # be let near it. Without this the tests still pass and take ten
              # times as long, under TCG, which is the kind of regression
              # nobody attributes to a permission.
              DeviceAllow = [ "/dev/kvm rw" ];
              SupplementaryGroups = [ "kvm" ];
              # ProtectSystem=strict; the tmpfiles rules above make both (nixarchy#2158).
              ReadWritePaths = [
                "/nix/var/nix/gcroots/nixarchy-vm-image"
                "/mnt/build/nixarchy-release"
              ];

              # Covers ExecStartPre (registration), never the job: the unit is
              # Type=simple, so it has started once the listener is forked. Bounded
              # so a hung start cannot stall the upgrade that reopens the runners.
              TimeoutStartSec = "5min";
            };
          }
        )
        (lib.range 1 cfg.instances)
    );
  };
}
