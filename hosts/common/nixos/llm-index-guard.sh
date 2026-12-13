#!/usr/bin/env bash
# llm-index guard (#3672): the private tier is only served inside the llm-docs sandbox.
# Defence in depth, not enforcement: the agents' user can still run the store binary
# or sqlite3 directly (enforcement is #3677). Markers are mounts, never environment.
real=@real@

mcp=0 private=0 prev=
for a in "$@"; do
  case "$a" in
    mcp) mcp=1 ;;
    --tier=private) private=1 ;;
  esac
  [ "$prev" = --tier ] && [ "$a" = private ] && private=1
  prev=$a
done

inside() {
  [ -S /run/llm-docs.sock ] || return 1
  local name i=0 lo=0 n=0
  [ -r /proc/net/dev ] || return 1
  # the first two lines of /proc/net/dev are headers; every other line is one interface
  while IFS=: read -r name _; do
    i=$((i + 1))
    [ "$i" -le 2 ] && continue
    name=${name//[[:space:]]/}
    n=$((n + 1))
    [ "$name" = lo ] && lo=1
  done </proc/net/dev
  [ "$lo" = 1 ] && [ "$n" = 1 ]
}

if [ "$mcp" = 1 ] && [ "$private" = 1 ] && ! inside; then
  echo "llm-index: the private tier is only served inside llm-docs (#3672)" >&2
  exit 77
fi
exec "$real" "$@"
