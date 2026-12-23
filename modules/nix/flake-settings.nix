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
      # Only a held lease (200) is a skip; any other lock failure fails the unit (#3812).
      exec 9>/run/lock/nixos-deploy.lock
      rc=0; ${pkgs.util-linux}/bin/flock -n -E 200 9 || rc=$?
      if [ "$rc" = 200 ]; then echo "deploy lease held; skipping this run"; exit 75; fi
      if [ "$rc" != 0 ]; then echo "deploy lease: flock failed ($rc)"; exit 1; fi
      # Forgotten /tmp result links pin builds for ever: unpin those registered 10+ days ago, keep the links (#3917).
      ${pkgs.findutils}/bin/find /nix/var/nix/gcroots/auto -type l -lname '/tmp/*' -mtime +9 \
        -printf 'unpinning %l\n' -delete || echo "unpinning old /tmp roots failed; collecting anyway"
      ${config.nix.package.out}/bin/nix-collect-garbage ${config.nix.gc.options} || { rc=$?; [ "$rc" != 75 ] || rc=1; exit "$rc"; }
    '';
    serviceConfig.SuccessExitStatus = [ 75 ];
  };
}
