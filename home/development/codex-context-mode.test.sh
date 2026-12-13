#!/usr/bin/env bash
# Tests codex-context-mode.sh (#3683). Needs python3 on PATH.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cfg=$tmp/config.toml
bin=/home/u/.nix-profile/bin/context-mode-mcp
run() { bash "$here/codex-context-mode.sh" "$cfg" "$bin" "$1"; }
fail() {
  echo "FAIL: $*"
  cat "$cfg"; exit 1
}
entry() { python3 -I -c 'import sys,tomllib,json; print(json.dumps(tomllib.load(open(sys.argv[1],"rb")).get("mcp_servers",{}).get("context-mode")))' "$cfg"; }
others() { python3 -I -c 'import sys,tomllib,json; d=tomllib.load(open(sys.argv[1],"rb")); d.get("mcp_servers",{}).pop("context-mode",None); print(json.dumps(d,sort_keys=True))' "$cfg"; }

cat >"$cfg" <<'EOF'
model = "x"

[mcp_servers.agent_mcp]
command = "/a"
args = ["serve"]

[profiles.review]
model = "y"
EOF
before=$(others)

run on
[ "$(entry)" = '{"command": "'"$bin"'", "args": ["--agent", "codex"], "enabled_tools": ["ctx_index", "ctx_search", "ctx_stats", "ctx_resume"]}' ] \
  || fail "on: wrong entry $(entry)"
[ "$(others)" = "$before" ] || fail "on changed other settings"
[ "$(grep -c '^\[mcp_servers.context-mode\]' "$cfg")" = 1 ] || fail "on: not exactly one table"

snap=$(cat "$cfg")
run on
[ "$(cat "$cfg")" = "$snap" ] || fail "on twice changed the file"

# A stale table of ours (old tools) is rewritten in place.
sed -i 's/"ctx_resume"\]/"ctx_resume", "ctx_execute"]/' "$cfg"
run on
[ "$(cat "$cfg")" = "$snap" ] || fail "on did not restore a stale table"

run off
[ "$(entry)" = null ] || fail "off left the entry"
[ "$(others)" = "$before" ] || fail "off changed other settings"
run off

# A foreign entry stays, on and off.
printf '\n[mcp_servers.context-mode]\ncommand = "npx"\nargs = ["-y", "context-mode"]\n' >>"$cfg"
snap=$(cat "$cfg")
run on 2>/dev/null
[ "$(cat "$cfg")" = "$snap" ] || fail "on touched a foreign entry"
run off
[ "$(cat "$cfg")" = "$snap" ] || fail "off touched a foreign entry"

# Other TOML spellings of our own table are found, rewritten and removed.
for h in "[mcp_servers.'context-mode']" '[ mcp_servers . "context-mode" ]'; do
  printf 'model = "x"\n\n%s\ncommand = "%s"\nargs = []\n\n[profiles.review]\nmodel = "y"\n' "$h" "$bin" >"$cfg"
  run on
  [ "$(entry)" = '{"command": "'"$bin"'", "args": ["--agent", "codex"], "enabled_tools": ["ctx_index", "ctx_search", "ctx_stats", "ctx_resume"]}' ] \
    || fail "on: $h not rewritten"
  printf 'model = "x"\n\n%s\ncommand = "%s"\n' "$h" "$bin" >"$cfg"
  run off
  [ "$(entry)" = null ] || fail "off: $h not removed"
done

# Our table with a subtable: off removes both, on replaces both; the next table stays.
printf '[mcp_servers.context-mode]\ncommand = "%s"\n\n[mcp_servers.context-mode.env]\nA = "1"\n\n[profiles.review]\nmodel = "y"\n' "$bin" >"$cfg"
run off
[ "$(entry)" = null ] || fail "off left a subtable"
grep -q '^\[profiles.review\]' "$cfg" || fail "off removed the next table"
printf '[mcp_servers.context-mode]\ncommand = "%s"\n\n[mcp_servers.context-mode.env]\nA = "1"\n' "$bin" >"$cfg"
run on
[ "$(entry)" = '{"command": "'"$bin"'", "args": ["--agent", "codex"], "enabled_tools": ["ctx_index", "ctx_search", "ctx_stats", "ctx_resume"]}' ] \
  || fail "on kept a subtable: $(entry)"

# No config: on creates it, off does nothing.
rm "$cfg"
run off
[ ! -e "$cfg" ] || fail "off created a config"
run on
[ "$(python3 -I -c 'import sys,tomllib; print(len(tomllib.load(open(sys.argv[1],"rb"))["mcp_servers"]))' "$cfg")" = 1 ] \
  || fail "on did not create the table"

# Invalid TOML stays as it is.
printf 'broken = [\n' >"$cfg"
run on 2>/dev/null
[ "$(cat "$cfg")" = 'broken = [' ] || fail "invalid TOML was changed"

echo "codex-context-mode: all cases passed"
