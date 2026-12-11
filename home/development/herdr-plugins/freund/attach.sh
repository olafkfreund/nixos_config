#!/usr/bin/env bash
# hc terminals in the TUI (#3616). --pick: choose one with fzf. attach <address>: open it in a tab of the
# workspace named after its hc space, created if missing.
export PATH=@path@:$PATH
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/lib.sh"

attach() {
  local a=$1 t where label ws out pane
  t=$(live | jq -c --arg a "$a" 'select(.address == $a)' | head -n 1)
  [ -n "$t" ] || {
    echo "no live hc terminal $a" >&2; return 1
  }
  where=$(jq -r '.where // .name // .address' <<<"$t")
  label=$(space_label "$a" "$where")
  ws=$(H workspace list | jq -r --arg l "$label" 'first(.result.workspaces[] | select(.label == $l) | .workspace_id) // empty')
  if [ -n "$ws" ]; then
    out=$(H tab create --workspace "$ws" --label "$where" --no-focus)
  else
    out=$(H workspace create --label "$label" --no-focus) # its first tab's pane takes this terminal
  fi
  pane=$(jq -r 'first(.. | objects | .pane_id? // empty)' <<<"$out")
  [ -n "$pane" ] || {
    echo "herdr returned no pane for $a" >&2; return 1
  }
  # Text sent before the new shell draws its prompt is lost, so wait for it (up to 5 s).
  for _ in $(seq 50); do
    H pane read "$pane" --source visible 2>/dev/null | grep -q '[^[:space:]]' && break
    sleep 0.1
  done
  # Typed into the pane's shell: pane run executes outside the pane's terminal, so hc attach would get no tty.
  H pane send-text "$pane" "$(printf '%q ' "$BASH" "$here/attach-pane.sh" "$a")" >/dev/null
  H pane send-keys "$pane" Enter >/dev/null
}

case ${1:-} in
  --pick)
    pick=$(live | jq -r '[(.where // .name // .address), (.agent // "shell" | sub(".*-hc-shell$"; "shell")), (.status // "-"), .address] | join(" · ")' \
      | fzf --prompt 'attach> ' --header 'an hc terminal to open in a TUI tab') || exit 0
    attach "${pick##* · }"
    ;;
  attach) attach "${2:?address}" ;;
  *)
    echo "usage: attach.sh --pick | attach <address>" >&2; exit 2
    ;;
esac
