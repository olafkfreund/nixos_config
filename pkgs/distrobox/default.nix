{ lib
, buildGoModule
, fetchFromGitHub
, installShellFiles
,
}:

# distrobox 2.0 (#4011): nixpkgs is still on the 1.8 shell scripts. Delete this
# and use pkgs.distrobox once nixpkgs has 2.x and its boxes still get /nix.
buildGoModule (finalAttrs: {
  pname = "distrobox";
  version = "2.0.0";

  src = fetchFromGitHub {
    owner = "89luca89";
    repo = "distrobox";
    tag = finalAttrs.version;
    hash = "sha256-eKXLHnRvFOSMlB7e8OmbJwluw/rJEsEth4Wu3+b1OkQ=";
  };

  vendorHash = "sha256-ZojKkOJiEiRWby1oTIh7pxvgGXHtkORDsFGCyIoYB7M=";

  subPackages = [ "cmd/distrobox" ];
  env.CGO_ENABLED = 0;
  ldflags = [ "-X github.com/89luca89/distrobox/pkg/version.Version=${finalAttrs.version}" ];

  # Two changes for NixOS:
  # - nixpkgs shares /nix through container_additional_volumes in
  #   distrobox.conf. 2.0 ignores that key, and the box homes link into
  #   /nix/store. A mount of the user's own at /nix wins.
  # - Launchers and exported programs record the path of the running program.
  #   That is this store path, gone after an update and a garbage collection,
  #   so record the name instead and let PATH find it.
  postPatch = ''
    substituteInPlace pkg/commands/create.go --replace-fail \
      'splitFields(opts.AdditionalVolumes)' 'withNix(splitFields(opts.AdditionalVolumes), splitFields(opts.AdditionalFlags))'
    cat > pkg/commands/nix.go <<'EOF'
    package commands

    import (
      "regexp"
      "strings"
    )

    // A --volume, -v or --mount flag with the destination /nix.
    var mountsNix = regexp.MustCompile(`(^| )(--volume|-v)[= ]([^ :]+:)?/nix/?(:[^ /]+)?( |$)|[ ,=](target|destination|dst)=/nix/?([, ]|$)`)

    func withNix(volumes, flags []string) []string {
      all := strings.Join(flags, " ")
      for _, volume := range volumes {
        all += " --volume=" + volume
      }
      if mountsNix.MatchString(all) {
        return volumes
      }
      return append(volumes, "/nix:/nix")
    }
    EOF
    for file in pkg/containermanager/providers/{podman,docker}.go pkg/commands/generate_entry.go internal/cli/generate-entry.go; do
      substituteInPlace $file --replace-fail 'os.Executable()' '"distrobox", error(nil)'
    done
    sed -i '/^\t"os"$/d' internal/cli/generate-entry.go
  '';

  nativeBuildInputs = [ installShellFiles ];

  # As upstream's `make install`, without distrobox-init, -export and
  # -host-exec: next to the program, 2.0 mounts them into new boxes from this
  # store path, and a garbage collection would break those boxes. Without them
  # it keeps its own copy in ~/.local/share/distrobox.
  postInstall = ''
    for sub in assemble create enter ephemeral generate-entry ls list rm stop upgrade; do
      ln -s distrobox $out/bin/distrobox-$sub
    done
    installManPage man/man1/*.1
    installShellCompletion --bash completions/bash/distrobox --zsh completions/zsh/_distrobox
    mkdir -p $out/share/icons
    cp -r icons/hicolor $out/share/icons/
    install -Dm644 icons/terminal-distrobox-icon.svg -t $out/share/icons/hicolor/scalable/apps
  '';

  meta = {
    description = "Wrapper around podman or docker to create and start containers";
    homepage = "https://distrobox.it/";
    changelog = "https://github.com/89luca89/distrobox/releases/tag/${finalAttrs.version}";
    license = lib.licenses.gpl3Only;
    mainProgram = "distrobox";
    platforms = lib.platforms.linux;
  };
})
