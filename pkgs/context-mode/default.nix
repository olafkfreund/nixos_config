# context-mode: MCP server and Claude Code plugin that keeps large tool output out of the context (#3683).
# The npm tarball is a prebuilt bundle with no runtime dependencies. Shell-only and guarded: see
# modules/programs/context-mode.nix. Bump on purpose and re-check the spec's upstream-churn list.
{ lib
, stdenvNoCC
, fetchurl
, jq
, makeWrapper
, nodejs_24
, writeShellScript
}:
let
  version = "2.2.20";

  # Temporary (#3975): sessions whose random id ends in an odd hex digit run without the hooks, so the two halves can
  # be compared. Anything without a readable id runs them.
  trialHook = writeShellScript "context-mode-trial-hook" ''
    payload=$(cat; printf x)
    payload=''${payload%x}
    if id=$(printf %s "$payload" | ${lib.getExe jq} -r '.session_id | strings' 2>/dev/null) &&
      [[ $id =~ ^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{11}[13579bdfBDF]$ ]]; then
      exit 0
    fi
    printf %s "$payload" | "$@"
  '';
in
stdenvNoCC.mkDerivation {
  pname = "context-mode";
  inherit version;

  src = fetchurl {
    url = "https://registry.npmjs.org/context-mode/-/context-mode-${version}.tgz";
    hash = "sha512-ENI9S0sS5yWfDT733U1pzDF6YGj8k0MKjDIVFiDI2Lxxyk4WxT6pzL/wI4bib3zWDXfm5cHsIo+m4Slz0087zg==";
  };

  nativeBuildInputs = [ jq makeWrapper ];
  dontBuild = true;

  installPhase =
    let
      # The plugin's MCP server: refuses to start without a project directory, so the server and the guard hook
      # resolve the same root from CLAUDE_PROJECT_DIR.
      claudeWrapper = writeShellScript "context-mode-mcp-claude" ''
        if [ -z "''${CLAUDE_PROJECT_DIR:-}" ] || [ ! -d "$CLAUDE_PROJECT_DIR" ]; then
          echo "context-mode-mcp-claude: CLAUDE_PROJECT_DIR is not a directory; refusing to start (#3683)" >&2
          exit 1
        fi
        exec @out@/bin/context-mode-mcp "$@"
      '';
    in
    ''
      runHook preInstall
      lib=$out/lib/context-mode
      mkdir -p $lib $out/bin
      cp -r . $lib
      # Upstream's hook can suggest `node run.mjs <base64 command>`; the guards would see only the encoding.
      rm $lib/run.mjs

      makeWrapper ${nodejs_24}/bin/node $out/bin/context-mode-mcp --add-flags $lib/server.mjs
      sed "s|@out@|$out|" ${claudeWrapper} > $out/bin/context-mode-mcp-claude
      chmod +x $out/bin/context-mode-mcp-claude

      node=${nodejs_24}/bin/node
      jq --arg cmd "$out/bin/context-mode-mcp-claude" \
        '.mcpServers["context-mode"] |= (.command = $cmd | .args = (.args | map(select(endswith("server.mjs") | not))))' \
        $lib/.claude-plugin/plugin.json > plugin.json
      mv plugin.json $lib/.claude-plugin/plugin.json
      jq --arg node "$node" '.hooks |= map_values(map(.hooks |= map(.command |= sub("^node "; "${trialHook} " + $node + " "))))' \
        $lib/hooks/claude-code.json > hooks.json
      mv hooks.json $lib/hooks/claude-code.json
      runHook postInstall
    '';

  doInstallCheck = true;
  installCheckPhase = ''
    lib=$out/lib/context-mode
    test ! -e $lib/run.mjs
    [ "$(ls $out/bin | tr '\n' ' ')" = "context-mode-mcp context-mode-mcp-claude " ]
    [ "$(jq -r '.mcpServers["context-mode"].command' $lib/.claude-plugin/plugin.json)" = "$out/bin/context-mode-mcp-claude" ]
    jq -r '.hooks[][].hooks[].command' $lib/hooks/claude-code.json | while read -r c; do
      case "$c" in "${trialHook} ${nodejs_24}/bin/node "*) ;; *) echo "hook command not on wrapper and store node: $c" >&2; exit 1 ;; esac
    done
    [ "$(jq -r .version $lib/package.json)" = ${version} ]
    [ "$(jq -r .version $lib/.claude-plugin/plugin.json)" = ${version} ]
    if env -u CLAUDE_PROJECT_DIR $out/bin/context-mode-mcp-claude </dev/null 2>/dev/null; then
      echo "wrapper started without CLAUDE_PROJECT_DIR" >&2; exit 1
    fi

    # The trial wrapper: an odd id never starts the hook; anything else passes payload and exit code through.
    trial() { # trial <off|on> <payload>
      rm -f seen
      printf %s "$2" > payload
      rc=0
      ${trialHook} sh -c 'cat > seen; exit 7' < payload > out || rc=$?
      if [ "$1" = off ]; then
        [ $rc = 0 ] && [ ! -e seen ] && [ ! -s out ]
      else
        [ $rc = 7 ] && cmp payload seen
      fi || { echo "trial wrapper: expected hooks $1 for: $2" >&2; exit 1; }
    }
    id=0f8fad5b-d9cb-469f-a165-70867728950
    trial off "{\"session_id\":\"''${id}b\"}"
    trial off "{\"session_id\":\"''${id}B\"}"
    trial on "{\"session_id\":\"''${id}e\", \"x\": \"a\\nb é\"}"$'\n\n'
    trial on '{"tool":"Read"}'
    trial on '{"session_id":"not-a-uuid-1"}'
    trial on '{"session_id":'
    trial on "{\"session_id\":\"''${id}b\"}!"
  '';

  meta = {
    description = "Context window saver for coding agents: sandboxed execution and FTS5 search";
    homepage = "https://github.com/mksglu/context-mode";
    license = lib.licenses.elastic20;
    mainProgram = "context-mode-mcp";
    platforms = lib.platforms.linux;
  };
}
