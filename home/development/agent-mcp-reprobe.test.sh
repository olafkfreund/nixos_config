#!/usr/bin/env bash
# Tests agent-mcp-reprobe.sh with stub commands (agent-mcp #124). Never touches the host's state or GitHub.
# shellcheck disable=SC2015 # pass and fail both return 0, so A && B || C is safe here
set -u
script="$(cd "$(dirname "$0")" && pwd)/agent-mcp-reprobe.sh"
[ -f "$script" ] || {
  echo "FAIL: $script missing"
  exit 1
}
command -v jq >/dev/null || {
  echo "FAIL: jq is needed"
  exit 1
}
fails=0
pass() { echo "ok   $1"; }
fail() {
  echo "FAIL $1"
  fails=$((fails + 1))
}

setup() {
  # Never run a case against the host: stop if the stub tree cannot be made.
  work=$(mktemp -d) && [ -d "$work" ] && mkdir -p "$work/bin" "$work/cache/agy-implement" "$work/state" \
    || {
      echo "FAIL setup: cannot create the stub tree"
      exit 1
    }
  log="$work/calls"
  : >"$log"
  echo '[]' >"$work/issues.json"
  # doctor: FAKE_<backend> = ok | fail | failed (a recorded failed probe)
  cat >"$work/bin/agent-mcp" <<'EOF'
#!/usr/bin/env bash
b=""; while [ $# -gt 0 ]; do [ "$1" = --backend ] && b=$2; shift; done
echo "doctor $b" >>"$CALLS"
mode=$(eval echo "\${FAKE_$b:-ok}")
case $mode in
  ok) echo '{"checks":[{"backend":"'$b'","check":"version-gate","status":"ok","message":"probe passed for this version"}],"probed":[{"backend":"'$b'","version":"1.2.3","result":"probed","probes":[{"kind":"model","result":"ok"}]}]}'; exit 0 ;;
  fail) echo '{"checks":[{"backend":"'$b'","check":"version-gate","status":"fail","message":"not probed: the probe could not run (quota_exhausted)"}],"probed":[{"backend":"'$b'","version":"1.2.3","result":"not_run","probes":[{"kind":"model","result":"not_run"}]}]}'; exit 1 ;;
  failed) echo '{"checks":[{"backend":"'$b'","check":"version-gate","status":"fail","message":"the probe failed for this version; run doctor --probe"}],"probed":[{"backend":"'$b'","version":"1.2.3","result":"skipped","probes":[{"kind":"model","result":"failed"}]}]}'; exit 1 ;;
  recorded) echo '{"checks":[{"backend":"'$b'","check":"version-gate","status":"fail","message":"the probe failed for this version; run doctor --probe"}],"probed":[{"backend":"'$b'","version":"1.2.3","result":"skipped","probes":[{"kind":"model","result":"recorded"}]}]}'; exit 1 ;;
  disabled) echo '{"checks":[{"backend":"'$b'","check":"backend","status":"warn","message":"disabled in config"}],"probed":[{"backend":"'$b'","version":null,"result":"skipped","probes":[]}]}'; exit 0 ;;
  empty) exit 1 ;;
esac
EOF
  cat >"$work/bin/agy" <<'EOF'
#!/usr/bin/env bash
echo "${FAKE_AGY_VERSION:-1.5.30}"
EOF
  cat >"$work/bin/agy-guard-probe" <<'EOF'
#!/usr/bin/env bash
echo "agy-guard-probe" >>"$CALLS"
# The real one files its own issue unless told not to.
[ "${AGY_PROBE_NO_ISSUE:-}" = 1 ] || echo "guard-issue" >>"$CALLS"
# Like the real one: a pass writes the marker.
[ "${FAKE_GUARD_RC:-0}" = 0 ] && echo "${FAKE_AGY_VERSION:-1.5.30} acp2" >"$XDG_CACHE_HOME/agy-implement/probed"
exit "${FAKE_GUARD_RC:-0}"
EOF
  for cli in claude codex; do printf '#!/usr/bin/env bash\n' >"$work/bin/$cli"; done
  cat >"$work/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
echo "systemctl $*" >>"$CALLS"
exit "${FAKE_SYSTEMCTL_RC:-0}"
EOF
  cat >"$work/bin/bus" <<'EOF'
#!/usr/bin/env bash
echo "bus $1" >>"$CALLS"
exit "${FAKE_BUS_RC:-0}"
EOF
  # gh: issues live in $ISSUES as a JSON array; --jq filters are applied like gh does.
  cat >"$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
[ "$1" = auth ] && exit "${FAKE_GH_AUTH_RC:-0}"
[ "${FAKE_GH_RC:-0}" = 0 ] || exit 1
sub=$2; shift 2
expr="."; title=""; number=""; comment=""
while [ $# -gt 0 ]; do
  case $1 in
    --jq) expr=$2; shift ;;
    --title) title=$2; shift ;;
    --comment) comment=$2; shift ;;
    --body-file) cp "$2" "$ISSUES.body"; shift ;;
    -R|--state|--search|--json) shift ;;
    *) number=$1 ;;
  esac
  shift
done
case $sub in
  list) jq -r "$expr" "$ISSUES" ;;
  create)
    n=$(( $(jq length "$ISSUES") + 100 ))
    jq --arg t "$title" --argjson n "$n" '. + [{number: $n, title: $t}]' "$ISSUES" >"$ISSUES.new" && mv "$ISSUES.new" "$ISSUES"
    echo "create $title" >>"$CALLS" ;;
  edit) echo "edit $number" >>"$CALLS" ;;
  close)
    jq --argjson n "$number" 'map(select(.number != $n))' "$ISSUES" >"$ISSUES.new" && mv "$ISSUES.new" "$ISSUES"
    echo "close $number" >>"$CALLS"
    printf '%s\n' "$comment" >"$ISSUES.comment" ;;
esac
EOF
  chmod +x "$work/bin/"*
}

run() { # $1 = check | queue | run; the rest is the environment
  local what=$1
  shift
  env -i PATH="$work/bin:$PATH" HOME="$work" XDG_STATE_HOME="$work/state" XDG_CACHE_HOME="$work/cache" \
    XDG_RUNTIME_DIR="$work" CALLS="$log" ISSUES="$work/issues.json" REPROBE_HOST=host1 REPROBE_GH="$work/bin/gh" \
    REPROBE_BUS="$work/bin/bus" REPROBE_AGY=1 "$@" bash "$script" "$what"
}
calls() { grep -c "^$1" "$log" || true; }
cleanup() { rm -rf "$work"; }

# 1. check: start before a run, skip after one, start again when a CLI path changes.
setup
[ "$(run check)" = start ] && pass "check: start on first sight" || fail "check: start on first sight"
run run >/dev/null
[ "$(run check)" = skip ] && pass "check: skip once run" || fail "check: skip once run"
rm "$work/bin/codex" && printf '#!/usr/bin/env bash\n' >"$work/bin/codex2" && chmod +x "$work/bin/codex2" \
  && ln -s "$work/bin/codex2" "$work/bin/codex"
[ "$(run check)" = start ] && pass "check: start after a CLI changed" || fail "check: start after a CLI changed"
cleanup

# 2. queue never fails, and names the manual command when systemctl does.
setup
out=$(run queue FAKE_SYSTEMCTL_RC=1)
rc=$?
[ "$rc" = 0 ] && grep -q "NOT queued" <<<"$out" && pass "queue: exit 0 when systemctl fails" \
  || fail "queue: exit 0 when systemctl fails ($rc: $out)"
grep -q "start --no-block agent-mcp-reprobe.service" "$log" && pass "queue: --no-block" || fail "queue: --no-block"
cleanup

# 3. A failure opens one issue with the repair command and posts once; a second failure adds nothing.
setup
run run FAKE_codex=fail >/dev/null
[ "$(jq length "$work/issues.json")" = 1 ] && [ "$(jq -r '.[0].title' "$work/issues.json")" = "host1: codex 1.2.3 probe failed" ] \
  && pass "failure: one issue, titled by host, backend and version" || fail "failure: issue $(cat "$work/issues.json")"
[ "$(calls bus)" = 1 ] && pass "failure: one bus line" || fail "failure: bus lines $(calls bus)"
run run FAKE_codex=fail >/dev/null
[ "$(jq length "$work/issues.json")" = 1 ] && [ "$(calls create)" = 1 ] && [ "$(calls bus)" = 1 ] \
  && pass "second failure: no new issue, no new post" || fail "second failure: $(cat "$log")"
# 4. A pass closes it with the passing output.
run run >/dev/null
[ "$(jq length "$work/issues.json")" = 0 ] && grep -q "probe passed for this version" "$work/issues.json.comment" \
  && pass "pass: issue closed with the passing output" || fail "pass: $(cat "$work/issues.json")"
cleanup

# The repair command: --probe-if-changed for a probe that did not run, --probe for a recorded failure.
setup
run run FAKE_claude=failed REPROBE_BACKENDS=claude FAKE_GH_AUTH_RC=1 >"$work/out"
grep -q 'agent-mcp doctor --probe --backend claude' "$work/out" && pass "repair: --probe for a recorded failure" \
  || fail "repair: $(cat "$work/out")"
run run FAKE_claude=recorded REPROBE_BACKENDS=claude FAKE_GH_AUTH_RC=1 >"$work/out"
grep -q 'agent-mcp doctor --probe --backend claude' "$work/out" && pass "repair: --probe for a failure recorded earlier" \
  || fail "repair recorded: $(cat "$work/out")"
run run FAKE_claude=fail REPROBE_BACKENDS=claude FAKE_GH_AUTH_RC=1 >"$work/out"
grep -q 'agent-mcp doctor --probe-if-changed --backend claude' "$work/out" && pass "repair: --probe-if-changed when not run" \
  || fail "repair: $(cat "$work/out")"
cleanup

# 5. gh signed out or failing, and the bus failing: the report reaches the journal and the run exits 0.
setup
out=$(run run FAKE_codex=fail FAKE_GH_AUTH_RC=1)
rc=$?
[ "$rc" = 0 ] && grep -q "not filed: host1: codex 1.2.3 probe failed" <<<"$out" && grep -q "quota_exhausted" <<<"$out" \
  && pass "gh signed out: report in the journal, exit 0" || fail "gh signed out ($rc): $out"
out=$(run run FAKE_codex=fail FAKE_GH_RC=1)
rc=$?
[ "$rc" = 0 ] && grep -q "not filed" <<<"$out" && pass "gh failing: report in the journal, exit 0" || fail "gh failing ($rc): $out"
out=$(run run FAKE_codex=fail FAKE_BUS_RC=1)
rc=$?
[ "$rc" = 0 ] && grep -q "bus post failed" <<<"$out" && [ "$(jq length "$work/issues.json")" = 1 ] \
  && pass "bus failing: logged, issue still filed, exit 0" || fail "bus failing ($rc): $out"
cleanup

# 6. agy disabled: no agy-guard-probe. 7. The marker already current: no agy-guard-probe.
setup
run run REPROBE_AGY=0 >/dev/null
[ "$(calls agy-guard-probe)" = 0 ] && pass "agy disabled: no guard probe" || fail "agy disabled: $(cat "$log")"
: >"$log"
echo "1.5.30 acp2" >"$work/cache/agy-implement/probed"
run run >/dev/null
[ "$(calls agy-guard-probe)" = 0 ] && [ "$(calls "doctor agy")" = 1 ] && pass "marker current: no guard probe, doctor runs" \
  || fail "marker current: $(cat "$log")"
cleanup

# 8. A stale marker runs agy-guard-probe first; when it fails, agy is reported and doctor skips agy; it is
# tried at most once per version per day.
setup
run run FAKE_GUARD_RC=1 >/dev/null
[ "$(calls agy-guard-probe)" = 1 ] && [ "$(calls "doctor agy")" = 0 ] && [ "$(calls "doctor codex")" = 1 ] \
  && pass "guard probe failed: agy not doctored, others are" || fail "guard probe failed: $(cat "$log")"
[ "$(jq -r '.[0].title' "$work/issues.json")" = "host1: agy 1.5.30 probe failed" ] \
  && pass "guard probe failed: agy issue filed" || fail "guard probe failed: $(cat "$work/issues.json")"
run run FAKE_GUARD_RC=1 >/dev/null
[ "$(calls guard-issue)" = 0 ] && pass "guard probe: its own issue is off" || fail "guard probe filed its own issue"
[ "$(calls agy-guard-probe)" = 1 ] && pass "guard probe: once per version per day" || fail "guard probe twice: $(cat "$log")"
cleanup

# 9. A disabled backend proves nothing: its open issue stays open.
setup
run run FAKE_codex=fail REPROBE_BACKENDS=codex >/dev/null
run run FAKE_codex=disabled REPROBE_BACKENDS=codex >"$work/out"
[ "$(jq length "$work/issues.json")" = 1 ] && [ "$(calls close)" = 0 ] && grep -q "not checked" "$work/out" \
  && pass "disabled: issue kept open" || fail "disabled: $(cat "$work/out" "$work/issues.json")"
cleanup

# 10. No doctor output: an unknown-version issue with a placeholder, not a blank title.
setup
run run FAKE_codex=empty REPROBE_BACKENDS=codex >/dev/null
[ "$(jq -r '.[0].title' "$work/issues.json")" = "host1: codex unknown probe failed" ] && grep -q "(no doctor output)" "$work/issues.json.body" \
  && pass "empty output: unknown version, placeholder" || fail "empty output: $(cat "$work/issues.json")"
cleanup

# 11. The repair changes while the issue is open: its body is updated, nothing new is filed or posted.
setup
run run FAKE_codex=fail REPROBE_BACKENDS=codex >/dev/null
run run FAKE_codex=recorded REPROBE_BACKENDS=codex >/dev/null
[ "$(calls create)" = 1 ] && [ "$(calls bus)" = 1 ] && [ "$(calls edit)" = 1 ] \
  && grep -q "agent-mcp doctor --probe --backend codex" "$work/issues.json.body" \
  && pass "repair changed: body updated, no new issue or post" || fail "repair changed: $(cat "$log")"
cleanup

[ "$fails" = 0 ] && echo "all passed" || {
  echo "$fails failed"
  exit 1
}
