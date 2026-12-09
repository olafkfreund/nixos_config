#!/usr/bin/env bash
# Action "open": the plan pane to the right of the focused pane, in that pane's folder.
export PATH=@path@:$PATH
set -euo pipefail
H="${HERDR_BIN_PATH:-herdr}"
cwd=""
if [ -n "${HERDR_PANE_ID:-}" ]; then
  cwd=$("$H" pane get "$HERDR_PANE_ID" 2>/dev/null | jq -r '.result.pane | .foreground_cwd // .cwd // empty') || cwd=""
fi
[ -n "$cwd" ] || cwd=$("$H" pane current 2>/dev/null | jq -r '.result.pane.cwd // empty') || cwd=""
exec "$H" plugin pane open --plugin "${HERDR_PLUGIN_ID:-nixos.plan-progress}" --entrypoint pane \
  --placement split --direction right ${cwd:+--cwd "$cwd"}
