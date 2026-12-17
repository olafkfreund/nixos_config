{ config, lib, pkgs, ... }: {
  nix = {
    settings = {
      # Enable flakes and nix-command by default
      experimental-features = [ "nix-command" "flakes" ];

      # auto-optimise-store is deliberately NOT set here: it races the in-build
      # collector enabled by min-free/max-free in ./nix.nix and leaves invalid
      # store paths behind. Deduplication happens on a timer instead --
      # `nix.optimise` in ./nix.nix.
    };

    # Garbage collection settings
    gc = {
      automatic = true;
      dates = "weekly";
      options = lib.mkDefault "--delete-older-than 14d";
    };
  };

  # Never collect under a deploy: take the deploy lease, or skip this run without failing (#3784).
  systemd.services.nix-gc = {
    script = lib.mkForce ''
      ${pkgs.util-linux}/bin/flock -n -E 75 /run/lock/nixos-deploy.lock \
        ${config.nix.package.out}/bin/nix-collect-garbage ${config.nix.gc.options} || rc=$?
      if [ "''${rc:-0}" = 75 ]; then echo "deploy lease held; skipping this run"; fi
      exit "''${rc:-0}"
    '';
    serviceConfig.SuccessExitStatus = [ 75 ];
  };
}
