#!/usr/bin/env bash
# Run: bash home/development/codex-mcp-disable.test.sh
set -euo pipefail

script=$(cd "$(dirname "$0")" && pwd)/codex-mcp-disable.py
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cfg=$tmp/config.toml

cat >"$cfg" <<'EOF'
model = "x"

[mcp_servers.fetch]
command = "/nix/store/gone/bin/fetch"
startup_timeout_sec = 60.0

[mcp_servers.git]
command = "/nix/store/gone/bin/git"
enabled = true

[mcp_servers.keep]
command = "keep"

[mcp_servers.off]
command = "off"
enabled = false

[mcp_servers.browseros]
url = "http://127.0.0.1:9000/mcp"
EOF
chmod 600 "$cfg"

python3 -I "$script" "$cfg" fetch git off browseros absent
python3 -I - "$cfg" <<'EOF'
import sys, tomllib
s = tomllib.load(open(sys.argv[1], "rb"))["mcp_servers"]
assert s["fetch"]["enabled"] is False and s["fetch"]["startup_timeout_sec"] == 60.0, s["fetch"]
assert s["git"]["enabled"] is False, s["git"]
assert s["off"]["enabled"] is False, s["off"]
assert s["browseros"]["enabled"] is False, s["browseros"]
assert "enabled" not in s["keep"], s["keep"]
assert "absent" not in s
EOF
[ "$(stat -c %a "$cfg")" = 600 ] || {
  echo "mode changed"; exit 1
}
grep -q '^model = "x"$' "$cfg"

# A second run changes nothing.
before=$(sha256sum "$cfg")
python3 -I "$script" "$cfg" fetch git off browseros absent
[ "$(sha256sum "$cfg")" = "$before" ] || {
  echo "second run changed the file"; exit 1
}

# A file that does not parse is left as it is, even one the edit would repair.
printf '[mcp_servers.fetch]\ncommand = "x"\nenabled =\n' >"$tmp/bad.toml"
before=$(sha256sum "$tmp/bad.toml")
if python3 -I "$script" "$tmp/bad.toml" fetch 2>/dev/null; then
  echo "malformed file: expected exit 1"
  exit 1
fi
[ "$(sha256sum "$tmp/bad.toml")" = "$before" ] || {
  echo "malformed file was written"; exit 1
}

echo ok
