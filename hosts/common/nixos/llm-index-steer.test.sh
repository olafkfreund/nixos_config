#!/usr/bin/env bash
# Tests for llm-index-steer.py (#3671). Run: bash hosts/common/nixos/llm-index-steer.test.sh
# shellcheck disable=SC2015 # `test && ok || bad`: ok never fails
set -u
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
pass=0 fail=0
ok() {
  pass=$((pass + 1))
  echo "ok   $1"
}
bad() {
  fail=$((fail + 1))
  echo "FAIL $1"
}

root="$work/src"
mkdir -p "$root/sub/deep" "$root/excl/x" "$root/graphed/inner" "$work/outside"
mkdir -p "$root/graphed/graphify-out" && : >"$root/graphed/graphify-out/graph.json"
export XDG_RUNTIME_DIR="$work/run"
mkdir -p "$XDG_RUNTIME_DIR"
state="$XDG_RUNTIME_DIR/llm-index-steer"

# Stub MCP server: answers initialize and status, logs argv, refuses anything but the public arguments.
cat >"$work/stub.py" <<'EOF'
import json, os, sys, time
with open(os.environ["STUB_LOG"], "a") as f:
    f.write(" ".join(sys.argv[1:]) + "\n")
if sys.argv[1:] != ["mcp", "--tier", "public", "--config", "/cfg.toml"]:
    sys.exit(3)
time.sleep(float(os.environ.get("STUB_SLEEP", "0")))
state = os.environ.get("STUB_STATE", "ok")
for line in sys.stdin:
    m = json.loads(line)
    if m.get("method") == "initialize":
        print(json.dumps({"jsonrpc": "2.0", "id": m["id"], "result": {"capabilities": {}}}), flush=True)
    elif m.get("method") == "tools/call":
        name = os.environ.get("STUB_NAME", "source")
        st = {"roots": [{"name": name, "state": state}, {"name": "docs", "state": "ok"}]}
        res = {"content": [{"type": "text", "text": json.dumps(st)}]}
        print(json.dumps({"jsonrpc": "2.0", "id": m["id"], "result": res}), flush=True)
EOF
export STUB_LOG="$work/stub.log"
: >"$STUB_LOG"
mcp=$(printf '["%s", "-I", "%s", "mcp", "--tier", "public", "--config", "/cfg.toml"]' "$(command -v python3)" "$work/stub.py")
sed -e "s|@rootname@|source|" -e "s|@root@|$root|" -e "s|@exclude@|[\"$root/excl\"]|" -e "s|@mcp@|$mcp|" \
  "$here/llm-index-steer.py" >"$work/steer.py"

hook() { python3 -I "$work/steer.py" "$@"; }
cache() { mkdir -p "$state" && printf '{"ok": %s, "at": %s}' "$1" "$(($(date +%s) - ${2:-0}))" >"$state/status.json"; }
grep_ev() { # pattern path [session] [extra json]
  printf '{"session_id":"%s","cwd":"%s","tool_name":"Grep","tool_input":{"pattern":"%s","path":"%s"%s}}' \
    "${3:-s1}" "$root" "$1" "$2" "${4:-}"
}
expect() { # name code event [args]: a pass prints nothing; a deny prints only to stderr
  local name=$1 want=$2 ev=$3 out code
  shift 3
  out=$(printf '%s' "$ev" | hook "${@:-pre}" 2>"$work/err")
  code=$?
  LAST_ERR=$(cat "$work/err")
  if [ "$code" != "$want" ]; then
    bad "$name (exit $code, want $want: $LAST_ERR)"
  elif [ -n "$out" ] || { [ "$want" = 0 ] && [ -n "$LAST_ERR" ]; }; then
    bad "$name (unexpected output: $out / $LAST_ERR)"
  else
    ok "$name"
  fi
}
settle() { sleep 0.5; } # let a detached refresh finish before the next case sets the cache

# O1: deny once, with the exact call
cache true
expect "deny identifier" 2 "$(grep_ev adopt_uuid "$root/sub")"
case $LAST_ERR in *"search(query=\"adopt_uuid\", folder=\"$root/sub\", mode=\"words\")"*) ok "deny message names the call" ;;
  *) bad "deny message: $LAST_ERR" ;; esac
expect "relative path resolves under cwd" 2 "$(grep_ev rel_ident sub/deep)"

# O2: everything else passes
for p in 'a.*b' 'foo bar' 'x' 'ab' 'a|b' 'a\\d'; do expect "pass pattern $p" 0 "$(grep_ev "$p" "$root/sub")"; done
expect "pass glob filter" 0 "$(grep_ev glob_ident "$root/sub" s1 ',"glob":"*.nix"')"
expect "pass type filter" 0 "$(grep_ev type_ident "$root/sub" s1 ',"type":"py"')"
expect "pass outside root" 0 "$(grep_ev out_ident "$work/outside")"
expect "pass excluded path" 0 "$(grep_ev excl_ident "$root/excl/x")"
expect "pass graphify folder" 0 "$(grep_ev graph_ident "$root/graphed/inner")"
for t in Glob Read Edit Bash; do
  expect "pass tool $t" 0 "{\"session_id\":\"s1\",\"cwd\":\"$root\",\"tool_name\":\"$t\",\"tool_input\":{\"pattern\":\"tool_ident\",\"path\":\"$root/sub\"}}"
done
cache false
expect "pass not-ok cache" 0 "$(grep_ev notok_ident "$root/sub")"
cache true 300
expect "deny on a 5-minute-old cache" 2 "$(grep_ev warm_ident "$root/sub")"
cache true 601
expect "pass stale cache" 0 "$(grep_ev stale_ident "$root/sub")"
settle
cache true -120
expect "pass future-dated cache" 0 "$(grep_ev future_ident "$root/sub")"
settle
cache true
: >"$root/sub/file.txt"
expect "pass file path" 0 "$(grep_ev file_ident "$root/sub/file.txt")"
expect "pass missing path" 0 "$(grep_ev missing_ident "$root/nope")"
expect "pass newline in pattern" 0 "$(grep_ev 'nl_ident\n' "$root/sub")"
expect "pass newline in session id" 0 "$(grep_ev nlsid_ident "$root/sub" 's9\n')"

# O3: fail open, repeats, kill switch
cache true
expect "repeat passes" 0 "$(grep_ev adopt_uuid "$root/sub")"
expect "other session denied" 2 "$(grep_ev adopt_uuid "$root/sub" s2)"
expect "bad session id passes" 0 "$(grep_ev sid_ident "$root/sub" '../x')"
LLM_INDEX_STEER=0 expect "kill switch" 0 "$(grep_ev kill_ident "$root/sub")"
expect "broken stdin" 0 "not json"
printf 'garbage' >"$state/status.json"
expect "corrupt cache" 0 "$(grep_ev corrupt_ident "$root/sub")"
cache true
r1="$work/r1" r2="$work/r2"
for i in 1 2 3; do
  ev=$(grep_ev "race_$i" "$root/sub" s4)
  (
    printf '%s' "$ev" | hook pre 2>/dev/null
    echo $? >"$r1"
  ) &
  (
    printf '%s' "$ev" | hook pre 2>/dev/null
    echo $? >"$r2"
  ) &
  wait
  got=$(sort "$r1" "$r2" | tr '\n' ' ')
  if [ "$got" = "0 2 " ]; then ok "concurrent identical calls $i: one deny"; else bad "concurrent $i: $got"; fi
done

# Refresh: one detached run, public arguments only, both hooks return at once
rm -f "$state/status.json"
: >"$STUB_LOG"
start=$(date +%s%N)
(
  printf '%s' "$(grep_ev cold_a "$root/sub" s5)" | hook pre 2>/dev/null
  echo $? >"$r1"
) &
(
  printf '%s' "$(grep_ev cold_b "$root/sub" s5)" | hook pre 2>/dev/null
  echo $? >"$r2"
) &
wait
ms=$((($(date +%s%N) - start) / 1000000))
got=$(sort "$r1" "$r2" | tr '\n' ' ')
[ "$got" = "0 0 " ] && ok "cold cache allows" || bad "cold cache codes: $got"
[ "$ms" -lt 1000 ] && ok "cold hooks return fast (${ms} ms)" || bad "cold hooks took ${ms} ms"
for _ in $(seq 1 50); do
  [ -s "$state/status.json" ] && break
  sleep 0.2
done
grep -q '"ok": true' "$state/status.json" 2>/dev/null && ok "refresh wrote ok" || bad "refresh cache: $(cat "$state/status.json" 2>&1)"
[ "$(wc -l <"$STUB_LOG")" = 1 ] && ok "one refresh ran" || bad "refresh runs: $(wc -l <"$STUB_LOG")"
grep -qv '^mcp --tier public --config /cfg.toml$' "$STUB_LOG" && bad "non-public argv: $(cat "$STUB_LOG")" || ok "refresh used public arguments"
STUB_SLEEP=2
export STUB_SLEEP
rm -f "$state/status.json"
: >"$STUB_LOG"
start=$(date +%s%N)
(printf '%s' "$(grep_ev slow_a "$root/sub" s6)" | hook pre >/dev/null 2>&1) &
(printf '%s' "$(grep_ev slow_b "$root/sub" s6)" | hook pre >/dev/null 2>&1) &
wait
ms=$((($(date +%s%N) - start) / 1000000))
[ "$ms" -lt 1000 ] && ok "slow refresh does not block (${ms} ms)" || bad "slow refresh blocked ${ms} ms"
for _ in $(seq 1 50); do
  [ -s "$state/status.json" ] && break
  sleep 0.2
done
[ "$(wc -l <"$STUB_LOG")" = 1 ] && ok "slow refresh ran once" || bad "slow refresh runs: $(wc -l <"$STUB_LOG")"
unset STUB_SLEEP
STUB_STATE=error
export STUB_STATE
rm -f "$state/status.json"
printf '%s' "$(grep_ev err_ident "$root/sub" s7)" | hook pre >/dev/null 2>&1
for _ in $(seq 1 50); do
  [ -s "$state/status.json" ] && break
  sleep 0.2
done
grep -q '"ok": false' "$state/status.json" && ok "not-ok root writes ok false" || bad "error state: $(cat "$state/status.json")"
unset STUB_STATE
STUB_NAME=other
export STUB_NAME
rm -f "$state/status.json"
printf '%s' "$(grep_ev name_ident "$root/sub" s8)" | hook pre >/dev/null 2>&1
for _ in $(seq 1 50); do
  [ -s "$state/status.json" ] && break
  sleep 0.2
done
grep -q '"ok": false' "$state/status.json" && ok "other root name writes ok false" || bad "name check: $(cat "$state/status.json")"
unset STUB_NAME

# O4: session note
cache true
note=$(printf '{"session_id":"s1","cwd":"%s","hook_event_name":"SessionStart"}' "$root" | hook start)
len=$(printf '%s' "$note" | python3 -I -c 'import json,sys; d=json.load(sys.stdin)["hookSpecificOutput"]; assert d["hookEventName"]=="SessionStart"; print(len(d["additionalContext"]))' 2>&1)
case $len in '' | *[!0-9]*) bad "session note: $note ($len)" ;; *) [ "$len" -le 300 ] && ok "session note ${len} chars" || bad "note too long: $len" ;; esac
cache false
note=$(printf '{"session_id":"s1"}' | hook start)
[ -z "$note" ] && ok "no note when not ok" || bad "note when not ok: $note"
cache true 601
note=$(printf '{"session_id":"s1"}' | hook start)
[ -z "$note" ] && ok "no note when stale" || bad "note when stale: $note"
settle
cache true
note=$(printf '{"session_id":"s1"}' | LLM_INDEX_STEER=0 hook start)
[ -z "$note" ] && ok "kill switch silences the note" || bad "note with kill switch: $note"
rm -f "$state/status.json"
: >"$STUB_LOG"
printf '{"session_id":"s1"}' | LLM_INDEX_STEER=0 hook start >/dev/null
settle
[ ! -s "$STUB_LOG" ] && ok "kill switch starts no refresh" || bad "refresh with kill switch: $(cat "$STUB_LOG")"

# The private root is never named
if grep -rqs -e docs -e Documents "$state"; then bad "private name in state: $(grep -rls -e docs -e Documents "$state")"; else ok "state names no private root"; fi

echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
