# Comprehensive validation and quality checks
{ pkgs
, lib
, ...
}:
let
  inherit (lib) cleanSource;
in
{
  # Syntax and style validation
  nixpkgs-lint-check =
    pkgs.runCommand "nixpkgs-lint-validation"
      {
        src = cleanSource ../.;
      } ''
      echo "Running nixpkgs-lint-community (tree-sitter) checks..."
      ${pkgs.nixpkgs-lint-community}/bin/nixpkgs-lint $src || {
        echo "nixpkgs-lint found linting issues (warnings allowed)"
      }
      touch $out
    '';

  deadnix-check =
    pkgs.runCommand "deadnix-validation"
      {
        src = cleanSource ../.;
      } ''
      echo "Running deadnix dead code detection..."
      ${pkgs.deadnix}/bin/deadnix -f $src || {
        echo "Deadnix found dead code issues"
        exit 1
      }
      touch $out
    '';

  # Formatting — mirrors the CI lint-check job.
  #
  # `just validate` runs `nix flake check`, which had deadnix and statix but
  # not the formatter. CI's lint-check DOES run `nixpkgs-fmt --check`, so a
  # whitespace drift in modules/containers/k3d.nix sailed through several
  # local validations and failed twelve consecutive CI runs before anyone
  # traced it. Local validation that does not cover what CI gates on is worse
  # than none: it teaches you to trust a green run that proves less than you
  # think.
  nix-format-check =
    pkgs.runCommand "nix-format-validation"
      {
        src = cleanSource ../.;
      } ''
      echo "Running nixpkgs-fmt formatting check..."
      cd $src
      # hosts/*/nixarchy* is written by nixarchy-apply; same exclude as .pre-commit-config.yaml (#1872).
      find . -name '*.nix' -not -path './hosts/*/nixarchy/*' -not -path './hosts/*/nixarchy-apps.nix' -print0 \
        | xargs -0 ${pkgs.nixpkgs-fmt}/bin/nixpkgs-fmt --check || {
        echo "FAIL: some Nix files need formatting"
        echo "Run: nixpkgs-fmt ."
        exit 1
      }
      touch $out
    '';

  # Nix file syntax validation
  nix-syntax-check =
    pkgs.runCommand "nix-syntax-validation"
      {
        src = cleanSource ../.;
        nativeBuildInputs = [ pkgs.nix ];
      } ''
      cd "$src"
      bash ./scripts/check-nix-syntax.sh && touch "$out"
    '';

  # Security validation
  security-check =
    pkgs.runCommand "security-validation"
      {
        src = cleanSource ../.;
      } ''
      echo "Running security validation..."

      # Check for hardcoded secrets (basic check)
      if ${pkgs.ripgrep}/bin/rg -i "password.*=.*[\"'][^\"']*[\"']" $src --type nix; then
        echo "WARNING: Potential hardcoded passwords found"
      fi

      # Check for proper secret management usage
      secret_usage=$(${pkgs.ripgrep}/bin/rg -n "age\.secrets" $src --type nix | wc -l || true)
      echo "Agenix secret usage count: $secret_usage"

      if [ "$secret_usage" -lt 5 ]; then
        echo "INFO: Consider using Agenix for more secret management"
      fi

      touch $out
    '';

  # #2758 gate: remote build and copy with untrusted users and required signatures. Needs KVM.
  nix-untrusted-remote-build = import ./nix-untrusted-remote-build.nix { inherit pkgs; };
  gc-lease = import ./gc-lease.nix { inherit pkgs; };
  nix-cache-prune = import ./nix-cache-prune.nix { inherit pkgs; };
  agent-user = import ./agent-user.nix { inherit pkgs; };
  desktop-login = import ./desktop-login.nix { inherit pkgs; };
}
