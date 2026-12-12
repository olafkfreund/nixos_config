#!/usr/bin/env bash
# Fixture test for the plan-progress herdr plugin: bash home/development/herdr-plugins/plan-progress/test.sh -> ok
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
checker=$(cd "$here/../../../.." && pwd)/scripts/check_plan_evidence.py
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail() {
  echo "FAIL: $*" >&2; exit 1
}
unset HERDR_BIN_PATH HERDR_SOCKET_PATH HERDR_PLUGIN_ID # never reach a running herdr

# The sources with @path@ set to fakes first, then this shell's PATH.
mkdir -p "$work/bin" "$work/src"
printf '#!/usr/bin/env bash\nexec python3 -I %q --status-json "$@"\n' "$checker" >"$work/bin/plan-status"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>"%s/plan-report.calls"\nexec python3 -I %q --report "$@"\n' "$work" "$checker" >"$work/bin/plan-report"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" >"%s/herdr.args"\n' "$work" >"$work/bin/herdr"
chmod +x "$work/bin/"*
for s in plan-pane.sh open.sh open-plan.sh; do
  sed "s|@path@|$work/bin:$PATH|" "$here/$s" >"$work/src/$s"
done
pane() { bash "$work/src/plan-pane.sh" --once; }

# A task repository: a base commit as origin/main, then branch feat/42-x with a plan, step 2 not done.
repo="$work/repo"
git init -q -b main "$repo"
git -C "$repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m base
git -C "$repo" update-ref refs/remotes/origin/main HEAD
mkdir "$repo/plan"
plan="$repo/plan/2026-12-09-42-fixture.md"
cat >"$plan" <<'PLAN'
---
status: approved
issue: 42
tiers:
  1: "light — fixture"
  2: "light — fixture"
files:
  - code
dependencies: []
---

# Plan: fixture

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the fixture works | test | pre-merge |
| O2 it is deployed | check | post-merge |

## Steps

1. code: first step → verify by test
2. code: second step → verify by test

## Evidence

- 1: `true` → ok
- O1: `true` → ok
- O2: `true` → early evidence
PLAN

# O3: no plan on main, none outside a repository.
out=$(cd "$repo" && pane)
[ "$out" = "no plan (main)" ] || fail "main: $out"
mkdir "$work/empty"
out=$(cd "$work/empty" && pane)
[ "$out" = "no plan (not a git repo)" ] || fail "no repo: $out"

# O1: the branch's plan, steps and outcomes marked; no gap line while a step is open.
git -C "$repo" checkout -q -b feat/42-x
out=$(cd "$repo" && pane)
grep -qx '2026-12-09-42-fixture.md  \[approved\]' <<<"$out" || fail "title: $out"
grep -qx '✓ 1\. code: first step → verify by test' <<<"$out" || fail "step 1: $out"
grep -qx '· 2\. code: second step → verify by test' <<<"$out" || fail "step 2: $out"
grep -qx '✓ O1 the fixture works' <<<"$out" || fail "O1: $out"
grep -qx '◷ O2 it is deployed' <<<"$out" || fail "O2, post-merge with early evidence: $out"
! grep -q '^Gaps:' <<<"$out" || fail "gap line before every step is done: $out"
# shellcheck disable=SC2016 # a literal Evidence line
echo '- 2: `true` → ok' >>"$plan"
out=$(cd "$repo" && pane)
[ "$(tail -n 1 <<<"$out")" = "Gaps: 0" ] || fail "gap line: $out"

# O4: PLAN_FILE wins over the branch, even on main.
git -C "$repo" checkout -q main
out=$(cd "$repo" && PLAN_FILE="$plan" pane)
grep -qx '2026-12-09-42-fixture.md  \[approved\]' <<<"$out" || fail "PLAN_FILE: $out"

# O4: the link pattern matches plan files only.
pattern=$(python3 -I -c 'import sys, tomllib; print(tomllib.load(open(sys.argv[1], "rb"))["link_handlers"][0]["pattern"])' \
  "$here/herdr-plugin.toml")
python3 -I - "$pattern" <<'PY' || fail "link pattern"
import re, sys
r = re.compile(sys.argv[1])
assert r.match("file:///home/u/repo/plan/2026-12-09-42-fixture.md")
assert r.match("file://p620/home/u/repo/plan/2026-12-09-42-fixture.md")
assert not r.match("file:///home/u/repo/spec/2026-12-09-42-fixture.md")
assert not r.match("https://github.com/o/r/blob/main/plan/2026-12-09-42-fixture.md")
assert not r.match("file:///home/u/repo/plan/notes.md")
PY

# O4: the click action opens the pane for that plan, in its repository; a missing file is refused.
HERDR_PLUGIN_CLICKED_URL="file://${plan// /%20}" bash "$work/src/open-plan.sh"
grep -qx -- "--cwd" "$work/herdr.args" || fail "no --cwd: $(cat "$work/herdr.args")"
grep -qx -- "$repo" "$work/herdr.args" || fail "cwd: $(cat "$work/herdr.args")"
grep -qx -- "PLAN_FILE=$plan" "$work/herdr.args" || fail "env: $(cat "$work/herdr.args")"
if HERDR_PLUGIN_CLICKED_URL="file://$repo/plan/2026-12-09-1-missing.md" bash "$work/src/open-plan.sh" 2>/dev/null; then
  fail "a missing plan was opened"
fi
# The open action uses the folder in the invocation context.
HERDR_PLUGIN_CONTEXT_JSON="{\"focused_pane_cwd\":\"$repo\"}" bash "$work/src/open.sh"
grep -qx -- "$repo" "$work/herdr.args" || fail "open cwd: $(cat "$work/herdr.args")"

# O3: a plan without ## Steps prints "steps could not be read" without a jq error.
no_steps="$repo/plan/2026-12-10-43-no-steps.md"
cat >"$no_steps" <<'PLAN'
---
status: approved
issue: 43
tiers: {}
files: []
dependencies: []
---

# Plan: no steps
PLAN
out=$(cd "$repo" && PLAN_FILE="$no_steps" pane 2>"$work/err") || fail "no_steps exited non-zero"
[ ! -s "$work/err" ] || fail "no_steps stderr: $(cat "$work/err")"
grep -qx 'steps could not be read' <<<"$out" || fail "no_steps: $out"

# O3: a plan with a bad Done when row prints without a jq error.
bad_dw="$repo/plan/2026-12-10-44-bad-dw.md"
cat >"$bad_dw" <<'PLAN'
---
status: approved
issue: 44
tiers:
  1: "light — fixture"
files: []
dependencies: []
---

# Plan: bad done when

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 bad when | test | later |

## Steps

1. code: first step → verify by test
PLAN
out=$(cd "$repo" && PLAN_FILE="$bad_dw" pane 2>"$work/err") || fail "bad_dw exited non-zero"
[ ! -s "$work/err" ] || fail "bad_dw stderr: $(cat "$work/err")"
grep -qx '· 1\. code: first step → verify by test' <<<"$out" || fail "bad_dw: $out"

# Loose all-done plan: no report line and plan-report is never called.
loose_done="$repo/plan/2026-12-10-45-loose-done.md"
cat >"$loose_done" <<'PLAN'
---
status: approved
issue: 45
tiers:
  1: "light — fixture"
reviewers:
  - @codex
files: []
dependencies: []
---

# Plan: loose done

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 works | test | pre-merge |

## Steps

1. code: first step → verify by test

## Evidence

- 1: `true` → ok
- O1: `true` → ok
PLAN
rm -f "$work/plan-report.calls"
out=$(cd "$repo" && PLAN_FILE="$loose_done" pane 2>"$work/err") || fail "loose_done exited non-zero"
[ ! -s "$work/err" ] || fail "loose_done stderr: $(cat "$work/err")"
! grep -q '^Gaps:' <<<"$out" || fail "loose_done showed report line: $out"
[ ! -e "$work/plan-report.calls" ] || fail "plan-report was called on loose plan"

# #3616: on main, the pane follows the numbered worktree with the newest task file; a stale one is not followed.
git -C "$repo" checkout -q main
git -C "$repo" -c user.name=t -c user.email=t@t worktree add -q -b feat/43-x "$work/wt43" origin/main
mkdir -p "$work/wt43/plan"
sed 's/^issue: 42$/issue: 43/' "$plan" >"$work/wt43/plan/2026-12-11-43-follow.md"
out=$(cd "$repo" && pane)
[ "$(head -n 1 <<<"$out")" = "following feat/43-x" ] || fail "follow header: $out"
grep -qx '2026-12-11-43-follow.md  \[approved\]' <<<"$out" || fail "followed plan: $out"
touch -d '8 days ago' "$work/wt43/plan/2026-12-11-43-follow.md"
out=$(cd "$repo" && pane)
[ "$out" = "no plan (main)" ] || fail "stale worktree followed: $out"

# The sidebar reporter (#3634): a stub herdr serves $sb/panes.json and records report-metadata calls.
sb="$work/sidebar"
mkdir -p "$sb/bin" "$sb/state" "$sb/xdg"
cat >"$sb/bin/herdr" <<EOF
#!/usr/bin/env bash
case "\$1 \$2" in
  "pane list") [ -e "$sb/gone" ] && exit 1; cat "$sb/panes.json" ;;
  "pane report-metadata") printf '%s\n' "\${*: -2:1} \${*: -1}" >>"$sb/reports" ;;
esac
EOF
printf '#!/usr/bin/env bash\nexit 0\n' >"$sb/bin/herdr-plan-task"
chmod +x "$sb/bin/"*
sed "s|@path@|$sb/bin:$work/bin:$PATH|" "$here/plan-sidebar.sh" >"$work/src/plan-sidebar.sh"
export HERDR_PLUGIN_STATE_DIR="$sb/state" XDG_STATE_HOME="$sb/xdg" HERDR_SOCKET_PATH="$sb/sock-a" XDG_CONFIG_HOME="$sb/cfg"
sidebar() { bash "$work/src/plan-sidebar.sh" "$@"; }
panes() { # pane_id=cwd ...
  local args=() p
  for p in "$@"; do args+=("{\"pane_id\":\"${p%%=*}\",\"foreground_cwd\":\"${p#*=}\",\"agent\":\"claude\"}"); done
  (
    IFS=,
    printf '{"result":{"panes":[%s]}}\n' "${args[*]}"
  ) >"$sb/panes.json"
}
last() { grep "^plan=.* $1\$" "$sb/reports" | tail -n 1 | sed "s/^plan=//; s/ $1\$//"; }
task() { # dir n kind status
  git init -q -b "feat/$2-x" "$1"
  mkdir -p "$1/$3"
  printf -- '---\nstatus: %s\nissue: %s\n---\n\n# x\n' "$4" "$2" >"$1/$3/2026-12-12-$2-x.md"
}
s1="$work/s1"
cp -r "$repo" "$s1"
git -C "$s1" checkout -q feat/42-x
sed -i '/^- 2: /d' "$s1/plan/2026-12-09-42-fixture.md"
s2="$work/s2"
cp -r "$s1" "$s2"
# shellcheck disable=SC2016 # literal backticks in a plan line
echo '- 2: `true` → ok' >>"$s2/plan/2026-12-09-42-fixture.md"
task "$work/s3" 51 plan draft
task "$work/s4" 52 spec approved
task "$work/s5" 53 intent draft
git init -q -b feat/54-x "$work/s6"
task "$work/s8" 3312 intent draft
git -C "$work/s8" checkout -q -b feat/12-x
mkdir -p "$work/nogit"
panes p1="$s1" p2="$s2" p3="$work/s3" p4="$work/s4" p5="$work/s5" p6="$work/s6" p7="$work/nogit" p8="$work/s8"
sidebar --once
[ "$(last p1)" = "#42 plan 1/2 · next: 2 code: second step →" ] || fail "sidebar: approved plan: $(last p1)"
[ "$(last p2)" = "#42 plan 2/2 ✓" ] || fail "sidebar: plan done: $(last p2)"
[ "$(last p3)" = "#51 plan draft" ] || fail "sidebar: plan draft: $(last p3)"
[ "$(last p4)" = "#52 spec approved" ] || fail "sidebar: spec: $(last p4)"
[ "$(last p5)" = "#53 intent draft" ] || fail "sidebar: intent: $(last p5)"
grep -qx 'plan= p6' "$sb/reports" || fail "sidebar: no-task-file pane not cleared"
grep -qx 'plan= p7' "$sb/reports" || fail "sidebar: non-git pane not cleared"
grep -qx 'plan= p8' "$sb/reports" || fail "sidebar: issue 12 matched a December file of #3312"

# The hook map wins for 12 h; a stale map falls back to the pane's cwd. Same pane ID, other socket: its own map.
mkdir -p "$sb/xdg/herdr-plan-task/$(printf %s "$sb/sock-a" | sha256sum | cut -c1-12)"
map="$sb/xdg/herdr-plan-task/$(printf %s "$sb/sock-a" | sha256sum | cut -c1-12)/p7"
printf '%s\t42\n' "$s2" >"$map"
mkdir -p "$sb/xdg/herdr-plan-task/$(printf %s "$sb/sock-b" | sha256sum | cut -c1-12)"
printf '%s\t51\n' "$work/s3" >"$sb/xdg/herdr-plan-task/$(printf %s "$sb/sock-b" | sha256sum | cut -c1-12)/p7"
panes p7="$work/nogit"
sidebar --once
[ "$(last p7)" = "#42 plan 2/2 ✓" ] || fail "sidebar: hook map: $(last p7)"
touch -d '13 hours ago' "$map"
sidebar --once
grep -q '^plan= p7$' <(tail -n 1 "$sb/reports") || fail "sidebar: stale map used"

# --start returns at once with its output closed, and the loop reports an Evidence append within 30 s.
panes p1="$s1"
: >"$sb/reports"
start=$EPOCHSECONDS
timeout 5 bash -c "bash '$work/src/plan-sidebar.sh' --start | cat" || fail "sidebar: --start held its output"
((EPOCHSECONDS - start <= 2)) || fail "sidebar: --start took over 2 s"
for _ in $(seq 20); do
  [ -n "$(last p1)" ] && break
  sleep 0.5
done
[ "$(last p1)" = "#42 plan 1/2 · next: 2 code: second step →" ] || fail "sidebar: loop first report: $(last p1)"
pidf=$(ls "$sb"/state/sidebar-*.pid)
read -r loop_pid _ <"$pidf"
kill -0 "$loop_pid" || fail "sidebar: loop not running"
# shellcheck disable=SC2016 # literal backticks in a plan line
echo '- 2: `true` → ok' >>"$s1/plan/2026-12-09-42-fixture.md"
start=$EPOCHSECONDS
until [ "$(last p1)" = "#42 plan 2/2 ✓" ]; do
  ((EPOCHSECONDS - start < 30)) || fail "sidebar: Evidence append not reported in 30 s"
  sleep 1
done

# Concurrency: a second reporter from the same root leaves the first; one from a new root replaces it.
sidebar --loop &
second=$!
sleep 1
! kill -0 "$second" 2>/dev/null || fail "sidebar: two reporters on one socket"
kill -0 "$loop_pid" || fail "sidebar: the first reporter died"
mkdir -p "$work/new-root" "$sb/cfg/herdr/plugins"
ln -s "$work/new-root" "$sb/cfg/herdr/plugins/nixos.plan-progress"
HERDR_PLUGIN_ROOT="$work/new-root" bash "$work/src/plan-sidebar.sh" --loop &
third=$!
for _ in $(seq 24); do
  kill -0 "$loop_pid" 2>/dev/null || break
  sleep 0.5
done
! kill -0 "$loop_pid" 2>/dev/null || fail "sidebar: the old root kept running"
sleep 1
kill -0 "$third" || fail "sidebar: the new root did not take over"
grep -q " $work/new-root\$" "$pidf" || fail "sidebar: pid file not handed over"
# A late launcher from the old root does not displace the linked one.
bash "$work/src/plan-sidebar.sh" --loop &
late=$!
sleep 1
! kill -0 "$late" 2>/dev/null || fail "sidebar: an old-root launcher stayed"
kill -0 "$third" || fail "sidebar: an old-root launcher displaced the linked reporter"
touch "$sb/gone"
for _ in $(seq 30); do
  kill -0 "$third" 2>/dev/null || break
  sleep 0.5
done
! kill -0 "$third" 2>/dev/null || fail "sidebar: loop outlived its server"

echo ok
