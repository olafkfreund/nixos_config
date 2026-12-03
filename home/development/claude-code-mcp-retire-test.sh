#!/usr/bin/env bash
set -euo pipefail

desired=$1
activation=$2
export DRY_RUN_CMD=

# Every name the activation retires.
all=$(sed -n "s/^ *retired='\(.*\)'$/\1/p" "$activation")
[ "$(jq length <<<"$all")" -gt 0 ]

# One fixture run with the names in $1 (a JSON array) as the only stale keys. Run for each name alone, so each one
# must trigger the cleanup by itself, and for all of them together.
check() {
  local stale=$1
  fixture=$(mktemp -d)
  trap 'rm -rf "$fixture"' EXIT
  export HOME="$fixture"
  mkdir -p "$HOME/.claude"
  add() { jq --argjson r "$stale" '.mcpServers += ([$r[] | {(.): {command: "retired"}}] | add)'; }

  jq --slurpfile d "$desired" -n '
    $d[0] | .mcpServers += {unrelated: {command: "preserve", args: ["--flag"]}}
  ' | add >"$HOME/.claude.json"
  jq -n '{mcpServers: {
    unrelated: {command: "preserve", args: ["--flag"]}
  }, otherSetting: {nested: [1, 2]}}' | add >"$HOME/.claude/settings.local.json"

  for file in "$HOME/.claude.json" "$HOME/.claude/settings.local.json"; do
    jq -S --argjson r "$stale" '.mcpServers |= del(.[$r[]])' "$file" >"$file.expected"
  done

  bash "$activation" >/dev/null

  for file in "$HOME/.claude.json" "$HOME/.claude/settings.local.json"; do
    jq -e --argjson r "$stale" '[.mcpServers | has($r[])] | any | not' "$file" >/dev/null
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
  add <"$HOME/.claude.json" >"$fixture/c" && mv "$fixture/c" "$HOME/.claude.json"
  add <"$HOME/.claude/settings.local.json" >"$fixture/s" && mv "$fixture/s" "$HOME/.claude/settings.local.json"
  before=$(sha256sum "$HOME/.claude.json" "$HOME/.claude/settings.local.json")
  DRY_RUN_CMD="echo" bash "$activation" >/dev/null
  after=$(sha256sum "$HOME/.claude.json" "$HOME/.claude/settings.local.json")
  test "$before" = "$after"
  leftover=$(find "$HOME" -maxdepth 2 \( -name '.claude.json.*' -o -name '.settings.local.json.*' \) -print -quit)
  test -z "$leftover"

  rm -rf "$fixture"
  trap - EXIT
}

while read -r name; do
  check "[$name]"
done < <(jq -c '.[]' <<<"$all")
check "$all"
