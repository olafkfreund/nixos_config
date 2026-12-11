#!/usr/bin/env bash
# Fixture test for the nixos.freund herdr plugin (#3616): bash home/development/herdr-plugins/freund/test.sh -> ok
# Stubs for hc, herdr and fzf record every call; nothing reaches a running herdr or hc core.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
fail() {
  echo "FAIL: $*" >&2
  exit 1
}
unset HERDR_BIN_PATH HERDR_SOCKET_PATH HERDR_PLUGIN_ID HERDR_PANE_ID
export W

mkdir -p "$W/bin" "$W/src"
cat >"$W/bin/hc" <<'EOF'
#!/usr/bin/env bash
case $1 in
  ls) cat "$W/hc.json" ;;
  attach) echo "attach $2" >>"$W/hc.calls"; sleep "${FIX_ATTACH_S:-0}" ;;
esac
EOF
cat >"$W/bin/herdr" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$W/herdr.calls"
case "$1 $2" in
  "workspace list") cat "$W/ws.json" ;;
  "workspace create") echo '{"result":{"workspace":{"workspace_id":"w9","label":"x"},"pane":{"pane_id":"w9:p1"}}}' ;;
  "tab create")
    n=$(($(cat "$W/tab.n" 2>/dev/null || echo 0) + 1)); echo "$n" >"$W/tab.n"
    echo "{\"result\":{\"tab\":{\"tab_id\":\"w1:t$n\",\"root_pane\":{\"pane_id\":\"w1:p$n\"}}}}" ;;
  "pane list") cat "$W/panes.json" ;;
  "pane process-info") cat "$W/proc-$4.json" 2>/dev/null || echo '{"result":{"process_info":{"foreground_processes":[]}}}' ;;
  "pane read") echo '❯' ;;
  "pane current") echo '{"result":{"pane":{"pane_id":"w1:p7"}}}' ;;
esac
EOF
cat >"$W/bin/fzf" <<'EOF'
#!/usr/bin/env bash
grep -F -- "$FIX_PICK" | head -n 1
EOF
chmod +x "$W/bin/"*
for f in "$here"/*.sh; do
  [ "$(basename "$f")" = test.sh ] && continue
  sed "s|@path@|$W/bin:$PATH|" "$f" >"$W/src/$(basename "$f")"
done
[ "$(PATH="$W/bin:$PATH" command -v herdr)" = "$W/bin/herdr" ] || fail "stub herdr not first on PATH"
reset() { rm -f "$W/herdr.calls" "$W/hc.calls" "$W/tab.n" "$W"/proc-*.json; }
runs() { grep '^pane send-text' "$W/herdr.calls" 2>/dev/null | awk '{print $NF}' | sort | tr '\n' ' '; }

cat >"$W/hc.json" <<'EOF'
{"terminals":[
 {"address":"t3","agent":"claude-code","status":"idle","state":"live","where":"nixos / 1"},
 {"address":"razer/t3","agent":"x-hc-shell","state":"live","where":"~ / 1"},
 {"address":"t5","agent":"codex","status":"working","state":"live","where":"nixos / 2"},
 {"address":"t9","agent":"codex","status":"done","state":"finished","where":"nixos / 3"},
 {"address":"t8f","agent":"claude-code","status":"idle","state":"live","name":"probe"}]}
EOF
echo '{"result":{"workspaces":[{"workspace_id":"w1","label":"nixos"}]}}' >"$W/ws.json"
proc() { # pane id, argv as JSON
  printf '{"result":{"process_info":{"foreground_processes":[{"argv":%s}]}}}\n' "$2" >"$W/proc-$1.json"
}

# One pick: a tab in the existing "nixos" workspace, then the attach pane with the exact address.
reset
FIX_PICK="· t5" bash "$W/src/attach.sh" --pick
grep -qx 'tab create --workspace w1 --label nixos / 2 --no-focus' "$W/herdr.calls" || fail "pick: tab create"
grep -q "^pane send-text w1:p1 .*attach-pane.sh t5 $" "$W/herdr.calls" || fail "pick: send-text t5"
grep -qx "pane send-keys w1:p1 Enter" "$W/herdr.calls" || fail "pick: Enter"

# attach-all: t3 already shown, so razer/t3 (in a new "razer: ~" workspace) and t5; t9 is finished.
reset
echo '{"result":{"panes":[{"pane_id":"w1:p1"}]}}' >"$W/panes.json"
proc w1:p1 '["bash","/x/attach-pane.sh","t3"]'
bash "$W/src/attach-all.sh"
[ "$(runs)" = "razer/t3 t5 t8f " ] || fail "attach-all: got $(runs)"
grep -qx 'workspace create --label probe --no-focus' "$W/herdr.calls" || fail "attach-all: no-where terminal labelled by name"
grep -qx 'workspace create --label razer: ~ --no-focus' "$W/herdr.calls" || fail "attach-all: razer workspace"
grep -q '^pane send-text w9:p1 .*attach-pane.sh razer/t3 $' "$W/herdr.calls" || fail "attach-all: razer in its workspace"

# A second attach-all, with all three shown (one through hc's own argv), attaches nothing.
reset
echo '{"result":{"panes":[{"pane_id":"w1:p1"},{"pane_id":"w9:p1"},{"pane_id":"w1:p2"}]}}' >"$W/panes.json"
proc w1:p1 '["bash","/x/attach-pane.sh","t3"]'
proc w9:p1 '["hc","attach","razer/t3"]'
proc w1:p2 '["bash","/x/attach-pane.sh","t5"]'
echo '{"result":{"panes":[{"pane_id":"w1:p1"},{"pane_id":"w9:p1"},{"pane_id":"w1:p2"},{"pane_id":"w1:p3"}]}}' >"$W/panes.json"
proc w1:p3 '["bash","/x/attach-pane.sh","t8f"]'
bash "$W/src/attach-all.sh"
[ -z "$(runs)" ] || fail "second attach-all attached $(runs)"

# attach-pane: hc's status reaches the TUI mapped, and the agent is released on exit; a shell gets neither.
pane_case() { # address, status in hc ls, expected report state or "none"
  reset
  jq --arg a "$1" --arg s "$2" '.terminals |= map(if .address == $a then (if $s == "" then del(.status) else .status = $s end) else . end)' \
    "$W/hc.json" >"$W/hc2.json"
  cp "$W/hc.json" "$W/hc.keep"
  cp "$W/hc2.json" "$W/hc.json"
  FIX_ATTACH_S=0.6 FREUND_POLL=0.2 HERDR_PANE_ID=w1:p7 bash "$W/src/attach-pane.sh" "$1"
  cp "$W/hc.keep" "$W/hc.json"
  grep -qx "attach $1" "$W/hc.calls" || fail "attach-pane $1: no hc attach"
  if [ "$3" = none ]; then
    ! grep -q 'report-agent\|release-agent' "$W/herdr.calls" 2>/dev/null || fail "attach-pane $1: reported a shell"
  else
    [ "$(grep -c report-agent "$W/herdr.calls")" = 1 ] || fail "attach-pane $1 $2: one report expected"
    grep -q "^pane report-agent w1:p7 --source nixos.freund --agent .* --state $3$" "$W/herdr.calls" \
      || fail "attach-pane $1 $2: state $3"
    grep -q '^pane release-agent w1:p7 --source nixos.freund --agent ' "$W/herdr.calls" || fail "attach-pane $1: no release"
  fi
}
pane_case t3 "done" idle
pane_case t3 error unknown
pane_case t5 working working
pane_case t3 blocked blocked
pane_case razer/t3 "" none

echo ok
