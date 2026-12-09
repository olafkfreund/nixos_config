#!/usr/bin/env bash
# Link action "open-plan": the plan pane for the clicked plan file, in that plan's repository.
export PATH=@path@:$PATH
set -euo pipefail
H="${HERDR_BIN_PATH:-herdr}"
url="${HERDR_PLUGIN_CLICKED_URL:?plan-progress: no clicked url}"
path=$(python3 -I -c 'import sys, urllib.parse as u; print(u.unquote(u.urlparse(sys.argv[1]).path))' "$url")
[ -f "$path" ] || {
  echo "plan-progress: no such plan: $path" >&2; exit 1
}
root=$(dirname "$(dirname "$path")")
exec "$H" plugin pane open --plugin "${HERDR_PLUGIN_ID:-nixos.plan-progress}" --entrypoint pane \
  --placement split --direction right --cwd "$root" --env "PLAN_FILE=$path"
