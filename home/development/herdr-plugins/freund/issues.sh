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

  local state=${FZF_PROMPT:-open> } args=()
  state=${state%%>*}
  if [ "${1:-}" = --state ]; then
    state=${2:?issue state}
  fi
  case $state in
    open | closed) args=(--state "$state") ;;
    mine) args=(--assignee @me) ;;
    *) return 2 ;;
  esac
  gh issue list --json number,title,state,author,updatedAt "${args[@]}" \
    | jq -r '.[] | [.number, .state, (.author.login // "-"), .updatedAt, .title] | @tsv'
}

case ${1:-} in
  --rows) rows "${@:2}" ;;
  --once) pane_once "$here/issues.sh" "${@:2}" ;;
  --preview | --open | --copy)
    [[ ${2:-} =~ ^[0-9]+$ && $(repo_host) == github ]] || exit 0
    if [ "$1" = --preview ]; then
      gh issue view "$2"
    else
      url=$(gh issue view "$2" --json url --jq .url)
      freund_link "${1#--}" "$url"
    fi
    ;;
  "")
    pane_fzf "$here/issues.sh" --prompt 'open> ' \
      --header 'Alt-O open · Alt-C closed · Alt-M mine · Enter preview · Ctrl-O browser · Ctrl-Y copy · Ctrl-R reload' \
      --bind 'alt-o:change-prompt(open> )+reload-sync(freund_rows)' \
      --bind 'alt-c:change-prompt(closed> )+reload-sync(freund_rows)' \
      --bind 'alt-m:change-prompt(mine> )+reload-sync(freund_rows)' \
      --bind 'ctrl-o:execute-silent(freund_item --open {1}),ctrl-y:execute-silent(freund_item --copy {1})'
    ;;
  *) exit 2 ;;
esac
