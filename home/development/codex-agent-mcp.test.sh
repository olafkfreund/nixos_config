#!/usr/bin/env bash
# Run: bash home/development/codex-agent-mcp.test.sh   (needs jq on PATH)
set -euo pipefail

script=$(cd "$(dirname "$0")" && pwd)/codex-agent-mcp.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"
server=/profile/bin/agent-mcp

# Fails on a file containing "[bad"; knows agent_mcp when the file mentions it.
cat >"$tmp/bin/codex" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
config=$CODEX_HOME/config.toml
if grep -qF '[bad' "$config"; then exit 1; fi
if grep -q '^mcp_servers = {' "$config" && grep -q '^\[mcp_servers\.' "$config"; then exit 1; fi
case "$1 $2" in
  'mcp list') ;;
  'mcp get')
    grep -q agent_mcp "$config" || exit 1
    command=$(sed -n 's/^command = "\(.*\)"$/\1/p' "$config")
    timeout=$(sed -n 's/^tool_timeout_sec = //p' "$config")
    jq -cn --arg c "$command" --argjson t "${timeout:-null}" '{transport: {command: $c}, tool_timeout_sec: $t}'
    ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$tmp/bin/codex"
export PATH="$tmp/bin:$PATH"

expected='[mcp_servers.agent_mcp]
command = "/profile/bin/agent-mcp"
args = ["serve"]
tool_timeout_sec = 60
env_vars = ["AGENT_MCP_DEPTH", "AGENT_MCP_CONFIG", "XDG_CONFIG_HOME", "XDG_STATE_HOME", "XDG_DATA_HOME", "HERDR_ENV", "HERDR_SESSION", "HERDR_SOCKET_PATH", "HERDR_PANE_ID"]'

total=0
new_case() {
  total=$((total + 1))
  dir=$tmp/$total
  config=$dir/config.toml
  mkdir -p "$dir"
}
run() { DRY_RUN_CMD="${1:-}" bash "$script" "$config" "$server" >"$tmp/out" 2>"$tmp/err"; }
tables() { grep -cxF '[mcp_servers.agent_mcp]' "$config"; }
unchanged() {
  cp -p "$config" "$tmp/before"
  run "${1:-}"
  cmp "$config" "$tmp/before"
  [[ $(ls -A "$dir") == config.toml ]]
}

# fresh, also without the directory
new_case
config=$dir/new/config.toml
run
[[ $(cat "$config") == "$expected" && $(stat -c %a "$config") == 600 && ! -s $tmp/err ]]

# run twice: one table
new_case
printf 'model = "m"\n' >"$config"
run
run
[[ $(tables) == 1 && $(cat "$config") == $'model = "m"\n\n'"$expected" && ! -s $tmp/err ]]
[[ $(ls -A "$dir") == config.toml ]]

# no trailing newline
new_case
printf 'model = "m"' >"$config"
run
[[ $(cat "$config") == $'model = "m"\n\n'"$expected" ]]

# an existing different table: unchanged, with a warning
new_case
printf '[mcp_servers.agent_mcp]\ncommand = "other"\ntool_timeout_sec = 60\n' >"$config"
unchanged
grep -q WARNING "$tmp/err"
new_case
printf '[mcp_servers.agent_mcp]\ncommand = "%s"\n' "$server" >"$config"
unchanged
grep -q WARNING "$tmp/err"

# another spelling of the table: unchanged, with a warning
new_case
printf '[mcp_servers."agent_mcp"]\ncommand = "other"\n' >"$config"
unchanged
grep -q WARNING "$tmp/err"

# malformed: unchanged, with a warning
new_case
echo '[bad' >"$config"
unchanged
grep -q WARNING "$tmp/err"

# dry run: unchanged, and nothing created
new_case
echo 'model = "m"' >"$config"
unchanged echo
grep -q 'would append' "$tmp/out"
new_case
config=$dir/new/config.toml
run echo
grep -q 'would create' "$tmp/out"
[[ ! -e $dir/new ]]

# mode preserved
new_case
echo 'model = "m"' >"$config"
chmod 0640 "$config"
run
[[ $(tables) == 1 && $(stat -c %a "$config") == 640 ]]

# a symlinked config stays a link
new_case
echo 'model = "m"' >"$dir/real.toml"
ln -s real.toml "$config"
run
[[ -L $config && $(tables) == 1 ]]

# inline mcp_servers table: appending would break the file, so it stays
new_case
printf 'mcp_servers = { nixd = { command = "x" } }\n' >"$config"
unchanged
grep -q 'unreadable' "$tmp/err"

# The second managed list (#3352) migrates too; the same names in another order are the user's own.
herdr='env_vars = ["AGENT_MCP_DEPTH", "HERDR_ENV", "HERDR_SESSION", "HERDR_SOCKET_PATH", "HERDR_PANE_ID"]'
new_case
printf '%s\n[other]\nx = 1\n' "${expected%env_vars*}$herdr" >"$config"
run
[[ $(cat "$config") == "$expected"$'\n[other]\nx = 1' && ! -s $tmp/err ]]
unchanged
new_case
printf '%s\n' "${expected%env_vars*}"'env_vars = ["HERDR_ENV", "AGENT_MCP_DEPTH", "HERDR_SESSION", "HERDR_SOCKET_PATH", "HERDR_PANE_ID"]' >"$config"
unchanged

# Only migrate the exact legacy table, preserving adjacent settings and permissions.
old="${expected%env_vars*}"'env_vars = ["AGENT_MCP_DEPTH"]'
new_case
printf '%s\n[other]\nx = 1\n' "$old" >"$config"
chmod 0640 "$config"
unchanged echo
run
[[ $(cat "$config") == "$expected"$'\n[other]\nx = 1' && $(stat -c %a "$config") == 640 ]]
unchanged
new_case
reordered="${old%tool_timeout_sec*}"$'env_vars = ["AGENT_MCP_DEPTH"] # keep\ntool_timeout_sec = 60.0'
printf '%s\n[other]\nenv_vars = ["unrelated"]\n' "$reordered" >"$config"
run
reordered_expected="${old%tool_timeout_sec*}env_vars = ${expected##*env_vars = }"$' # keep\ntool_timeout_sec = 60.0\n[other]\nenv_vars = ["unrelated"]'
[[ $(cat "$config") == "$reordered_expected" ]]
unchanged
new_case
printf '%s\ncustom = true\n' "$old" >"$config"
unchanged

echo "codex-agent-mcp: $total cases passed"
