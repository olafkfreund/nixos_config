#!/usr/bin/env bash
# Fixture test for herdr-plan-task (#3634): bash home/development/herdr-plan-task.test.sh -> ok
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
fail() {
  echo "FAIL: $*" >&2
  exit 1
}
export XDG_STATE_HOME=$W/state HERDR_SOCKET_PATH=$W/sock-a HERDR_PANE_ID=w1:p2
hook() { bash "$here/herdr-plan-task.sh" <<<"$1"; }
hash() { printf %s "$1" | sha256sum | cut -c1-12; }
map=$W/state/herdr-plan-task/$(hash "$W/sock-a")/w1:p2
git init -q -b main "$W/repo"
git -C "$W/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m base
git -C "$W/repo" worktree add -q -b feat/3634-x "$W/wt"
mkdir -p "$W/wt/home" "$W/outside"

# A numbered worktree writes the map, from file_path.
out=$(hook "{\"cwd\":\"$W/repo\",\"tool_input\":{\"file_path\":\"$W/wt/home/x.nix\"}}")
[ -z "$out" ] || fail "printed: $out"
[ "$(cat "$map")" = "$W/wt"$'\t'3634 ] || fail "map not written: $(cat "$map" 2>&1)"

# A path outside git leaves it.
hook "{\"cwd\":\"$W/outside\",\"tool_input\":{\"file_path\":\"$W/outside/a\"}}"
[ -e "$map" ] || fail "outside git cleared the map"

# Main-branch work deletes it.
hook "{\"cwd\":\"$W/repo\",\"tool_input\":{\"file_path\":\"$W/repo/README\"}}"
[ ! -e "$map" ] || fail "main-branch work kept the map"

# A Bash payload has no file_path: cwd decides.
hook "{\"cwd\":\"$W/wt/home\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"ls\"}}"
[ "$(cat "$map")" = "$W/wt"$'\t'3634 ] || fail "Bash payload"
# A Bash call from the main checkout keeps the map the last edit wrote.
hook "{\"cwd\":\"$W/repo\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"git -C $W/wt diff\"}}"
[ "$(cat "$map")" = "$W/wt"$'\t'3634 ] || fail "a main-checkout Bash call deleted the map"

# The same pane ID under another socket gets its own file.
HERDR_SOCKET_PATH=$W/sock-b hook "{\"cwd\":\"$W/wt\",\"tool_input\":{}}"
[ -e "$W/state/herdr-plan-task/$(hash "$W/sock-b")/w1:p2" ] && [ -e "$map" ] || fail "two sockets"

# No pane ID writes nothing; bad JSON exits 0 silently.
rm -rf "$W/state"
HERDR_PANE_ID='' hook "{\"cwd\":\"$W/wt\",\"tool_input\":{}}"
[ ! -e "$W/state" ] || fail "wrote without HERDR_PANE_ID"
out=$(hook 'not json' 2>&1) || fail "bad JSON exit"
[ -z "$out" ] || fail "bad JSON printed: $out"

echo ok
