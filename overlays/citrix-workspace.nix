final: prev:
let
  # Citrix Workspace app for Linux, technical preview (#3744). Moving to a newer build is this version and the hash.
  version = "26.11.0.53";
  tarballName = "linuxx64-${version}.tar.gz";
  page = "https://www.citrix.com/downloads/workspace-app/betas-and-tech-previews/workspace-app-tp-for-linux.html";
in
{
  # Override citrix-workspace with a local tarball (behind the Citrix EULA, not redistributable).
  citrix-workspace = prev.citrix-workspace.overrideAttrs (oldAttrs: {
    inherit version;
    src = prev.requireFile {
      name = tarballName;
      url = page;
      sha256 = "sha256-Fkqmjr4veehosPikyRI04/xbStfFrb2GUcO1IjllaZw=";
      message = ''
        Citrix Workspace ${version} tarball not found in the Nix store.

        1. Download "Citrix Workspace app for Linux (x86_64)" (${tarballName}) from:
           ${page}
           and accept the EULA.

        2. Put it in ~/.config/nixos/pkgs/citrix-workspace/${tarballName}
           (git ignores tarballs there).

        3. Add it to this host's store:
           nix-store --add-fixed sha256 ~/.config/nixos/pkgs/citrix-workspace/${tarballName}

        Only the build host (p620) needs this: razer receives the tarball with `just deploy-via-p620 razer`.
        See docs/applications/CITRIX-WORKSPACE-SETUP.md.
      '';
    };

    postInstall = (oldAttrs.postInstall or "") + ''
      # 26.11 ships its OpenCV (background blur) without the soname links Citrix's installer would make.
      for f in "$out"/opt/citrix-icaclient/lib/third_party/libopencv_*.so.5.0.0; do
        if [ -e "$f" ]; then ln -s "$(basename "$f")" "''${f%.5.0.0}.500"; fi
      done
    '';

    # fuse3 is only for filesystem redirection (optional). 26.11 no longer bundles webkit2gtk-4.0: selfservice links
    # nixpkgs' webkitgtk 4.1, so the old bundle's extraction and extra libraries are gone.
    autoPatchelfIgnoreMissingDeps = [ "libfuse3.so.3" ];
  });

  # The old name, still used by anything that has not moved to citrix-workspace.
  citrix_workspace = final.citrix-workspace;
}
