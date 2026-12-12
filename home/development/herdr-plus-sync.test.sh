#!/usr/bin/env bash
# Fixture test for herdr-plus-sync (#3634): bash home/development/herdr-plus-sync.test.sh -> ok
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
fail() {
  echo "FAIL: $*" >&2
  exit 1
}
freund=$here/herdr-plugins/freund
bash=$(command -v bash)
export HERDR_PLUS_CONFIG_DIR=$W/cfg HERDR_PLUS_PROJECTS=$W/projects.json
mkdir -p "$W/a" "$W/b" "$W/cfg/projects" "$W/cfg/worktrees"

projects() {
  python3 -I - "$W" "$bash" "$freund" "$@" <<'PY'
import json, sys
w, bash, freund, *names = sys.argv[1:]
tabs = [{"name": "agent", "panes": [
    {"command": "claude"},
    {"split": "down", "ratio": 0.3, "command": f"{bash} {freund}/issues.sh"},
    {"split": "right", "command": f"{bash} {freund}/actions.sh"}]}]
json.dump({"projects": [{"name": n.upper(), "slug": n, "dir": f"{w}/{n}", "repo": f"me/remote-{n}", "tabs": tabs}
                        for n in names]}, open(f"{w}/projects.json", "w"))
PY
}
sync() { bash "$here/herdr-plus-sync.sh" 2>"$W/err"; }
parse() { python3 -I -c 'import tomllib,sys; [tomllib.load(open(p,"rb")) for p in sys.argv[1:]]' "$@"; }
field() { python3 -I -c 'import tomllib,sys; d=tomllib.load(open(sys.argv[1],"rb")); print(eval(sys.argv[2]))' "$@"; }

# No override: the default, three panes, down then right, bash plus the freund scripts.
projects a b
sync
p=$W/cfg/projects/nix-a.toml
[ "$(head -1 "$p")" = "# managed-by: herdr-plus-sync" ] || fail "marker"
[ "$(field "$p" 'len(d["tabs"][0]["panes"])')" = 3 ] || fail "three panes"
[ "$(field "$p" '[x.get("split") for x in d["tabs"][0]["panes"]]')" = "[None, 'down', 'right']" ] || fail "splits"
[ "$(field "$p" 'd["tabs"][0]["panes"][1]["command"]')" = "$bash $freund/issues.sh" ] || fail "issues command"
[ "$(field "$W/cfg/worktrees/nix-a.toml" 'd["repo"]')" = a ] || fail "worktree repo is not the checkout name"
[ "$(field "$p" 'd["working_dir"]')" = "$W/a" ] || fail "working_dir"

# A valid override is used.
mkdir -p "$W/a/.herdr-plus"
printf '[[tabs]]\nname = "solo"\ncommand = "claude"\n' >"$W/a/.herdr-plus/layout.toml"
sync
[ "$(field "$p" 'd["tabs"][0]["name"]')" = solo ] || fail "valid override"

# A parseable override that breaks a rule falls back with a warning; the healthy project beside it is written.
mkdir -p "$W/b/.herdr-plus"
printf '[[tabs]]\nname = "solo"\ncommand = "claude"\n' >"$W/b/.herdr-plus/layout.toml"
for bad in \
  '[[tabs]]\nname = "x"\ncommand = "c"\n[[tabs.panes]]\ncommand = "p"\n' \
  '[[tabs]]\nname = "x"\n[[tabs.panes]]\n[[tabs.panes]]\n[[tabs.panes]]\n[[tabs.panes]]\n[[tabs.panes]]\n' \
  '[[tabs]]\nname = "x"\n[[tabs.panes]]\ncommand = "a"\n[[tabs.panes]]\nsplit = "left"\n'; do
  printf %b "$bad" >"$W/a/.herdr-plus/layout.toml"
  sync
  grep -q 'using the default layout' "$W/err" || fail "warning for: $bad"
  [ "$(field "$p" 'd["tabs"][0]["name"]')" = agent ] || fail "fallback for: $bad"
  [ "$(field "$W/cfg/projects/nix-b.toml" 'd["tabs"][0]["name"]')" = solo ] || fail "healthy neighbour"
done

# An override that is not UTF-8 falls back with a warning, and the next project is still written.
printf '\xff\xfe' >"$W/a/.herdr-plus/layout.toml"
rm -f "$W/cfg/projects/nix-b.toml"
sync
grep -q 'using the default layout' "$W/err" || fail "no warning for a non-UTF-8 override"
[ -e "$W/cfg/projects/nix-b.toml" ] || fail "a bad override stopped the sync"

# Unmarked files are never touched; a removed project's marked files are deleted.
echo 'name = "mine"' >"$W/cfg/projects/nix-mine.toml"
echo 'name = "hand"' >"$W/cfg/projects/nix-c.toml"
projects a c
sync
[ ! -e "$W/cfg/projects/nix-b.toml" ] && [ ! -e "$W/cfg/worktrees/nix-b.toml" ] || fail "removed project kept"
[ "$(cat "$W/cfg/projects/nix-mine.toml")" = 'name = "mine"' ] || fail "nix-mine touched"
[ "$(cat "$W/cfg/projects/nix-c.toml")" = 'name = "hand"' ] || fail "unmarked target touched"
grep -q 'not managed' "$W/err" || fail "skip warning"
[ ! -e "$W/cfg/worktrees/nix-c.toml" ] || fail "half of a colliding project written"

parse "$W"/cfg/projects/*.toml "$W"/cfg/worktrees/*.toml || fail "outputs parse"

# The two pane commands start in a GitHub repo and print rows, with a stub gh.
mkdir -p "$W/bin" "$W/repo"
cat >"$W/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
  "issue list") echo '[{"number":7,"title":"t","state":"OPEN","author":{"login":"me"},"updatedAt":"2026-12-12T00:00:00Z"}]' ;;
  "run list") echo '[{"databaseId":9,"displayTitle":"ci","status":"completed","conclusion":"success","headBranch":"main","event":"push","createdAt":"2026-12-12T00:00:00Z","url":"u"}]' ;;
esac
EOF
chmod +x "$W/bin/gh"
git -C "$W/repo" init -q && git -C "$W/repo" remote add origin git@github.com:me/repo.git
for s in issues actions; do
  out=$(cd "$W/repo" && PATH=$W/bin:$PATH "$bash" "$freund/$s.sh" --rows) || fail "$s rows"
  [ -n "$out" ] || fail "$s printed nothing"
done

echo ok
