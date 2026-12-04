# The one `obsidian-rest` MCP launcher that Claude Code, agy and Codex all call
# through the profile path (#3425). The key stays at its agenix runtime path.
{ lib, pkgs, mcpCfg }:
let
  inherit (mcpCfg) obsidian;
in
pkgs.writeShellScriptBin "obsidian-rest-mcp" (
  if obsidian.implementation == "zero-dependency" then
    assert lib.assertMsg (obsidian.vaultPath != null)
      "features.ai.mcp.obsidian.vaultPath must be set for the zero-dependency implementation";
    ''
      exec ${pkgs.customPkgs.obsidian-mcp}/bin/obsidian-mcp ${lib.escapeShellArg obsidian.vaultPath} "$@"
    ''
  else
  # The pinned client defaults to HTTPS and sends the key as a bearer header,
  # so plain HTTP (the plugin's port 27123) is only used on loopback.
    ''
      export OBSIDIAN_API_KEY_FILE=${lib.escapeShellArg (toString obsidian.restApi.apiKeyFile)}
      export OBSIDIAN_HOST=${lib.escapeShellArg obsidian.restApi.host}
      export OBSIDIAN_PORT=${toString obsidian.restApi.port}
      export OBSIDIAN_PROTOCOL=${if builtins.elem obsidian.restApi.host [ "localhost" "127.0.0.1" "::1" ] then "http" else "https"}
      exec ${pkgs.customPkgs.obsidian-mcp-rest}/bin/obsidian-mcp-rest "$@"
    ''
)
