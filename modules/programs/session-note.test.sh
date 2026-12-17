#!/usr/bin/env bash
# session-note (#3769): the seven-day window, the empty case and the folder mode.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export XDG_STATE_HOME="$tmp/state"
note() { bash "$here/session-note.sh" "$@"; }
fail() {
  echo "FAIL: $1" >&2
  exit 1
}

git init -q "$tmp/myrepo"
mkdir "$tmp/myrepo/sub" "$tmp/plain"

out=$(note latest "$tmp/myrepo") || fail "latest with no folder exits non-zero"
[ -z "$out" ] || fail "latest with no folder prints: $out"

path=$(note path "$tmp/myrepo/sub")
dir=$XDG_STATE_HOME/session-notes/myrepo
[[ $path == "$dir"/????-??-??-????.md ]] || fail "path: $path"
[ "$(stat -c %a "$dir")" = 700 ] || fail "folder mode is not 0700"
[[ $(note path "$tmp/plain") == */session-notes/plain/*.md ]] || fail "non-git folder name"
[[ $(cd "$tmp/plain" && note path .) == */session-notes/plain/*.md ]] || fail "a relative non-git folder is not named"

touch -d '8 days ago' "$dir/2000-01-01-0000.md"
out=$(note latest "$tmp/myrepo") || fail "latest with an old note exits non-zero"
[ -z "$out" ] || fail "an 8-day-old note is printed"

touch -d '4 days ago' "$dir/2000-01-05-0000.md"
[ "$(note latest "$tmp/myrepo")" = "$dir/2000-01-05-0000.md" ] || fail "a 4-day-old note is not printed"

touch "$dir/2000-01-09-0000.md"
[ "$(note latest "$tmp/myrepo/sub")" = "$dir/2000-01-09-0000.md" ] || fail "the newest note is not the one printed"

# A worktree shares the main checkout's notes, both ways: keyed on the common git dir, not the top level.
git -C "$tmp/myrepo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$tmp/myrepo" worktree add -q "$tmp/myrepo-42" -b wt 2>/dev/null
[ "$(note latest "$tmp/myrepo-42")" = "$dir/2000-01-09-0000.md" ] || fail "a worktree does not find the main checkout's note"
wt_path=$(note path "$tmp/myrepo-42")
[[ $wt_path == "$dir"/*.md ]] || fail "a worktree writes its note elsewhere: $wt_path"

echo "session-note: all checks passed"
