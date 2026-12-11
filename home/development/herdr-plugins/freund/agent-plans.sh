#!/usr/bin/env bash
# The agent-plans pane (#3616): the plan of the hc agent in the pane it opened beside, redrawn every 5 s. Read-only.
# open.sh passes that pane's foreground argvs as FREUND_PANE_ARGV (a JSON list of argv lists); an attach pane's
# argv ends in "attach-pane.sh <address>". The plan is the agent-plans hook's file for that address.
export PATH=@path@:$PATH
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/lib.sh"
addr=$(jq -r "first(.[] | $ATTACH_ADDR) // empty" <<<"${FREUND_PANE_ARGV:-[]}" 2>/dev/null)

frame() {
  [ -n "$addr" ] || {
    echo "no plan: the pane beside is not an attached hc terminal"
    return
  }
  case $addr in
    */*)
      echo "plan on ${addr%%/*}: not shown"
      return
      ;;
  esac
  # The hook's safe_key: anything but letters, digits, "_" and "-" becomes "_".
  local f
  f="${HERDR_APP_HOME:-$HOME/.config/herdr-app}/data/agent-plans/${addr//[^A-Za-z0-9_-]/_}.json"
  [ -s "$f" ] || {
    echo "no plan for $addr"
    return
  }
  jq -r '(if (.title // "") != "" then .title else "plan (\(.app // "agent"))" end), "",
    ((.steps // [])[] | "\(if .status == "completed" then "✓" elif .status == "in_progress" then "▸" else "·" end) \(.text)",
      ((.items // [])[] | "    \(.)"))' "$f" 2>/dev/null || echo "plan for $addr could not be read"
}

if [ "${1:-}" = --once ]; then
  frame
  exit
fi
while :; do
  out=$(
    frame
    printf '\n%s\n' "$(date +%T) · $addr · every 5 s"
  )
  w=$(tput cols 2>/dev/null || echo 80)
  printf '\033[H\033[2J%s' "$(cut -c1-"$w" <<<"$out")"
  sleep 5
done
