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

    # Add runtime dependencies for bundled webkit2gtk
    buildInputs = (oldAttrs.buildInputs or [ ]) ++ (with prev; [
      libnotify
      libxslt
      lcms2
      woff2
      harfbuzzFull # Provides libharfbuzz-icu.so.0 needed by bundled webkit
      libjpeg8 # Provides libjpeg.so.8 needed by bundled webkit (not libjpeg which is v62)
      enchant_2
      hyphen
      libseccomp
      libmanette # Provides libmanette-0.2.so.0 needed by bundled webkit
    ]);

    postInstall = (oldAttrs.postInstall or "") + ''
      # 26.11 ships its OpenCV (background blur) without the soname links Citrix's installer would make.
      for f in "$out"/opt/citrix-icaclient/lib/third_party/libopencv_*.so.5.0.0; do
        [ -e "$f" ] && ln -s "$(basename "$f")" "''${f%.5.0.0}.500"
      done

      # Extract bundled webkit2gtk-4.0 tarball
      if [ -f "$out/opt/citrix-icaclient/Webkit2gtk4.0/webkit2gtk-4.0.tar.gz" ]; then
        echo "Extracting bundled webkit2gtk-4.0..."
        mkdir -p "$out/opt/citrix-icaclient/Webkit2gtk4.0/extracted"
        tar -xzf "$out/opt/citrix-icaclient/Webkit2gtk4.0/webkit2gtk-4.0.tar.gz" \
          -C "$out/opt/citrix-icaclient/Webkit2gtk4.0/extracted"

        # Add webkit2gtk libraries to library path
        WEBKIT_LIB_PATH="$out/opt/citrix-icaclient/Webkit2gtk4.0/extracted/webkit2gtk-4.0-package/usr/lib/x86_64-linux-gnu"
        if [ -d "$WEBKIT_LIB_PATH" ]; then
          echo "Copying webkit2gtk libraries..."
          cp -r "$WEBKIT_LIB_PATH"/* "$out/opt/citrix-icaclient/lib/" || true
        fi
      fi
    '';

    # Only ignore fuse3 (optional feature) and version-specific libs
    # fuse3 is for filesystem redirection (optional feature)
    # version-specific libraries that differ from nixpkgs versions
    autoPatchelfIgnoreMissingDeps = [
      "libfuse3.so.3"
      "libwoff2dec.so.1.0.2" # woff2 package provides different version
    ];
  });

  # The old name, still used by anything that has not moved to citrix-workspace.
  citrix_workspace = final.citrix-workspace;
}
