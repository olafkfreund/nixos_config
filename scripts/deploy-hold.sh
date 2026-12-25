#!/usr/bin/env bash
# deploy-hold.sh HOST -- COMMAND...
#
# Run a manual deploy while holding HOST's deploy lock, the same lock the guarded
# upgrade (scripts/guarded_upgrade.py) takes, so the two can never switch HOST at
# once (nixarchy#1946). The lock lives on the TARGET: a remote deploy runs on
# another machine and is invisible to the target until it activates, so only a
# lock on the target can exclude it.
#
# The hold is a transient unit on HOST running `flock -n LOCK` around a heartbeat
# loop (hold_loop): it keeps the lock while its beat file keeps being touched, and
# lets go once the beat stops for the TTL, so a deploy that died cannot keep the
# lock (#3516). COMMAND runs as a child of this script, which touches the beat
# while it waits; if the hold ends, or cannot be refreshed for TTL/2, COMMAND and
# everything under it are stopped. Each run names its own unit, so flock alone
# decides who holds the lock. Refused while HOST's runner drain journal or
# closed marker exists (nixarchy#1967).
#
# #3767: the hold writes <unit>.who (user, agent, label, since; no arguments)
# next to its beat, so a refused run can say who holds the lock. A run nested in
# a live hold on the same host (DEPLOY_HOLD_UNIT/DEPLOY_HOLD_HOST, set for the
# child) runs at once instead of refusing itself. Start and end are posted to
# the bus with agent-bus-post, best-effort. DEPLOY_HOLD_LABEL names the run.
set -euo pipefail

host=${1:?usage: deploy-hold.sh HOST -- COMMAND...}
shift
[ "${1:-}" = -- ] && shift
[ $# -gt 0 ] || {
  echo "deploy-hold: no command" >&2
  exit 2
}

# shellcheck source=scripts/nix-token-env.sh
. "$(dirname "${BASH_SOURCE[0]}")/nix-token-env.sh"

# DEPLOY_HOLD_LOCK and DEPLOY_HOLD_TTL exist for the tests only.
lock=${DEPLOY_HOLD_LOCK:-/run/lock/nixos-deploy.lock}
ttl=${DEPLOY_HOLD_TTL:-300}
tick=$((ttl / 20 > 0 ? ttl / 20 : 1))
unit=deploy-hold-$(date +%s)-$$-$RANDOM
lockdir=$(dirname "$lock")
beat=$lockdir/$unit.beat
qb=$(printf %q "$beat")
safe() { printf %s "$1" | tr -cd 'A-Za-z0-9._@:-' | cut -c1-64; }
label=$(safe "${DEPLOY_HOLD_LABEL:-$(basename "$1")}")
agent=$(safe "${AGENT_BUS_NAME:-${USER:-unknown}@$(hostname)}")
bin=/run/current-system/sw/bin # a transient unit's PATH does not have sleep in it
on_host() {
  if [ "$(hostname)" = "$host" ]; then
    bash -c "$1"
  else
    timeout $((2 * tick)) ssh -o BatchMode=yes -o ConnectTimeout=10 "$host" "bash -c $(printf '%q' "$1")"
  fi
}
# Refresh the beat, then report: 0 holding, 1 gone (no beat, failed touch or
# inactive unit), 2 cannot tell (host unreachable or too slow).
hold_state() {
  local rc=0
  on_host "sudo touch -c $qb && test -e $qb || exit 3; systemctl is-active --quiet $unit" || rc=$?
  case $rc in
    0) return 0 ;;
    3 | 4) return 1 ;;
    *) return 2 ;;
  esac
}
holding() { hold_state; }

# Already inside a live hold on this host: run COMMAND under it. A unit name
# that is not ours in shape, or a hold that is gone, falls through and refuses.
if [ -n "${DEPLOY_HOLD_UNIT:-}" ] && [ "${DEPLOY_HOLD_HOST:-}" = "$host" ] \
  && [[ $DEPLOY_HOLD_UNIT =~ ^deploy-hold-[0-9]+-[0-9]+-[0-9]+$ ]]; then
  mine=$unit
  unit=$DEPLOY_HOLD_UNIT qb=$(printf %q "$lockdir/$DEPLOY_HOLD_UNIT.beat")
  if hold_state; then
    exec "$@"
  fi
  unit=$mine qb=$(printf %q "$beat")
fi

# Best-effort: never fails the run and never waits on it.
bus_post() {
  command -v agent-bus-post >/dev/null 2>&1 || return 0
  { timeout 5 agent-bus-post "#agents" "$1" >/dev/null 2>&1 \
    || echo "deploy-hold: bus post failed" >&2; } &
}

# The hold itself, run on HOST under flock: exits once BEAT is gone or has not
# changed for TTL seconds. Counting unchanged ticks, rather than comparing
# timestamps, keeps a clock step on HOST from ending a healthy hold.
# shellcheck disable=SC2329 # run on HOST through declare -f
hold_loop() {
  local beat=$1 ttl=$2 tick=$3 who=$4 seen now missed=0
  touch "$beat"
  # The holder's metadata lives and dies with the hold, so no kill of the caller
  # can leave it behind (#3767). Mode 0644: it names a label, never arguments.
  (umask 022 && printf 'user=%s\nagent=%s\nlabel=%s\nsince=%s\n' "$5" "$6" "$7" "$(date -Is)" >"$who")
  # shellcheck disable=SC2064 # the paths are fixed now, on purpose
  trap "rm -f $(printf %q "$beat") $(printf %q "$who")" EXIT
  trap 'exit 0' TERM
  seen=$(stat -c %y "$beat")
  while sleep "$tick"; do
    now=$(stat -c %y "$beat" 2>/dev/null) || exit 0
    if [ "$now" = "$seen" ]; then
      missed=$((missed + 1))
    else
      missed=0
      seen=$now
    fi
    [ $((missed * tick)) -lt "$ttl" ] || exit 0
  done
}

qw=$(printf %q "$lockdir/$unit.who")
holder=$(printf '%q ' "$bin/bash" -c "$(declare -f hold_loop); hold_loop $qb $ttl $tick $qw $(printf '%q ' "$(safe "${USER:-unknown}")" "$agent" "$label")")
on_host "sudo systemd-run --quiet --unit=$unit --collect --expand-environment=no -p Type=exec -p RuntimeMaxSec=12h -p Environment=PATH=$bin $bin/flock -n $(printf %q "$lock") $holder" || {
  echo "deploy-hold: could not start a hold on $host" >&2
  exit 1
}
# flock -n exits at once when another holder has the lock, and --collect then
# removes the unit, so a unit of OUR name still running a moment later holds it.
sleep 2
if ! holding; then
  echo "deploy-hold: $host's deploy lock is held by its guarded upgrade or another deploy." >&2
  # The .who of a hold whose unit still runs; none means a holder that writes none.
  who=$(on_host "for f in $(printf %q "$lockdir")/deploy-hold-*.who; do [ -e \"\$f\" ] || continue; systemctl is-active --quiet \"\$(basename \"\$f\" .who)\" && tr '\\n' ' ' <\"\$f\" && echo; done" 2>/dev/null || true)
  if [ -n "$who" ]; then
    printf '  held by: %s\n' "$who" >&2
  else
    echo "  held without a holder file (guarded upgrade or agent-deploy)" >&2
  fi
  echo "  see: ssh $host systemctl list-units 'deploy-hold-*' nixos-upgrade.service" >&2
  echo "  a hold whose deploy has gone ends by itself within $(((ttl + 59) / 60)) minutes." >&2
  exit 1
fi

child=
# COMMAND and every process under it, deepest first: the razer recipe's direct
# child runs nixos-rebuild in the foreground, so signalling the child alone is not enough.
tree() {
  local p
  for p in $(pgrep -P "$1"); do tree "$p"; done
  echo "$1"
}
# Seconds since boot: unlike $SECONDS, a wall-clock step cannot move it.
now() {
  local t
  read -r t _ </proc/uptime
  echo "${t%.*}"
}
# TERM the whole tree, wait up to 30 s for every process in it (one may clean
# up on TERM after its parent has gone), then KILL what is left.
stop_child() {
  [ -n "$child" ] && kill -0 "$child" 2>/dev/null || return 0
  local pids left end
  pids=$(tree "$child")
  # shellcheck disable=SC2086 # one PID per word
  kill $pids 2>/dev/null || true
  end=$(($(now) + 30))
  while left=$(for p in $pids; do if kill -0 "$p" 2>/dev/null; then echo "$p"; fi; done) && [ -n "$left" ]; do
    if [ "$(now)" -ge "$end" ]; then
      # shellcheck disable=SC2086 # one PID per word
      kill -9 $left 2>/dev/null || true
      break
    fi
    sleep 1
  done
  wait "$child" 2>/dev/null || true
}
# shellcheck disable=SC2329 # called from the traps below
release() {
  trap - EXIT INT TERM HUP
  stop_child
  # A hold that has already ended needs no release.
  on_host "sudo systemctl stop $unit 2>/dev/null || ! systemctl is-active --quiet $unit" \
    || echo "deploy-hold: could not release $unit on $host; run: ssh $host sudo systemctl stop $unit" >&2
}
trap release EXIT
trap 'release; exit 130' INT TERM HUP
# Checked while holding the lock, so no drain can start afterwards. A check that
# fails refuses too.
for left in /var/lib/guarded-upgrade/{drain,runners-closed}; do
  if ! on_host "sudo test ! -e $left"; then
    echo "deploy-hold: $host has an unfinished runner drain, $left (or it could not be checked)." >&2
    echo "  its guarded upgrade recovers it: ssh $host sudo systemctl start nixos-upgrade.service" >&2
    echo "  if that keeps failing, journalctl -u nixos-upgrade.service names the runner. On $host, and only" >&2
    echo "  if /var/lib/guarded-upgrade/transaction does not exist (otherwise a switch is unfinished):" >&2
    echo "    1. remove a /var/lib/github-runner/<name>/drain that is a file or symlink," >&2
    echo "       or only the request file inside it when it is a directory;" >&2
    echo "    2. sudo rm -f /var/lib/guarded-upgrade/drain /var/lib/guarded-upgrade/runners-closed" >&2
    echo "    3. sudo systemctl start github-runner-nixarchy{,-2,-3,-4}.service" >&2
    exit 1
  fi
done

# The drain checks may have taken a while: start only on a hold that is still ours.
if ! hold_state; then
  echo "deploy-hold: the hold on $host was lost before the deploy started" >&2
  exit 1
fi

# The runner is COMMAND's parent and keeps the beat while COMMAND runs, so a
# wrapper killed on its own (SIGKILL to this PID) leaves the lease held until
# COMMAND ends, and the runner then releases it (#3768). Started before COMMAND,
# it never has to judge another process by PID. It runs COMMAND in the
# background so the beat can be touched meanwhile; the 1 s waits let a TERM trap
# run at once. Bash gives a background job /dev/null as stdin, so COMMAND gets
# ours on fd 3 (#3767). A background function starts with the traps reset.
run_held() {
  local child ok last state rc=0
  # The runner alone posts the end, stopped or not, so one run posts one end.
  # INT and HUP reach it too when its group is signalled.
  trap 'stop_child; bus_post "end: $label on $host, stopped"; exit 143' INT TERM HUP
  "$@" <&3 &
  child=$!
  ok=$(now) last=$ok
  while kill -0 "$child" 2>/dev/null; do
    sleep 1 &
    wait $! || true
    [ $(($(now) - last)) -ge "$tick" ] || continue
    last=$(now)
    state=0
    hold_state || state=$?
    if [ "$state" = 0 ]; then
      ok=$(now)
    elif ! kill -0 "$child" 2>/dev/null; then
      break # it finished under the lock: report its own status
    elif [ "$state" = 1 ] || [ $(($(now) - ok)) -ge $((ttl / 2)) ]; then
      echo "deploy-hold: the hold on $host ended or could not be refreshed; stopping the deploy" >&2
      stop_child
      bus_post "end: $label on $host, stopped"
      exit 1
    fi
  done
  wait "$child" || rc=$?
  child=
  on_host "sudo systemctl stop $unit 2>/dev/null || ! systemctl is-active --quiet $unit" \
    || echo "deploy-hold: could not release $unit on $host; run: ssh $host sudo systemctl stop $unit" >&2
  bus_post "end: $label on $host, exit $rc"
  exit "$rc"
}

bus_post "start: $label on $host"
export DEPLOY_HOLD_UNIT=$unit DEPLOY_HOLD_HOST=$host
exec 3<&0
run_held "$@" &
child=$!
rc=0
wait "$child" || rc=$?
child=
exit "$rc"
