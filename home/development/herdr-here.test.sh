#!/usr/bin/env bash
# Tests herdr-here against a fake herdr-app. Never touches the live window.
unset HC_TERMINAL_ID
set -euo pipefail
helper=${1:?usage: herdr-here.test.sh <herdr-here>}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"
log=$tmp/do.log

# Space A is shown and focused (t1 in pA, t7 without a pane). Space B holds the caller t9 in pB, t8 in pC and
# t9's pane-less sub-agent t10. razer/t3 is remote.
cat >"$tmp/ls.json" <<'EOF'
{"spaces":[
 {"id":"sA","name":"a","active":true,"tabs":[{"id":"tbA","active":true,"terminals":[
   {"terminal":"t1","pane":"pA","sub_agents":[]},
   {"terminal":"t7","pane":null,"sub_agents":[]}]}]},
 {"id":"sB","name":"b","active":false,"tabs":[{"id":"tbB","active":true,"terminals":[
   {"terminal":"t9","pane":"pB","sub_agents":[{"terminal":"t10","pane":null,"sub_agents":[]}]},
   {"terminal":"t8","pane":"pC","sub_agents":[]}]}]},
 {"id":"razer/sR","name":"r","active":false,"tabs":[{"id":"razer/tbR","active":true,"terminals":[
   {"terminal":"razer/t3","pane":"razer/pR","sub_agents":[]}]}]}
]}
EOF

cat >"$tmp/bin/herdr-app" <<EOF
#!$BASH
case \$1 in
  ls) [[ -e "$tmp/ls-fails" ]] && { echo boom >&2; exit 1; }; cat "$tmp/ls.json" ;;
  do)
    printf '%s\n' "\$*" >>"$log"
    if [[ \$2 == terminal.show && -e "$tmp/show-fails" ]]; then echo '{"error":"gone"}'; exit 1; fi
    if [[ \$2 == pane.split && ! -e "$tmp/split-empty" ]]; then echo '{"pane":"pNEW","terminal":"tNEW"}'
    else echo '{}'; fi ;;
  *) echo "fake herdr-app: \$1" >&2; exit 64 ;;
esac
EOF
chmod +x "$tmp/bin/herdr-app"
# The core knows a hidden worker tH (in no space) and a finished tD.
cat >"$tmp/bin/hc" <<EOF
#!$BASH
[[ \$1 == ls ]] || exit 64
echo '{"terminals":[{"address":"tH","state":"live"},{"address":"tD","state":"done"}]}'
EOF
chmod +x "$tmp/bin/hc"
export PATH="$tmp/bin:$PATH"

pass=0
fail() {
  echo "FAIL $name: $*" >&2; exit 1
}
# run <name> <expected-exit> <terminal-or-empty> <args...>; leaves $out, $err and $log for the checks.
run() {
  name=$1 want=$2 term=$3
  shift 3
  : >"$log"
  set +e
  if [[ -n $term ]]; then
    HC_TERMINAL_ID=$term "$helper" "$@" >"$tmp/out" 2>"$tmp/err"
  else
    "$helper" "$@" >"$tmp/out" 2>"$tmp/err"
  fi
  rc=$?
  set -e
  out=$(cat "$tmp/out") err=$(cat "$tmp/err")
  [[ $rc == "$want" ]] || fail "exit $rc, want $want; stderr: $err"
}
log_is() { [[ $(cat "$log") == "$1" ]] || fail "log: $(cat "$log")"; }
ok() {
  echo "ok $name"
  pass=$((pass + 1))
}
refused() { # exit 1, nothing done, a herdr-here message
  local n=$1 t=$2
  shift 2
  run "$n" 1 "$t" "$@"
  log_is ""
  [[ $err == herdr-here:* ]] || fail "stderr: $err"
  ok
}

run pane 0 t9 pane
[[ $out == pB ]] || fail "out: $out"
log_is ""
ok

run split-right 0 t9 split right
log_is "do pane.split --direction right --pane pB"
[[ $(jq -r .pane <<<"$out") == pNEW ]] || fail "out: $out"
ok

run split-argv 0 t9 split down -- just test "a b"
[[ $(cat "$log") == "do pane.split --direction down --pane pB --argv "* ]] || fail "log: $(cat "$log")"
[[ $(sed 's/.* --argv //' "$log" | jq -c .) == '["just","test","a b"]' ]] || fail "argv: $(cat "$log")"
ok

run show 0 t9 show t8
log_is $'do pane.split --direction right --pane pB\ndo terminal.show --terminal t8 --pane pNEW'
[[ $(jq -r .pane <<<"$out") == pNEW ]] || fail "out: $out"
ok

run show-down 0 t9 show t8 down
[[ $(head -1 "$log") == "do pane.split --direction down --pane pB" ]] || fail "log: $(cat "$log")"
ok

run close 0 t9 close pC
log_is $'do terminal.show --pane pC\ndo pane.close --pane pC'
ok

run zoom 0 t9 zoom
log_is "do pane.zoom --pane pB"
ok

refused no-terminal "" split right
refused unknown-terminal t99 split right
refused nested-sub-agent t10 split right
refused null-pane t7 split right
refused bare-remote-id t3 split right
touch "$tmp/ls-fails"
refused ls-fails t9 split right
rm "$tmp/ls-fails"
refused close-self t9 close pB
refused close-other-tab t9 close pA
refused close-null t9 close null
refused close-empty t9 close ""
refused show-null t9 show null
refused show-unknown t9 show t99

run show-hidden-worker 0 t9 show tH
log_is $'do pane.split --direction right --pane pB\ndo terminal.show --terminal tH --pane pNEW'
ok
refused show-finished-worker t9 show tD

touch "$tmp/show-fails"
run show-fails 1 t9 show t8
log_is $'do pane.split --direction right --pane pB\ndo terminal.show --terminal t8 --pane pNEW\ndo pane.close --pane pNEW'
[[ $err == herdr-here:* ]] || fail "stderr: $err"
ok
run close-restore-fails 1 t9 close pC
log_is "do terminal.show --pane pC"
[[ $err == herdr-here:* ]] || fail "stderr: $err"
ok
rm "$tmp/show-fails"

touch "$tmp/split-empty"
run show-no-pane 1 t9 show t8
log_is "do pane.split --direction right --pane pB"
[[ $err == herdr-here:* ]] || fail "stderr: $err"
ok
rm "$tmp/split-empty"

for args in "bogus" "split left" "split right extra" "show t8 left"; do
  # shellcheck disable=SC2086 # word splitting is the point
  run "usage: $args" 2 t9 $args
  log_is ""
  ok
done

echo "$pass cases ok"
