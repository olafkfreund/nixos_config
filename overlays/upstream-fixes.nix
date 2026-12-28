_final: prev: {
  # gtksourceview5 5.20.0's meson suite hangs in the build sandbox: 9 of 26
  # tests (test-vim-*, test-view, test-buffer, ...) TIMEOUT after 50-90s
  # because there is no locale and no XDG_RUNTIME_DIR. 17 pass, 0 actually
  # fail. Stylix patches a base16 scheme into this package, so it is never in
  # cache.nixos.org and every host rebuilds it locally; p510 is slow enough to
  # hit the timeouts, which takes down pods -> system-path -> the whole
  # toplevel. Skipping the checks costs no cache hits (there were none).
  # Drop once nixpkgs makes those tests sandbox-safe (#1525).
  gtksourceview5 = prev.gtksourceview5.overrideAttrs (_old: {
    doCheck = false;
  });

  # playerctl 2.4.1's playerctld segfaults on a D-Bus error reply with no body
  # (e.g. from cliamp) and on NULL cached player properties (#1987). Upstream
  # daemon code is unchanged since 2021; kept local by decision.
  # Drop or rebase when nixpkgs bumps playerctl past 2.4.1.
  playerctl = prev.playerctl.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./playerctl-null-variant.patch ];
  });

  # gnome-keyring 50.0 aborts when OpenSession fails without setting an error,
  # which loses the login unlock (#2746); overlapping unlock prompts abort or
  # hang the daemon (#2750). Drop or rebase once upstream fixes it.
  gnome-keyring = prev.gnome-keyring.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./gnome-keyring-open-session-null-output.patch
      ./gnome-keyring-unlock-queue.patch
    ];
  });

  # aggregateModules now cats a .ko.cer for every external module (nixpkgs
  # 6bd752674493); unsigned out-of-tree ones (openrazer, ...) have none and the
  # kernel module tree fails to build. Skip the missing ones, as before that
  # commit. Drop once NixOS/nixpkgs#575192 is fixed.
  aggregateModules = args: (prev.aggregateModules args).overrideAttrs (o: {
    postBuild = prev.lib.replaceString "| xargs -d'\\n' cat >> modules.cer"
      "| while IFS= read -r c; do if [ -e \"$c\" ]; then cat -- \"$c\"; fi; done >> modules.cer"
      o.postBuild;
  });

  # nixpkgs' pythonMetadataCheckPhase fails these: their metadata is missing or names another version (#3992).
  # Drop each one once nixpkgs builds it, as it did for buku in NixOS/nixpkgs#608405.
  buku = prev.buku.overridePythonAttrs { dontCheckPythonMetadata = true; };
  awsume = prev.awsume.overridePythonAttrs { dontCheckPythonMetadata = true; };
  better-adb-sync = prev.better-adb-sync.overridePythonAttrs { dontCheckPythonMetadata = true; };
  proton-vpn = prev.proton-vpn.overridePythonAttrs { dontCheckPythonMetadata = true; };
  ranger = prev.ranger.overridePythonAttrs { dontCheckPythonMetadata = true; };
  turtle = prev.turtle.overridePythonAttrs { dontCheckPythonMetadata = true; };

  # Its build runs the wheel module, which needs packaging since wheel 0.48 (#3992).
  pythonPackagesExtensions = (prev.pythonPackagesExtensions or [ ]) ++ [
    (pyFinal: pyPrev: {
      material-color-utilities = pyPrev.material-color-utilities.overridePythonAttrs (old: {
        nativeBuildInputs = (old.nativeBuildInputs or [ ])
          ++ prev.lib.optional (prev.lib.versionAtLeast pyPrev.wheel.version "0.48") pyFinal.packaging;
      });
    })
  ];

  # ollama-cuda is unfree, so nixpkgs never builds it. Its Go scheduler tests mock
  # GPU memory and fail in the sandbox (p510).
  ollama-cuda = prev.ollama-cuda.overrideAttrs (_old: { doCheck = false; });

  # Stylix's GNOME module adds shell_remove_dark_mode.patch, which fails to apply
  # on GNOME 49.1 and later. Strip it, keep nixpkgs' own patches.
  gnome-shell = prev.gnome-shell.overrideAttrs (oldAttrs: {
    patches = builtins.filter
      (patch: builtins.match ".*shell_remove_dark_mode.*" (toString patch) == null)
      (oldAttrs.patches or [ ]);
  });

  # quickshell ships no QtMultimedia. Its QML import path is baked at build
  # time and carries qtdeclarative, qtwayland and qtbase plugins only, so any
  # Omarchy shell widget doing `import QtMultimedia` dies at load with
  #
  #   module "QtMultimedia" is not installed
  #
  # taking the whole shell config down, not just that widget. nixpkgs' derivation
  # takes `qt6` as a whole and exposes no feature flag for it.
  #
  # Wrapped rather than set session-wide on purpose: QML_IMPORT_PATH is searched
  # ahead of an application's own path, so exporting it globally would offer this
  # qtmultimedia to every Qt program on the host, and a Qt version mismatch
  # there fails the import. The prefix here reaches quickshell alone.
  #
  # `omarchy-launch-shell` resolves quickshell by name from PATH, so the wrapper
  # is what the session actually runs. Drop if nixpkgs gains a withMultimedia
  # flag or bakes qtmultimedia in.
  #
  # qtimageformats is here for the same reason: qtbase alone decodes PNG/JPEG,
  # so a widget fetching WebP (SpokenShelf asks Audiobookshelf for
  # `cover?format=webp`) logs "Unsupported image format" per image and renders a
  # blank placeholder. Both additions are scoped to this wrapper rather than the
  # session for the reason above.
  quickshell = prev.quickshell.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./quickshell-desktopentry-parent-watch.patch ];
    nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ prev.makeWrapper ];
    postFixup = (old.postFixup or "") + ''
      wrapProgram $out/bin/quickshell \
        --prefix QML_IMPORT_PATH : ${prev.qt6.qtmultimedia}/lib/qt-6/qml \
        --prefix QT_PLUGIN_PATH : ${prev.qt6.qtimageformats}/lib/qt-6/plugins
    '';
  });

  # Our own package: cargoSetupHook forces system C libraries it lacks
  # (nixpkgs 44cddf92c4). nixarchy-meetingai gets the same in
  # hosts/common/nixos/omarchy-meetingai.nix.
  splashboard = prev.splashboard.overrideAttrs { dontCargoUseSystemLibs = true; };

  # 1.2.0 downloads shaderc while building with Vulkan. Backport of
  # NixOS/nixpkgs#605331; drop once nixpkgs has it (#3992).
  llama-cpp = prev.llama-cpp.overrideAttrs (old:
    let
      fix = prev.lib.optionals (old.version == "1.2.0"
        && prev.lib.elem (prev.lib.cmakeBool "GGML_VULKAN" true) old.cmakeFlags);
      shadercSources = prev.runCommand "llama-cpp-shaderc-sources" { } ''
        cp -r --no-preserve=mode ${prev.shaderc.src} $out
        ln -s ${prev.glslang.src} $out/third_party/glslang
        ln -s ${prev.spirv-tools.src} $out/third_party/spirv-tools
        ln -s ${prev.spirv-headers.src} $out/third_party/spirv-headers
      '';
    in
    {
      nativeBuildInputs = old.nativeBuildInputs ++ fix [ prev.python3 ];
      cmakeFlags = old.cmakeFlags
        ++ fix [ (prev.lib.cmakeFeature "GGML_VULKAN_SHADERC_SOURCE_DIR" shadercSources.outPath) ];
    });
}
