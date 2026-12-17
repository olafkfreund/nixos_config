# herdr-web-browser: a Chromium beside the agent in herdr-app (#3782).
# Patched so the Chrome login import and every self-install command refuse: the NixOS
# configuration installs the mods, the agent skill and the Codex note instead.
{ lib, rustPlatform, fetchFromGitHub, python3, codexNote }:
rustPlatform.buildRustPackage {
  pname = "herdr-web-browser";
  version = "1.7.0";
  src = fetchFromGitHub {
    owner = "danieldaeschle";
    repo = "herdr-web-browser";
    rev = "04638d7a140329dac6c9176cc9a5b9ce7f86c85a";
    hash = "sha256-yjo8FEdmNOcBjYEnVmmCUskGTVorYRj+iaGXOpMP7/A=";
  };
  cargoHash = "sha256-vDHJsQSu7qYr4FHy2qX1EXRF2zPgJL6ov7e6eVwAmYY=";
  patches = [ ./nixos-managed.patch ./settings-no-logins.patch ];
  nativeBuildInputs = [ python3 ];
  # Compiled in, so every launch (a pane runs the binary by path) finds the mods, the extension and the
  # packaged native-host launcher without a wrapper.
  env.HERDR_WEB_BROWSER_ROOT = "${placeholder "out"}/share/herdr-web-browser";

  postInstall = ''
    share=$out/share/herdr-web-browser
    mkdir -p $share/agents
    cp -r desktop extension $share/
    for f in $share/desktop/*/main.js; do
      substituteInPlace "$f" --replace-quiet '"__HERDR_BROWSER_BIN__"' '"'"$out/bin/herdr-web-browser"'"'
    done
    if grep -rl __HERDR_BROWSER_BIN__ $share/desktop; then
      echo "a desktop mod still has the binary placeholder" >&2
      exit 1
    fi
    # The skill comes from the pinned source; the Codex note is kept in the repository (no import
    # from derivation) and must match upstream's, decoded.
    python3 - src/agent_setup.rs $share/agents/SKILL.md ${codexNote} <<'PY'
    import re, sys
    src = open(sys.argv[1]).read()
    skill = re.search(r'const SKILL: &str = r#"(.*?)"#;', src, re.S).group(1)
    assert skill.strip(), "empty SKILL"
    open(sys.argv[2], "w").write(skill)
    note = re.search(r'const NOTE: &str = "((?:[^"\\]|\\.)*)";', src, re.S).group(1)
    note = note.replace('\\"', '"').replace('\\\\', '\\') + "\n"
    if note != open(sys.argv[3]).read():
        sys.exit("upstream NOTE differs from home/development/agent-rules/herdr-web-browser.md")
    PY
    printf '#!/bin/sh\nexec %s native-host "$@"\n' "$out/bin/herdr-web-browser" > $share/native-host.sh
    chmod 0555 $share/native-host.sh
  '';

  passthru.mods = [
    "herdr-web-browser"
    "herdr-web-browser-picker"
    "herdr-web-browser-toast"
    "herdr-web-browser-theme"
    "herdr-web-browser-settings"
  ];

  meta = {
    description = "Chromium beside your coding agent in herdr-app, without login import or self-install";
    homepage = "https://github.com/danieldaeschle/herdr-web-browser";
    license = lib.licenses.mit;
    mainProgram = "herdr-web-browser";
  };
}
