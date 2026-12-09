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
  enabled = true # retain this

[mcp_servers.keep]
command = "keep"
notes = """
[mcp_servers.browseros]
enabled = true
"""

[mcp_servers."quoted"]
command = "q"

[mcp_servers.off]
command = "off"
enabled = false

[mcp_servers.browseros]
url = "http://127.0.0.1:9000/mcp"
EOF
chmod 600 "$cfg"

python3 -I "$script" "$cfg" fetch git off browseros quoted absent
python3 -I - "$cfg" <<'EOF'
import sys, tomllib
s = tomllib.load(open(sys.argv[1], "rb"))["mcp_servers"]
assert s["fetch"]["enabled"] is False and s["fetch"]["startup_timeout_sec"] == 60.0, s["fetch"]
assert s["git"]["enabled"] is False, s["git"]
assert s["off"]["enabled"] is False, s["off"]
assert s["browseros"]["enabled"] is False, s["browseros"]
assert s["quoted"]["enabled"] is False, s["quoted"]
assert "enabled" not in s["keep"], s["keep"]
assert s["keep"]["notes"] == "[mcp_servers.browseros]\nenabled = true\n", "a multi-line string changed"
assert "absent" not in s
EOF
grep -q '^  enabled = false # retain this$' "$cfg" || {
  echo "inline comment or indentation lost"; exit 1
}
[ "$(stat -c %a "$cfg")" = 600 ] || {
  echo "mode changed"; exit 1
}
grep -q '^model = "x"$' "$cfg"

# A second run changes nothing.
before=$(sha256sum "$cfg")
python3 -I "$script" "$cfg" fetch git off browseros quoted absent
[ "$(sha256sum "$cfg")" = "$before" ] || {
  echo "second run changed the file"; exit 1
}

# A file that does not parse is left as it is, even one the edit would repair.
printf '[mcp_servers.fetch]\ncommand = "x"\nenabled =\n' >"$tmp/bad.toml"
before=$(sha256sum "$tmp/bad.toml")
rc=0
python3 -I "$script" "$tmp/bad.toml" fetch 2>/dev/null || rc=$?
[ "$rc" = 1 ] || {
  echo "malformed file: expected exit 1, got $rc"; exit 1
}
[ "$(sha256sum "$tmp/bad.toml")" = "$before" ] || {
  echo "malformed file was written"; exit 1
}

# Triple quotes in a comment or an ordinary string do not open a multi-line string (#3552).
cat >"$tmp/quotes.toml" <<'EOF'
# delimiter: """
[mcp_servers.browseros]
url = "http://127.0.0.1:9000/mcp"

[mcp_servers.a]
x = "a \"\"\" b"

[mcp_servers.fetch]
command = "f"

[mcp_servers.b]
y = 'c """ d'

[mcp_servers.git]
command = "g"

[mcp_servers.c]
z = "a ''' b"
w = """x""" # """

[mcp_servers.other]
command = "o"

[mcp_servers.d]
v = """foo"""" # " """ \"""
u = '''bar''''' # '

[mcp_servers.last]
command = "l"
EOF
cp "$tmp/quotes.toml" "$tmp/quotes.orig"
python3 -I "$script" "$tmp/quotes.toml" browseros fetch git other last
python3 -I - "$tmp/quotes.orig" "$tmp/quotes.toml" <<'PY'
import sys, tomllib
want = tomllib.load(open(sys.argv[1], "rb"))
got = tomllib.load(open(sys.argv[2], "rb"))
for n in ("browseros", "fetch", "git", "other", "last"):
    want["mcp_servers"][n]["enabled"] = False
assert got == want, got
assert got["mcp_servers"]["d"] == {"v": 'foo"', "u": "bar''"}, got["mcp_servers"]["d"]
PY

echo ok
