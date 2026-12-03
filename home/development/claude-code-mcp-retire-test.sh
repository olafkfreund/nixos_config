#!/usr/bin/env bash
set -euo pipefail

desired=$1
activation=$2
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
export HOME="$fixture"
export DRY_RUN_CMD=
mkdir -p "$HOME/.claude"

# Every name the activation retires, so a reconcile that handles only some of them fails here.
retired=$(sed -n "s/^ *retired='\(.*\)'$/\1/p" "$activation")
[ "$(jq length <<<"$retired")" -gt 0 ]
stale() { jq --argjson r "$retired" '.mcpServers += ([$r[] | {(.): {command: "retired"}}] | add)'; }

jq --slurpfile d "$desired" -n '
  $d[0] | .mcpServers += {unrelated: {command: "preserve", args: ["--flag"]}}
' | stale >"$HOME/.claude.json"
jq -n '{mcpServers: {
  unrelated: {command: "preserve", args: ["--flag"]}
}, otherSetting: {nested: [1, 2]}}' | stale >"$HOME/.claude/settings.local.json"

for file in "$HOME/.claude.json" "$HOME/.claude/settings.local.json"; do
  jq -S --argjson r "$retired" '.mcpServers |= del(.[$r[]])' "$file" >"$file.expected"
done

bash "$activation" >/dev/null

for file in "$HOME/.claude.json" "$HOME/.claude/settings.local.json"; do
  jq -e --argjson r "$retired" '[.mcpServers | has($r[])] | any | not' "$file" >/dev/null
  jq -S . "$file" >"$file.actual"
  cmp -s "$file.expected" "$file.actual"
done

# The retired keys alone must trigger the shared-file reconcile.
test -f "$HOME/.claude.json.bak"

before=$(sha256sum "$HOME/.claude.json" "$HOME/.claude/settings.local.json")
bash "$activation" >/dev/null
after=$(sha256sum "$HOME/.claude.json" "$HOME/.claude/settings.local.json")
test "$before" = "$after"

# Dry run: nothing changes, and no temp copy (it holds credentials) is left behind.
rm -f "$HOME"/.claude.json.* "$HOME"/.claude/settings.local.json.*
stale <"$HOME/.claude.json" >"$fixture/c" && mv "$fixture/c" "$HOME/.claude.json"
stale <"$HOME/.claude/settings.local.json" >"$fixture/s" && mv "$fixture/s" "$HOME/.claude/settings.local.json"
before=$(sha256sum "$HOME/.claude.json" "$HOME/.claude/settings.local.json")
DRY_RUN_CMD="echo" bash "$activation" >/dev/null
after=$(sha256sum "$HOME/.claude.json" "$HOME/.claude/settings.local.json")
test "$before" = "$after"
leftover=$(find "$HOME" -maxdepth 2 \( -name '.claude.json.*' -o -name '.settings.local.json.*' \) -print -quit)
test -z "$leftover"
