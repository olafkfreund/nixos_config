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

  # nixpkgs shares /nix through container_additional_volumes in distrobox.conf.
  # 2.0 ignores that key, and the box homes link into /nix/store.
  postPatch = ''
    substituteInPlace pkg/commands/create.go --replace-fail \
      'splitFields(opts.AdditionalVolumes)' 'withNix(splitFields(opts.AdditionalVolumes))'
    cat >> pkg/commands/create.go <<'EOF'

    // withNix gives the box /nix, unless the user mounts something there.
    func withNix(volumes []string) []string {
      for _, volume := range volumes {
        if parts := strings.Split(volume, ":"); len(parts) > 1 && strings.TrimRight(parts[1], "/") == "/nix" {
          return volumes
        }
      }
      return append(volumes, "/nix:/nix")
    }
    EOF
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
