#!/usr/bin/env bash
# Tests llm-index-guard.sh (#3672) against a stub real binary, outside the llm-docs sandbox.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

printf '#!/usr/bin/env bash\necho "stub:$*"\n' >"$work/real"
chmod +x "$work/real"
sed "s|@real@|$work/real|" "$here/llm-index-guard.sh" >"$work/guard"
chmod +x "$work/guard"

fail=0
passes() {
  local out
  if ! out=$("$work/guard" "$@" 2>&1) || [ "$out" != "stub:$*" ]; then
    echo "FAIL pass-through: $* -> $out"
    fail=1
  fi
}
refuses() {
  local out rc=0
  out=$("$work/guard" "$@" 2>&1) || rc=$?
  if [ "$rc" != 77 ] || [[ "$out" == *stub:* ]] || [[ "$out" != *"only served inside llm-docs"* ]]; then
    echo "FAIL refusal: $* -> rc=$rc $out"
    fail=1
  fi
}

passes status --json
passes index --config /x
passes mcp --tier public
passes mcp --tier=public
passes --config /x mcp --tier public
refuses mcp --tier private
refuses mcp --tier=private
refuses --config /x mcp --tier private

[ "$fail" = 0 ] && echo "llm-index-guard: all tests passed"
exit "$fail"
