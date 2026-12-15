#!/usr/bin/env bash
# Tests trim.sh against fixtures: PATH stubs for ss, loginctl and herdr-app; never the real app (#3606).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf -- "$t"' EXIT
mkdir -p "$t/bin" "$t/proc/42" "$t/proc/43" "$t/idle" "$t/home"
uid=$(id -u)

cat >"$t/bin/ss" <<'EOF'
#!/usr/bin/env bash
n=$(($(cat "$FIX/ss.n" 2>/dev/null || echo 0) + 1)); echo "$n" >"$FIX/ss.n"
if [ "$n" -gt 1 ] && [ -f "$FIX/ss.later" ]; then cat "$FIX/ss.later"; else cat "$FIX/ss.out"; fi
[ -f "$FIX/ss.fail" ] && exit 1
exit 0
EOF
cat >"$t/bin/loginctl" <<'EOF'
#!/usr/bin/env bash
n=$(($(cat "$FIX/sid.n" 2>/dev/null || echo 0) + 1)); echo "$n" >"$FIX/sid.n"
if [ "$n" -gt 1 ] && [ -f "$FIX/sid.later" ]; then cat "$FIX/sid.later"; else echo "${FIX_SID}"; fi
EOF
cat >"$t/bin/herdr-app" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  status) [ -f "$FIX/status.fail" ] && exit 1; cat "$FIX/status" ;;
  do) echo "$HERDR_APP_HOME $*" >>"$FIX/calls" ;;
  *) exit 2 ;;
esac
EOF
chmod +x "$t/bin/"*
[ "$(PATH="$t/bin:$PATH" command -v herdr-app)" = "$t/bin/herdr-app" ] || {
  echo "stub not first on PATH"; exit 1
}

sock="u_str LISTEN 0 0 $t/home/herdr-app.sock 1 * 0 users:((\"herdr-app\",pid=42,fd=9))"
reset() {
  rm -f "$t/ss.n" "$t/ss.later" "$t/ss.fail" "$t/sid.n" "$t/sid.later" "$t/status.fail" "$t/calls"
  echo "$sock" >"$t/ss.out"
  printf 'VmRSS:\t%s kB\n' $((500 * 1024)) >"$t/proc/42/status"
  printf '{"session": "s1", "reported_session": "s1", "status": "idle", "at": %s}\n' "$(date +%s)" >"$t/idle/$uid"
  echo '{"overlays": [], "errors": []}' >"$t/status"
}
fails=0
check() { # name, expected log prefix, expected restart calls, [args]
  local out calls
  out=$(FIX=$t FIX_SID=s1 TRIM_UID=${TRIM_UID:-$uid} PATH="$t/bin:$PATH" TRIM_HOME="$t/home" TRIM_IDLE_DIR="$t/idle" TRIM_PROC="$t/proc" \
    TRIM_MAX_MB=400 bash -euo pipefail "$here/trim.sh" "${@:4}")
  calls=$(grep -c "do app.restart" "$t/calls" 2>/dev/null || true)
  if [[ "$out" != "$2"* ]] || [ "${calls:-0}" != "$3" ]; then
    echo "FAIL $1: got '$out' and ${calls:-0} calls"
    fails=$((fails + 1))
  fi
}

reset
: >"$t/ss.out"
check "no listener" "skip: no single" 0
reset
{
  echo "$sock"
  echo "${sock/pid=42/pid=43}"
} >"$t/ss.out"
check "two listeners" "skip: no single" 0
reset
printf 'VmRSS:\t%s kB\n' $((400 * 1024)) >"$t/proc/42/status"
check "rss at threshold" "skip: rss 400" 0
reset
printf 'VmRSS:\t%s kB\n' $((100 * 1024)) >"$t/proc/42/status"
check "rss below" "skip: rss 100" 0
reset
rm "$t/idle/$uid"
check "no idle report" "skip: not idle" 0
reset
printf '{"session": "s1", "reported_session": "s1", "status": "idle", "at": %s}\n' $(($(date +%s) - 121)) >"$t/idle/$uid"
check "stale report" "skip: not idle" 0
reset
printf '{"session": "s1", "reported_session": "s1", "status": "idle", "at": %s}\n' $(($(date +%s) + 60)) >"$t/idle/$uid"
check "report from the future" "skip: not idle" 0
reset
cp "$t/idle/$uid" "$t/idle/0"
TRIM_UID=0 check "report owned by another user" "skip: not idle" 0
reset
touch "$t/ss.fail"
check "ss fails after partial output" "skip: no single" 0
reset
echo s2 >"$t/sid.later"
check "idle withdrawn before restart" "skip: changed" 0
reset
sed -i 's/"idle"/"busy"/' "$t/idle/$uid"
check "not idle status" "skip: not idle" 0
reset
sed -i 's/"s1", "status"/"s2", "status"/; s/"session": "s1"/"session": "s2"/' "$t/idle/$uid"
check "another session" "skip: not idle" 0
reset
echo '{"overlays": [{"id": "x"}], "errors": []}' >"$t/status"
check "overlay open" "skip: overlay" 0
reset
echo '{}' >"$t/status"
check "status {}" "skip: overlay" 0
reset
echo '{"overlays": null}' >"$t/status"
check "overlays null" "skip: overlay" 0
reset
touch "$t/status.fail"
check "status fails" "skip: overlay" 0
reset
echo 'not json' >"$t/status"
check "status malformed" "skip: overlay" 0
reset
echo "${sock/pid=42/pid=43}" >"$t/ss.later"
check "pid changed" "skip: changed" 0
reset
check "all clear dry run" "would restart: rss 500 MB pid 42" 0 --dry-run
reset
check "all clear" "restart: rss 500 MB pid 42" 1
grep -q "^$t/home do app.restart" "$t/calls" || {
  echo "FAIL restart not pinned to TRIM_HOME"
  fails=$((fails + 1))
}
broken() {
  echo '{"overlays": [{"id": "x"}], "errors": ["mod a: cx.spawn(fn) exceeded the per-runtime outstanding host task limit of 1024"]}' >"$t/status"
  printf 'VmRSS:\t%s kB\n' $((100 * 1024)) >"$t/proc/42/status"
  rm "$t/idle/$uid"
}
reset
broken
check "host task limit" "restart: host task limit pid 42" 1
reset
broken
check "host task limit dry run" "would restart: host task limit pid 42" 0 --dry-run

# Above the ceiling (default 800 MB) idle is not needed, but every other guard still is (#3739).
big() {
  reset
  printf 'VmRSS:\t%s kB\n' $((900 * 1024)) >"$t/proc/42/status"
  rm "$t/idle/$uid"
}
big
check "ceiling, not idle" "restart: ceiling rss 900 MB pid 42" 1
big
echo '{"overlays": [{"id": "x"}], "errors": []}' >"$t/status"
check "ceiling, overlay open" "skip: overlay" 0
big
touch "$t/status.fail"
check "ceiling, status fails" "skip: overlay" 0
big
echo "${sock/pid=42/pid=43}" >"$t/ss.later"
check "ceiling, pid changed" "skip: changed" 0

[ "$fails" = 0 ] && echo ok || exit 1
