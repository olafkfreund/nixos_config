#!/usr/bin/env bash
# Action "open": the plan pane to the right of the focused pane, in that pane's folder.
export PATH=@path@:$PATH
set -euo pipefail
H="${HERDR_BIN_PATH:-herdr}"
# The folder herdr captured for this invocation first; a live lookup only when it is missing.
cwd=$(jq -r '.focused_pane_cwd // empty' <<<"${HERDR_PLUGIN_CONTEXT_JSON:-{\}}" 2>/dev/null) || cwd=""
if [ -z "$cwd" ] && [ -n "${HERDR_PANE_ID:-}" ]; then
  cwd=$("$H" pane get "$HERDR_PANE_ID" 2>/dev/null | jq -r '.result.pane | .foreground_cwd // .cwd // empty') || cwd=""
fi
[ -n "$cwd" ] || cwd=$("$H" pane current 2>/dev/null | jq -r '.result.pane.cwd // empty') || cwd=""
exec "$H" plugin pane open --plugin "${HERDR_PLUGIN_ID:-nixos.plan-progress}" --entrypoint pane \
  --placement split --direction right ${cwd:+--cwd "$cwd"}
