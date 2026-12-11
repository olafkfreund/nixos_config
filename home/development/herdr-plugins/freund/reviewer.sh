#!/usr/bin/env bash
# The reviewer pane (#3616): files changed against the merge base with origin/main, plus uncommitted ones, each
# marked committed, staged or unstaged. Enter previews the diff, ctrl-s toggles staging, ctrl-r reloads.
#   --rows                 the list fzf shows: "<mark>\t<file>"
#   --preview <mark> <file> that row's diff
#   --toggle <file>        git add, or git restore --staged when nothing is left to add
#   --once                 the rows and the first row's preview
export PATH=@path@:$PATH
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
self="$here/reviewer.sh"

base() { git merge-base HEAD origin/main 2>/dev/null || git rev-parse HEAD; }

rows() {
  git rev-parse --show-toplevel >/dev/null 2>&1 || {
    echo "not a git repository"
    return
  }
  cd "$(git rev-parse --show-toplevel)"
  git diff --name-only "$(base)" HEAD | sed 's/^/committed\t/'
  git diff --cached --name-only | sed 's/^/staged\t/'
  {
    git diff --name-only
    git ls-files --others --exclude-standard
  } | sed 's/^/unstaged\t/'
}

show() { if command -v delta >/dev/null; then delta; else cat; fi; }

preview() {
  local mark=${1%%[[:space:]]*} f=$2
  cd "$(git rev-parse --show-toplevel)"
  case $mark in
    committed) git diff --color=always "$(base)" HEAD -- "$f" ;;
    staged) git diff --color=always --cached -- "$f" ;;
    unstaged)
      if git ls-files --error-unmatch -- "$f" >/dev/null 2>&1; then
        git diff --color=always -- "$f"
      else
        git diff --color=always --no-index -- /dev/null "$f" || true
      fi
      ;;
    *) return 0 ;;
  esac | show
}

# Staging happens only here, on ctrl-s; a reload never stages.
toggle() {
  cd "$(git rev-parse --show-toplevel)"
  if git status --porcelain -- "$1" | grep -q '^.[^ ]'; then
    git add -- "$1"
  elif ! git diff --cached --quiet -- "$1"; then
    git restore --staged -- "$1"
  fi
}

case ${1:-} in
  --rows)
    rows; exit
    ;;
  --preview)
    preview "${2:?mark}" "${3:?file}"; exit
    ;;
  --toggle)
    toggle "${2:?file}"; exit
    ;;
  --once)
    out=$(rows)
    printf '%s\n' "$out"
    first=$(head -n 1 <<<"$out")
    [[ $first == *$'\t'* ]] && preview "${first%%$'\t'*}" "${first#*$'\t'}"
    exit 0
    ;;
esac

sock=$(mktemp -u --suffix=.sock)
me=$(printf '%q' "$self")
# Background reload every 10 s through fzf --listen; it stops with the pane.
(
  while sleep 10; do
    curl -s --unix-socket "$sock" -X POST http://localhost -d "reload(bash $me --rows)" >/dev/null 2>&1 || true
  done
) &
timer=$!
trap 'kill "$timer" 2>/dev/null; rm -f "$sock"' EXIT
rows | fzf --listen="$sock" --delimiter '\t' --tabstop 11 --no-sort --reverse \
  --header 'enter preview · ctrl-s stage/unstage · ctrl-r reload' \
  --preview "bash $me --preview {1} {2}" --preview-window 'right,60%' \
  --bind "enter:refresh-preview" \
  --bind "ctrl-r:reload(bash $me --rows)" \
  --bind "ctrl-s:execute-silent(bash $me --toggle {2})+reload(bash $me --rows)" || true
