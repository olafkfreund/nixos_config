#!/usr/bin/env bash
# Tests agy-drop-context-mode.jq (#3683): our entry goes, other servers and a foreign entry stay. Needs jq.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cm=/home/u/.nix-profile/bin/context-mode-mcp
f() { jq -c --arg cm "$cm" -f "$here/agy-drop-context-mode.jq"; }
ours='{"mcpServers":{"nixos":{"command":"n"},"context-mode":{"command":"'"$cm"'"}}}'
[ "$(f <<<"$ours")" = '{"mcpServers":{"nixos":{"command":"n"}}}' ] || {
  echo "FAIL: our entry kept"; exit 1
}
foreign='{"mcpServers":{"nixos":{"command":"n"},"context-mode":{"command":"npx"}}}'
[ "$(f <<<"$foreign")" = "$foreign" ] || {
  echo "FAIL: foreign entry changed"; exit 1
}
none='{"mcpServers":{"nixos":{"command":"n"}}}'
[ "$(f <<<"$none")" = "$none" ] || {
  echo "FAIL: no entry changed"; exit 1
}
echo "agy-context-mode: all cases passed"
