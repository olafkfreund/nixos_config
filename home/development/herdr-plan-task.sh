#!/usr/bin/env bash
# herdr-plan-task (#3634): a Claude Code PostToolUse hook. It records which task an agent's herdr pane works on, so the
# sidebar reporter follows the worktree the agent edits, not only the pane's cwd. It must never fail, print or stall.
#   numbered branch at the touched path's git root -> write the map
#   unnumbered branch                               -> delete the map, only for an edited file_path: a
#                                                      Bash call from the main checkout keeps it (codex PR)
#   path outside git                                -> leave the map
[ -n "${HERDR_PANE_ID:-}" ] && [ -n "${HERDR_SOCKET_PATH:-}" ] || exit 0
{
  input=$(cat)
  file=$(jq -r '.tool_input.file_path // empty' <<<"$input") || exit 0
  path=${file:-$(jq -r '.cwd // empty' <<<"$input")}
  [ -n "$path" ] || exit 0
  [ -d "$path" ] || path=$(dirname "$path")
  out=$(git -C "$path" rev-parse --show-toplevel --abbrev-ref HEAD) || exit 0
  root=${out%%$'\n'*} branch=${out#*$'\n'}
  n=$(grep -o '[0-9]\+' <<<"$branch" | head -n 1)
  dir=${XDG_STATE_HOME:-$HOME/.local/state}/herdr-plan-task/$(printf %s "$HERDR_SOCKET_PATH" | sha256sum | cut -c1-12)
  map=$dir/$HERDR_PANE_ID
  if [ -z "$n" ]; then
    [ -z "$file" ] || rm -f "$map"
    exit 0
  fi
  mkdir -p "$dir"
  tmp=$(mktemp "$dir/.map.XXXXXX")
  printf '%s\t%s\n' "$root" "$n" >"$tmp" && mv "$tmp" "$map"
} >/dev/null 2>&1
exit 0
