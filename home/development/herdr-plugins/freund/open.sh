#!/usr/bin/env bash
# Opens one of this plugin's panes (#3616) in the focused pane's folder. Split panes go to the right; popups
# (picker, markdown, lazygit) take the manifest's placement, since --placement does not accept popup.
export PATH=@path@:$PATH
set -euo pipefail
entry=${1:?entrypoint}
H="${HERDR_BIN_PATH:-herdr}"
cwd=$(jq -r '.focused_pane_cwd // empty' <<<"${HERDR_PLUGIN_CONTEXT_JSON:-{\}}" 2>/dev/null) || cwd=""
if [ -z "$cwd" ] && [ -n "${HERDR_PANE_ID:-}" ]; then
  cwd=$("$H" pane get "$HERDR_PANE_ID" 2>/dev/null | jq -r '.result.pane | .foreground_cwd // .cwd // empty') || cwd=""
fi
[ -n "$cwd" ] || cwd=$("$H" pane current 2>/dev/null | jq -r '.result.pane.cwd // empty') || cwd=""
args=(plugin pane open --plugin "${HERDR_PLUGIN_ID:-nixos.freund}" --entrypoint "$entry")
# agent-plans reads the attach address from the focused pane's foreground argvs.
if [ "$entry" = agent-plans ]; then
  pane=$(jq -r '.focused_pane_id // empty' <<<"${HERDR_PLUGIN_CONTEXT_JSON:-{\}}" 2>/dev/null) || pane=""
  pane=${pane:-${HERDR_PANE_ID:-}}
  [ -n "$pane" ] || pane=$("$H" pane current 2>/dev/null | jq -r '.result.pane.pane_id // empty') || pane=""
  argv=$("$H" pane process-info --pane "$pane" 2>/dev/null | jq -c '[.result.process_info.foreground_processes[]?.argv]') || argv="[]"
  args+=(--env "FREUND_PANE_ARGV=${argv:-[]}")
fi
case $entry in
  picker | markdown | lazygit) ;;
  *) args+=(--placement split --direction right) ;;
esac
exec "$H" "${args[@]}" ${cwd:+--cwd "$cwd"}
