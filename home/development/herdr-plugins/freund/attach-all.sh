#!/usr/bin/env bash
# "hc: attach all" (#3616): every live hc terminal that no TUI pane shows yet, each in its own tab.
export PATH=@path@:$PATH
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/lib.sh"
done_list=$(attached)
live | jq -r .address | sort -u | while read -r a; do
  grep -qxF -- "$a" <<<"$done_list" || "$BASH" "$here/attach.sh" attach "$a"
done
