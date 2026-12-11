#!/usr/bin/env bash
export PATH=@path@:$PATH
set -euo pipefail
here=${HERDR_PLUGIN_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
# shellcheck source=/dev/null
. "$here/lib.sh"

rows() {
  if [ "$(repo_host)" != github ]; then
    echo "not a GitHub repository"
    return
  fi

  local branch
  branch=$(git branch --show-current)
  gh run list --json databaseId,displayTitle,status,conclusion,headBranch,event,createdAt,url \
    | jq -r --arg branch "$branch" '
      (if any(.[]; .status == "queued" or .status == "in_progress") then "#active" else empty end),
      (sort_by(.headBranch != $branch)[] |
        [.databaseId, .url, .status, (if .conclusion == "" then "-" else .conclusion end),
         .headBranch, .event, .createdAt, .displayTitle] | @tsv)'
}

preview() {
  local conclusion
  gh run view "$1"
  conclusion=$(gh run view "$1" --json conclusion --jq .conclusion)
  case $conclusion in
    failure | timed_out | startup_failure)
      printf '\n'
      gh run view "$1" --log-failed | tail -n 40
      ;;
  esac
}

case ${1:-} in
  --rows) rows ;;
  --once) pane_once "$here/actions.sh" ;;
  --preview)
    [[ ${2:-} =~ ^[0-9]+$ && $(repo_host) == github ]] || exit 0
    preview "$2"
    ;;
  "")
    pane_fzf "$here/actions.sh" --prompt 'actions> ' --with-nth '1,3..' \
      --header 'Enter preview · Ctrl-O browser · Ctrl-Y copy · Ctrl-R reload' \
      --bind 'ctrl-o:execute-silent(freund_link open {2}),ctrl-y:execute-silent(freund_link copy {2})'
    ;;
  *) exit 2 ;;
esac
