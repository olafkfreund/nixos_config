#!/usr/bin/env bash
# session-note (#3769): where a session's handoff note goes, and which one is current.
#   session-note path [dir]    print a new note's path, creating its folder
#   session-note latest [dir]  print the newest note under seven days old; always exit 0

notes_dir() { # dir
  local dir=${1:-$PWD} top
  # The common git dir's parent, so the main checkout and its worktrees share one folder.
  if top=$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null); then
    top=$(dirname "$top")
  else
    top=$(cd "$dir" 2>/dev/null && pwd) || top=$dir # ".": the folder's own name
  fi
  printf '%s/session-notes/%s' "${XDG_STATE_HOME:-$HOME/.local/state}" "$(basename "$top")"
}

case ${1:-} in
  path)
    set -e
    umask 077
    notes=$(notes_dir "${2:-}")
    mkdir -p "$notes"
    chmod 700 "$notes"
    printf '%s/%s.md\n' "$notes" "$(date +%Y-%m-%d-%H%M)"
    ;;
  latest)
    # The SessionStart hook runs this: print nothing rather than fail.
    find "$(notes_dir "${2:-}")" -maxdepth 1 -type f -name '*.md' -mtime -7 2>/dev/null | sort | tail -n 1
    exit 0
    ;;
  *)
    echo 'usage: session-note path|latest [dir]' >&2
    exit 2
    ;;
esac
