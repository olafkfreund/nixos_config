# shellcheck shell=bash
# Shared by the nixos.freund scripts (#3616). Sourced, never run.
H() { "${HERDR_BIN_PATH:-herdr}" "$@"; }

# Live hc terminals as JSON lines: address, where ("<space> / <n>"), agent, status (absent for a shell).
live() { hc ls | jq -c '.terminals[] | select(.state == "live")'; }

# The workspace label for an address: its hc space, prefixed with the machine for a remote terminal.
space_label() {
  local where=$2
  case $1 in
    */*) printf '%s: %s\n' "${1%%/*}" "${where%% / *}" ;;
    *) printf '%s\n' "${where%% / *}" ;;
  esac
}

# Addresses some TUI pane already shows: a foreground process whose argv ends in "attach <address>" (hc) or
# "attach-pane.sh <address>". Matched exactly, so t3 and razer/t3 stay apart.
attached() {
  H pane list | jq -r '.result.panes[].pane_id' | while read -r p; do
    H pane process-info --pane "$p" | jq -r '.result.process_info.foreground_processes[]?.argv
      | select(length >= 2) | select(.[-2] == "attach" or (.[-2] | endswith("attach-pane.sh"))) | .[-1]'
  done | sort -u
}
