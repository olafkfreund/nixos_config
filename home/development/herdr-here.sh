#!/usr/bin/env bash
# herdr-here: open and show panes beside the calling agent's own pane in the Herdr app (#3573).
# herdr-app's pane commands default to the focused pane, usually the owner's, so every call names a pane, found
# from $HC_TERMINAL_ID. Without one, nothing is done: never fall back to the focused pane.
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
usage: herdr-here pane
       herdr-here split right|down [-- argv...]
       herdr-here show <terminal> [right|down]
       herdr-here close <pane>
       herdr-here zoom
EOF
  exit 2
}
die() {
  echo "herdr-here: $*" >&2
  exit 1
}
app_do() { herdr-app "do" "$@"; }
direction() { [[ ${1:-} == right || ${1:-} == down ]] || usage; }
# herdr-app do reads null as an omitted argument, which means the focused pane.
real_id() { [[ -n $1 && $1 != null ]] || die "empty or null id"; }

verb=${1:-}
shift || true
case $verb in
  pane | zoom) [[ $# == 0 ]] || usage ;;
  split)
    direction "${1:-}"
    [[ $# == 1 || ${2:-} == -- ]] || usage
    ;;
  show)
    [[ $# == 1 || $# == 2 ]] || usage
    [[ $# == 1 ]] || direction "$2"
    ;;
  close) [[ $# == 1 ]] || usage ;;
  *) usage ;;
esac

me_term=${HC_TERMINAL_ID:-}
[[ -n $me_term ]] || die "HC_TERMINAL_ID is not set: not in a Herdr app terminal, so not driving the window"
if ! layout=$(herdr-app ls 2>&1); then
  die "herdr-app ls failed: $layout"
fi
# Only top-level terminals have panes; a sub-agent or a null pane is not "here".
me=$(jq -r --arg t "$me_term" \
  '[.spaces[].tabs[].terminals[] | select(.terminal == $t) | .pane] | first // empty' <<<"$layout") \
  || die "cannot read herdr-app ls"
[[ -n $me && $me != null ]] || die "terminal $me_term has no pane in the Herdr app"

case $verb in
  pane) printf '%s\n' "$me" ;;
  zoom) app_do pane.zoom --pane "$me" ;;
  split)
    if [[ $# -gt 2 ]]; then
      argv=$(jq -cn '$ARGS.positional' --args -- "${@:3}")
      app_do pane.split --direction "$1" --pane "$me" --argv "$argv"
    else
      app_do pane.split --direction "$1" --pane "$me"
    fi
    ;;
  show)
    term=$1
    real_id "$term"
    # A hidden hc worker (no label, no parent) is live in the core but not in the window's layout.
    if ! jq -e --arg t "$term" 'any(.spaces[].tabs[].terminals[] | ..; .terminal? == $t)' <<<"$layout" >/dev/null; then
      hc ls 2>/dev/null | jq -e --arg t "$term" 'any(.terminals[]; .address == $t and .state == "live")' >/dev/null \
        || die "no live terminal $term"
    fi
    split=$(app_do pane.split --direction "${2:-right}" --pane "$me")
    new=$(jq -r '.pane // empty' <<<"$split" 2>/dev/null || true)
    [[ -n $new && $new != null ]] || die "pane.split returned no pane: $split"
    if ! shown=$(app_do terminal.show --terminal "$term" --pane "$new" 2>&1); then
      # The new pane holds only the shell the split just started: safe to close.
      app_do pane.close --pane "$new" >/dev/null 2>&1 || die "terminal.show failed ($shown); new pane $new left open"
      die "terminal.show failed: $shown"
    fi
    printf '%s\n' "$split"
    ;;
  close)
    pane=$1
    real_id "$pane"
    [[ $pane != "$me" ]] || die "refusing to close my own pane"
    jq -e --arg me "$me" --arg p "$pane" \
      'any(.spaces[].tabs[] | select(any(.terminals[]; .pane == $me)) | .terminals[]; .pane == $p)' \
      <<<"$layout" >/dev/null || die "pane $pane is not in my tab"
    # Put back its own terminal first, so closing never ends a terminal it was only showing. On a plain split
    # this is a no-op that succeeds, so a failure is real: leave the pane open.
    restored=$(app_do terminal.show --pane "$pane" 2>&1) || die "could not restore pane $pane ($restored); left open"
    app_do pane.close --pane "$pane"
    ;;
esac
