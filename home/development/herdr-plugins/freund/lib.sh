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

# jq: the hc address an argv shows, or nothing. Only "hc attach <address>" and "attach-pane.sh <address>" count, so
# another program's "attach" (docker attach t3) does not. Matched exactly, so t3 and razer/t3 stay apart.
# shellcheck disable=SC2034 # used by the scripts that source this file
ATTACH_ADDR='select(length >= 2) | select((length >= 3 and .[-2] == "attach" and (.[-3] | test("(^|/)hc$")))
  or (.[-2] | endswith("/attach-pane.sh"))) | .[-1]'

# Addresses some TUI pane already shows.
attached() {
  H pane list | jq -r '.result.panes[].pane_id' | while read -r p; do
    H pane process-info --pane "$p" | jq -r ".result.process_info.foreground_processes[]?.argv | $ATTACH_ADDR"
  done | sort -u
}

repo_host() {
  local origin host
  origin=$(git remote get-url origin 2>/dev/null) || return 1
  case $origin in
    *://*)
      host=${origin#*://}
      host=${host%%/*}
      ;;
    *:*) host=${origin%%:*} ;;
    *) return 1 ;;
  esac
  host=${host##*@}
  case ${host%%:*} in
    github.com) echo github ;;
    gitlab.com) echo gitlab ;;
    *) return 1 ;;
  esac
}

pane_once() {
  local rows id
  rows=$("$BASH" "$1" --rows "${@:2}") || return
  rows=${rows#\#active$'\n'}
  [ -n "$rows" ] || return 0
  printf '%s\n' "$rows"
  IFS=$'\t' read -r id _ <<<"$rows"
  if [[ $id =~ ^[0-9]+$ ]]; then
    "$BASH" "$1" --preview "$id"
  fi
}

freund_item() { "$BASH" "$FREUND_PANE_SCRIPT" "$@"; }

freund_rows() {
  # #3634: a full reload every 300 s; the 60 s probe in pane_timer reloads sooner on a change.
  local rows updated=$EPOCHSECONDS delay=300 status=0
  rows=$(freund_item --rows) || status=$?
  rows=${rows#'#active'$'\n'}
  if [ "$(basename "$FREUND_PANE_SCRIPT")" = actions.sh ]; then
    awk -F'\t' '$1 ~ /^[0-9]+$/ && $3 != "completed" { print $1 }' <<<"$rows" >"$FREUND_PANE_DIR/active"
  fi
  printf '%s %s\n' "$updated" "$delay" >"$FREUND_PANE_DIR/cadence"
  [ -z "$rows" ] || printf '%s\n' "$rows"
  return "$status"
}

freund_link() {
  local url=$2
  [[ $url == https://* || $url == http://* ]] || return 1
  case $1 in
    open) xdg-open "$url" </dev/null >/dev/null 2>&1 & ;;
    copy) printf '%s' "$url" | wl-copy ;;
  esac
}

# One conditional GET (#3634). Succeeds only on a 200 whose ETag differs from the stored one; a first ETag is stored
# without a reload, because the pane has just loaded. gh may exit non-zero on a 304, so the status line decides.
probe_one() {
  local dir=$1 key=$2 endpoint=$3 old="" head status etag
  [ -s "$dir/etag-$key" ] && old=$(<"$dir/etag-$key")
  head=$(gh api -i -H "If-None-Match: $old" "$endpoint" 2>/dev/null | sed -n '1,/^\r\{0,1\}$/p') || true
  status=$(awk 'NR == 1 { print $2 }' <<<"$head")
  [ "$status" = 200 ] || return 1
  etag=$(awk 'tolower($1) == "etag:" { sub(/\r$/, ""); $1 = ""; sub(/^ /, ""); print; exit }' <<<"$head")
  [ -n "$etag" ] && [ "$etag" != "$old" ] || return 1
  printf '%s\n' "$etag" >"$dir/etag-$key"
  [ -n "$old" ]
}

# Probes the pane's endpoint, and on the runs pane each run that was active at the last reload. Succeeds on a change.
probe() {
  local dir=$1 repo changed=1 id
  case $(basename "$FREUND_PANE_SCRIPT") in
    issues.sh | actions.sh) ;;
    *) return 1 ;;
  esac
  if [ ! -e "$dir/repo" ]; then
    gh repo view --json nameWithOwner --jq .nameWithOwner >"$dir/repo" 2>/dev/null || : >"$dir/repo"
  fi
  repo=$(<"$dir/repo")
  [ -n "$repo" ] || return 1
  case $(basename "$FREUND_PANE_SCRIPT") in
    issues.sh) probe_one "$dir" issues "repos/$repo/issues?state=all&sort=updated&direction=desc&per_page=20" && changed=0 ;;
    actions.sh)
      probe_one "$dir" runs "repos/$repo/actions/runs?per_page=20" && changed=0
      if [ -s "$dir/active" ]; then
        while read -r id; do
          probe_one "$dir" "run-$id" "repos/$repo/actions/runs/$id" && changed=0
        done <"$dir/active"
      fi
      ;;
  esac
  return "$changed"
}

pane_reload() {
  curl --disable --fail --silent --max-time 2 --unix-socket "$1/fzf.sock" \
    --data 'trigger(ctrl-r)' http://localhost/ >/dev/null
}

pane_timer() {
  local dir=$1 updated delay last_request=0 last_probe=$EPOCHSECONDS
  # The private socket triggers the existing key binding, including its current filter.
  while sleep 5; do
    [ -s "$dir/cadence" ] || continue
    read -r updated delay <"$dir/cadence" || continue
    if ((EPOCHSECONDS - last_probe >= 60)); then
      last_probe=$EPOCHSECONDS
      if [ "$(repo_host)" = github ] && probe "$dir"; then
        pane_reload "$dir" && last_request=$updated
        continue
      fi
    fi
    ((updated > last_request && EPOCHSECONDS - updated >= delay)) || continue
    pane_reload "$dir" || continue
    last_request=$updated
  done
}

pane_fzf() (
  local timer=
  FREUND_PANE_SCRIPT=$1
  shift
  FREUND_PANE_DIR=$(mktemp -d)
  export FREUND_PANE_SCRIPT FREUND_PANE_DIR
  export -f freund_item freund_rows freund_link
  unset FZF_API_KEY
  trap 'if [ -n "$timer" ]; then kill "$timer" 2>/dev/null || :; fi; rm -rf "$FREUND_PANE_DIR"' EXIT
  trap 'exit 129' HUP
  trap 'exit 143' TERM
  pane_timer "$FREUND_PANE_DIR" &
  timer=$!

  fzf --with-shell "$BASH -c" --listen="$FREUND_PANE_DIR/fzf.sock" --no-sort --track \
    --delimiter=$'\t' --preview 'freund_item --preview {1}' --preview-window 'right:60%:hidden' \
    --bind 'start,ctrl-r:reload-sync(freund_rows)' --bind 'enter:show-preview' \
    "$@" </dev/null >/dev/null
)
