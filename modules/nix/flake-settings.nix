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
      # Lock first, then collect: only a held lease may exit 75; the collector's own 75 becomes a failure.
      exec 9>/run/lock/nixos-deploy.lock
      if ! ${pkgs.util-linux}/bin/flock -n 9; then echo "deploy lease held; skipping this run"; exit 75; fi
      ${config.nix.package.out}/bin/nix-collect-garbage ${config.nix.gc.options} || { rc=$?; [ "$rc" != 75 ] || rc=1; exit "$rc"; }
    '';
    serviceConfig.SuccessExitStatus = [ 75 ];
  };
}
