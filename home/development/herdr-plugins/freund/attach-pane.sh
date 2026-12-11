#!/usr/bin/env bash
# Runs in a TUI pane (#3616): hc attach <address> in the foreground, while a background loop reports the hc
# terminal's agent state to the TUI every 5 s. A shell (no status in hc ls) gets no report.
export PATH=@path@:$PATH
set -uo pipefail
a=${1:?address}
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/lib.sh"
pane=${HERDR_PANE_ID:-$(H pane current 2>/dev/null | jq -r '.result.pane.pane_id // empty')}
agent_file=$(mktemp)

# hc's statuses to the four the TUI accepts.
state() {
  case $1 in
    working) echo working ;;
    blocked) echo blocked ;;
    idle | done) echo idle ;;
    *) echo unknown ;;
  esac
}

report() {
  local last="" t agent status s
  while :; do
    t=$(live | jq -c --arg a "$a" 'select(.address == $a)' | head -n 1)
    agent=$(jq -r '.agent // empty' <<<"$t" 2>/dev/null)
    status=$(jq -r '.status // empty' <<<"$t" 2>/dev/null)
    if [ -n "$pane" ] && [ -n "$status" ] && [ -n "$agent" ]; then
      s=$(state "$status")
      if [ "$s" != "$last" ]; then
        if H pane report-agent "$pane" --source nixos.freund --agent "$agent" --state "$s" >/dev/null 2>&1; then
          printf '%s\n' "$agent" >"$agent_file"
          last=$s
        fi
      fi
    fi
    sleep "${FREUND_POLL:-5}"
  done
}

report &
loop=$!
hc attach "$a"
rc=$?
kill "$loop" 2>/dev/null
wait "$loop" 2>/dev/null
if [ -n "$pane" ] && [ -s "$agent_file" ]; then
  H pane release-agent "$pane" --source nixos.freund --agent "$(cat "$agent_file")" >/dev/null 2>&1 || true
fi
rm -f "$agent_file"
exit "$rc"
