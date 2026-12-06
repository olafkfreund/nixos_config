#!/usr/bin/env bash
# Tests agy-guard-probe-auto.sh with stub commands (#3440).
# shellcheck disable=SC2015 # pass and fail both return 0, so A && B || C is safe here
set -u
script="$(cd "$(dirname "$0")" && pwd)/agy-guard-probe-auto.sh"
[ -f "$script" ] || {
  echo "FAIL: $script missing"
  exit 1
}
fails=0
pass() { echo "ok   $1"; }
fail() {
  echo "FAIL $1"
  fails=$((fails + 1))
}

setup() { # $1 = agy version (may be empty); probe/doctor/systemctl exit codes from env
  # Never run a case against the host: stop if the stub tree cannot be made.
  work=$(mktemp -d) && [ -d "$work" ] && mkdir -p "$work/bin" "$work/cache/agy-implement" \
    || {
      echo "FAIL setup: cannot create the stub tree"
      exit 1
    }
  log="$work/calls"
  : >"$log"
  cat >"$work/bin/agy" <<EOF
#!/usr/bin/env bash
echo "$1"
EOF
  cat >"$work/bin/agy-guard-probe" <<EOF
#!/usr/bin/env bash
if [ -f "$work/cache/agy-implement/auto-attempted" ]; then a=\$(tr '\n' ',' <"$work/cache/agy-implement/auto-attempted"); else a=none; fi
echo "probe attempted=\$a" >>"$log"
exit \${PROBE_EXIT:-0}
EOF
  cat >"$work/bin/agent-mcp" <<EOF
#!/usr/bin/env bash
echo "doctor \$*" >>"$log"
exit \${DOCTOR_EXIT:-0}
EOF
  cat >"$work/bin/systemctl" <<EOF
#!/usr/bin/env bash
echo "systemctl \$* rundir=\${XDG_RUNTIME_DIR:-unset}" >>"$log"
exit \${SYSTEMCTL_EXIT:-0}
EOF
  chmod +x "$work/bin/"*
}
run() { PATH="$work/bin:$PATH" XDG_CACHE_HOME="$work/cache" bash "$script" "$@"; }
stamp() { printf '%s\n' "$1" >"$work/cache/agy-implement/probed"; }
attempted() { printf '%s\n' "$@" >"$work/cache/agy-implement/auto-attempted"; }
cleanup() { rm -rf "$work"; }

# check
setup 1.5.23
stamp "1.5.23 acp2"
[ "$(run check)" = skip ] && pass "check: exact stamp skips" || fail "check: exact stamp skips"
cleanup
setup 1.5.23
stamp "1.5.23"
[ "$(run check)" = start ] && pass "check: bare stamp starts" || fail "check: bare stamp starts"
cleanup
setup 1.5.23
stamp "1.5.23 acp1"
[ "$(run check)" = start ] && pass "check: old suffix starts" || fail "check: old suffix starts"
cleanup
setup 1.5.23
attempted 1.5.22 1.5.23
[ "$(run check)" = skip ] && pass "check: attempted skips" || fail "check: attempted skips"
cleanup
setup ""
[ "$(run check)" = skip ] && pass "check: empty version skips" || fail "check: empty version skips"
cleanup
setup 1.5.24
stamp "1.5.23 acp2"
[ "$(run check)" = start ] && pass "check: new version starts" || fail "check: new version starts"
cleanup

# run
setup 1.5.23
attempted 1.5.22
run run >/dev/null 2>&1
rc=$?
{ [ $rc = 0 ] && grep -qx 'probe attempted=1.5.22,1.5.23,' "$log" \
  && [ "$(cat "$work/cache/agy-implement/auto-attempted")" = "$(printf '1.5.22\n1.5.23')" ]; } \
  && pass "run: appends before the probe" || fail "run: appends before the probe ($(cat "$log"))"
cleanup

setup 1.5.23
AGY_PROBE_DOCTOR=1 PROBE_EXIT=1 run run >/dev/null 2>&1
rc1=$?
run run >/dev/null 2>&1
rc2=$?
{ [ $rc1 = 1 ] && [ $rc2 = 0 ] && [ "$(grep -c '^probe' "$log")" = 1 ] && ! grep -q '^doctor' "$log"; } \
  && pass "run: probe failure skips doctor, no second try" || fail "run: probe failure skips doctor, no second try ($rc1 $rc2)"
cleanup

setup 1.5.22
attempted 1.5.22 1.5.23
run run >/dev/null 2>&1
rc=$?
{ [ $rc = 0 ] && ! grep -q '^probe' "$log"; } && pass "run: rollback A->B->A does not retry" || fail "run: rollback A->B->A does not retry"
cleanup

setup 1.5.23
AGY_PROBE_DOCTOR=1 DOCTOR_EXIT=3 run run >/dev/null 2>&1
rc=$?
{ [ $rc = 3 ] && grep -qx 'doctor doctor --probe --backend agy' "$log"; } \
  && pass "run: doctor failure is the unit's failure" || fail "run: doctor failure is the unit's failure ($rc)"
cleanup

setup 1.5.23
AGY_PROBE_DOCTOR=0 run run >/dev/null 2>&1
rc=$?
{ [ $rc = 0 ] && ! grep -q '^doctor' "$log"; } && pass "run: no doctor without agent-mcp" || fail "run: no doctor without agent-mcp"
cleanup

setup 1.5.23
stamp "1.5.23 acp2"
AGY_PROBE_DOCTOR=1 run run >/dev/null 2>&1
rc=$?
{ [ $rc = 0 ] && ! grep -q '^probe' "$log" && grep -q '^doctor' "$log"; } \
  && pass "run: current stamp runs doctor only" || fail "run: current stamp runs doctor only"
cleanup

setup ""
run run >/dev/null 2>&1
rc=$?
{ [ $rc = 1 ] && ! grep -q '^probe' "$log"; } && pass "run: empty version fails" || fail "run: empty version fails"
cleanup

# queue
setup 1.5.23
out=$(env -u XDG_RUNTIME_DIR PATH="$work/bin:$PATH" XDG_CACHE_HOME="$work/cache" bash "$script" queue 2>&1)
rc=$?
{ [ $rc = 0 ] && grep -qx "systemctl --user start --no-block agy-guard-probe-auto.service rundir=/run/user/$(id -u)" "$log" \
  && [[ "$out" == *"queued for 1.5.23"* ]] && [[ "$out" != *NOT* ]]; } \
  && pass "queue: runtime-dir fallback" || fail "queue: runtime-dir fallback ($(cat "$log") / $out)"
cleanup

setup 1.5.23
out=$(SYSTEMCTL_EXIT=1 run queue 2>&1)
rc=$?
{ [ $rc = 0 ] && [[ "$out" == *"NOT queued for 1.5.23"* ]] && [ ! -e "$work/cache/agy-implement/auto-attempted" ]; } \
  && pass "queue: failure reported, exit 0" || fail "queue: failure reported, exit 0 ($rc / $out)"
cleanup

[ "$fails" = 0 ] && echo "agy-guard-probe-auto: all tests passed" || {
  echo "agy-guard-probe-auto: $fails failed"
  exit 1
}
