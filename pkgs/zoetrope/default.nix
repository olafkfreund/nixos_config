{ lib
, rustPlatform
, fetchFromGitHub
, bash
, jq
,
}:
rustPlatform.buildRustPackage {
  pname = "zoetrope";
  version = "0.2.0";
  strictDeps = true;

  src = fetchFromGitHub {
    owner = "furkankly";
    repo = "zoetrope";
    rev = "b1f31dd26bd4e9e513885e39edb78d0850a5d1fe";
    hash = "sha256-REoGuXlcPvHMTL+M/UsNDVpkA20ttzj+sms1AK1CWHE=";
  };

  cargoHash = "sha256-6k+f07IusOyTudHsiOsBQGg00gd6NGP7nJU51inlfxU=";
  patches = [ ./herdr-plugin.patch ];

  preCheck = ''
    # Codex discovery bounds the search by the root rollout's last write date.
    touch -d '2026-09-07 23:59 UTC' assets/codex/cli-0.153.4/2026/09/07/rollout-*.jsonl
  '';

  postInstall = ''
    plugin="$out/share/herdr/plugins/nixarchy.zoetrope"
    mkdir -p "$plugin/herdr"
    cp herdr-plugin/herdr-plugin.toml "$plugin/"
    cp herdr-plugin/herdr/{open,pane,resolve}.sh "$plugin/herdr/"
    substituteInPlace "$plugin/herdr-plugin.toml" --replace-fail '@bash@' '${lib.getExe bash}'
    substituteInPlace "$plugin/herdr/open.sh" \
      --replace-fail '@bash@' '${lib.getExe bash}' \
      --replace-fail '@zoe@' "$out/bin/zoe"
    for script in open pane; do
      substituteInPlace "$plugin/herdr/$script.sh" --replace-fail '@path@' '${lib.makeBinPath [ jq ]}'
    done
  '';

  meta = {
    description = "Live terminal graph for Claude Code and Codex sessions";
    homepage = "https://github.com/furkankly/zoetrope";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "zoe";
  };
}
