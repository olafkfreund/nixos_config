#!/usr/bin/env bash
# Register agent-mcp in Codex's config.toml, appending only (#3316).
# Usage: codex-agent-mcp.sh <config.toml> <agent-mcp>. Needs codex and jq on PATH.
# A non-empty DRY_RUN_CMD prints what would happen and writes nothing.
set -euo pipefail

config=$1 server=$2
export CODEX_HOME="${config%/*}"
# mv would replace a symlinked config with a plain file.
if [ -L "$config" ]; then config=$(readlink -f "$config"); fi

table="[mcp_servers.agent_mcp]
command = \"$server\"
args = [\"serve\"]
tool_timeout_sec = 60
env_vars = [\"AGENT_MCP_DEPTH\"]"

warn() { echo "WARNING: codex agent-mcp: $*" >&2; }

tmp=
trap '[ -z "$tmp" ] || rm -f "$tmp"' EXIT

if [ ! -e "$config" ]; then
  if [ -n "${DRY_RUN_CMD:-}" ]; then
    echo "would create $config with the agent_mcp table"
    exit 0
  fi
  mkdir -p "${config%/*}"
  tmp=$(mktemp "$config.XXXXXX") # 0600
  printf '%s\n' "$table" >"$tmp"
  mv "$tmp" "$config"
elif grep -qxF '[mcp_servers.agent_mcp]' "$config"; then
  if ! codex mcp get agent_mcp --json 2>/dev/null \
    | jq -e --arg c "$server" '.transport.command == $c and .tool_timeout_sec != null' >/dev/null 2>&1; then
    warn "$config has its own agent_mcp table (other command, no tool_timeout_sec, or unreadable); left unchanged"
  fi
elif ! codex mcp list >/dev/null 2>&1; then
  warn "'codex mcp list' failed on $config; left unchanged"
elif codex mcp get agent_mcp >/dev/null 2>&1; then
  # Appending beside another spelling of the table would break the file.
  warn "$config already defines agent_mcp in another form; left unchanged"
elif [ -n "${DRY_RUN_CMD:-}" ]; then
  echo "would append the agent_mcp table to $config"
else
  tmp=$(mktemp "$config.XXXXXX")
  cp -p "$config" "$tmp"
  if [ -n "$(tail -c1 "$tmp")" ]; then echo >>"$tmp"; fi
  printf '\n%s\n' "$table" >>"$tmp"
  # An inline `mcp_servers = {...}` cannot be extended by a later table.
  check=$(mktemp -d)
  cp "$tmp" "$check/config.toml"
  if CODEX_HOME=$check codex mcp get agent_mcp >/dev/null 2>&1; then
    rm -rf "$check"
    mv "$tmp" "$config"
  else
    rm -rf "$check"
    warn "appending the agent_mcp table would make $config unreadable; left unchanged"
  fi
fi
