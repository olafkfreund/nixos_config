#!/usr/bin/env bash
# The gitlab pane (#3616): this folder's GitLab issues (Alt-I) or merge requests (Alt-R) in fzf, glab's own repository.
export PATH=@path@:$PATH
set -euo pipefail
here=${HERDR_PLUGIN_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
# shellcheck source=/dev/null
. "$here/lib.sh"

# issue or mr: the fzf prompt the Alt keys set; --mr sets it, so a --once preview inherits it.
args=()
for a in "$@"; do
  if [ "$a" = --mr ]; then export FZF_PROMPT='mrs> '; else args+=("$a"); fi
done
set -- "${args[@]}"
kind=issue
if [[ ${FZF_PROMPT:-} == mrs* ]]; then kind=mr; fi

rows() {
  if [ "$(repo_host)" != gitlab ]; then
    echo "not a GitLab repository"
    return
  fi
  glab "$kind" list --output json | jq -r '.[] | [.iid, (.author.username // "-"), .title] | @tsv'
}

case ${1:-} in
  --rows) rows ;;
  --once) pane_once "$here/gitlab.sh" ;;
  --preview | --open | --copy)
    [[ ${2:-} =~ ^[0-9]+$ && $(repo_host) == gitlab ]] || exit 0
    if [ "$1" = --preview ]; then
      glab "$kind" view "$2"
    else
      url=$(glab "$kind" view "$2" --output json | jq -r .web_url)
      freund_link "${1#--}" "$url"
    fi
    ;;
  "")
    pane_fzf "$here/gitlab.sh" --prompt 'issues> ' \
      --header 'Alt-I issues · Alt-R merge requests · Enter preview · Ctrl-O browser · Ctrl-Y copy · Ctrl-R reload' \
      --bind 'alt-i:change-prompt(issues> )+reload-sync(freund_rows)' \
      --bind 'alt-r:change-prompt(mrs> )+reload-sync(freund_rows)' \
      --bind 'ctrl-o:execute-silent(freund_item --open {1}),ctrl-y:execute-silent(freund_item --copy {1})'
    ;;
  *) exit 2 ;;
esac
