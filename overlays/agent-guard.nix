# Guarded copies of the coding-agent CLIs (#3677). Every bin/ entry runs the real binary only for the
# `agent` user, or with AGENT_GUARD_OWNER=1 (the -owner commands, owner activations and Nixi's escape), logs each
# start, and clears both flags first so a child is checked afresh.
# Added by modules/security/agent-user.nix only while features.agentUser is on.
final: prev:
let
  inherit (final) coreutils util-linux;
  template = final.writeText "agent-guard.sh" ''
    #!${final.runtimeShell}
    e=$(${coreutils}/bin/id -u) via=''${AGENT_GUARD_VIA:-}
    if [ "$(${coreutils}/bin/id -un)" = agent ] || [ "''${AGENT_GUARD_OWNER:-}" = 1 ]; then
      ${util-linux}/bin/logger -t agent-guard "@cli@ allowed euid=$e ppid=$PPID via=$via" 2>/dev/null || :
      unset AGENT_GUARD_OWNER AGENT_GUARD_VIA
      exec @real@ "$@"
    fi
    ${util-linux}/bin/logger -t agent-guard "@cli@ refused euid=$e ppid=$PPID via=$via" 2>/dev/null || :
    echo "@name@: coding agents run as the agent user here (#3677). Use agent-as <repo> @name@, or @cli@-owner to run it as yourself." >&2
    exit 126
  '';
  guard = cli: raw: final.runCommand "${raw.pname or raw.name}-guarded-${raw.version or "0"}"
    {
      version = raw.version or "0";
      meta = raw.meta or { };
      passthru = (raw.passthru or { }) // { unguarded = raw; };
    } ''
    mkdir -p $out/bin
    for e in ${raw}/*; do [ "''${e##*/}" = bin ] || ln -s "$e" "$out/"; done
    for f in ${raw}/bin/*; do
      n=''${f##*/}
      sed -e "s|@cli@|${cli}|g" -e "s|@real@|$f|g" -e "s|@name@|$n|g" ${template} >"$out/bin/$n"
      chmod +x "$out/bin/$n"
    done
  '';
in
{
  claude-code-native = guard "claude" prev.claude-code-native;
  codex = guard "codex" prev.codex;
  customPkgs = prev.customPkgs // { antigravity-cli = guard "agy" prev.customPkgs.antigravity-cli; };

  # Nixi's Claude runs as the owner through this escape, a declared exception until #3695.
  nixi-claude = (final.writeShellScriptBin "claude" ''
    export AGENT_GUARD_OWNER=1 AGENT_GUARD_VIA=nixi
    exec ${final.claude-code-native}/bin/claude "$@"
  '').overrideAttrs { meta.mainProgram = "claude"; };
  # Nixi's Home Manager module builds its adapter from this attribute: point it at nixi-claude, force it over the
  # value Nixi's bridge passes, and drop the Claude executable the agent SDK bundles.
  claude-agent-acp = (prev.claude-agent-acp.override { claude-code = final.nixi-claude; }).overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      find $out -type f -name claude -delete
    '';
    postFixup = (old.postFixup or "") + ''
      wrapProgram $out/bin/claude-agent-acp --set CLAUDE_CODE_EXECUTABLE ${final.nixi-claude}/bin/claude
    '';
  });
}
