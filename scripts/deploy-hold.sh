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
# lock (#3516).
# - Each run names its own unit, so flock alone decides who holds the lock; a
#   run can never mistake another run's hold for its own.
# - COMMAND runs in its own systemd scope (a cgroup), so everything it starts is
#   tracked, however deep and however late. A supervisor touches the beat while
#   that scope is active; it follows the scope, not this script, so killing only
#   this script leaves the lock held for as long as the deploy still runs.
# - If the hold ends while COMMAND runs, the whole scope is stopped rather than
#   left switching unguarded.
# - On exit and on INT, TERM and HUP the scope is stopped, and the hold is
#   released only once nothing in it is left.
# - Refused while HOST's runner drain journal or closed marker exists (nixarchy#1967).
set -euo pipefail

host=${1:?usage: deploy-hold.sh HOST -- COMMAND...}
shift
[ "${1:-}" = -- ] && shift
[ $# -gt 0 ] || {
  echo "deploy-hold: no command" >&2
  exit 2
}

# DEPLOY_HOLD_LOCK and DEPLOY_HOLD_TTL exist for the tests only.
lock=${DEPLOY_HOLD_LOCK:-/run/lock/nixos-deploy.lock}
ttl=${DEPLOY_HOLD_TTL:-300}
tick=$((ttl / 20 > 0 ? ttl / 20 : 1))
unit=deploy-hold-$(date +%s)-$$-$RANDOM
beat=$(dirname "$lock")/$unit.beat
qb=$(printf %q "$beat")
scope=$unit-cmd.scope
lost=$(mktemp -u)
user=(--user)
[ "$EUID" = 0 ] && user=()
bin=/run/current-system/sw/bin # a transient unit's PATH does not have sleep in it

on_host() {
  if [ "$(hostname)" = "$host" ]; then
    bash -c "$1"
  else
    timeout 30 ssh -o BatchMode=yes -o ConnectTimeout=10 "$host" "bash -c $(printf '%q' "$1")"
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

# The hold itself, run on HOST under flock: exits once BEAT is gone or has not
# changed for TTL seconds. Counting unchanged ticks, rather than comparing
# timestamps, keeps a clock step on HOST from ending a healthy hold.
# shellcheck disable=SC2329 # run on HOST through declare -f
hold_loop() {
  local beat=$1 ttl=$2 tick=$3 seen now missed=0
  touch "$beat"
  # shellcheck disable=SC2064 # the path is fixed now, on purpose
  trap "rm -f $(printf %q "$beat")" EXIT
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

# Active, starting or still stopping: anything but gone.
scope_running() {
  case $(systemctl "${user[@]}" show -P ActiveState "$scope" 2>/dev/null) in
    active | activating | deactivating | reloading | refreshing) return 0 ;;
    *) return 1 ;;
  esac
}

holder=$(printf '%q ' "$bin/bash" -c "$(declare -f hold_loop); hold_loop $qb $ttl $tick")
on_host "sudo systemd-run --quiet --unit=$unit --collect --expand-environment=no -p Type=exec -p RuntimeMaxSec=12h -p Environment=PATH=$bin $bin/flock -n $(printf %q "$lock") $holder" || {
  echo "deploy-hold: could not start a hold on $host" >&2
  exit 1
}
# flock -n exits at once when another holder has the lock, and --collect then
# removes the unit, so a unit of OUR name still running a moment later holds it.
sleep 2
if ! holding; then
  echo "deploy-hold: $host's deploy lock is held by its guarded upgrade or another deploy." >&2
  echo "  see: ssh $host systemctl list-units 'deploy-hold-*' nixos-upgrade.service" >&2
  echo "  a hold whose deploy has gone ends by itself within $(((ttl + 59) / 60)) minutes." >&2
  exit 1
fi

super=
# shellcheck disable=SC2329 # called from the traps below
release() {
  trap - EXIT INT TERM HUP
  if [ -n "$super" ]; then
    kill "$super" 2>/dev/null || true
    wait "$super" 2>/dev/null || true
  fi
  # Stop the scope until nothing of the deploy is left: a command whose scope was
  # still being registered is a direct child of this script until it is. Zombies
  # (children already gone) are not counted. pgrep writes to a file: inside $( )
  # it would count that subshell as a child.
  local waited=0
  while
    pgrep -P $$ -r R,S,D,T >"$lost.kids" || true
    scope_running || [ -s "$lost.kids" ]
  do
    if [ "$waited" -ge 120 ]; then
      echo "deploy-hold: the deploy on $host did not stop; its hold ends within $(((ttl + 59) / 60)) minutes" >&2
      rm -f "$lost" "$lost.kids"
      return
    fi
    systemctl "${user[@]}" stop "$scope" 2>/dev/null || true
    hold_state || true
    sleep 1
    waited=$((waited + 1))
  done
  rm -f "$lost" "$lost.kids"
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

# The supervisor keeps the beat fresh while the deploy's scope runs. A background
# subshell does not inherit the EXIT trap, so it never runs release.
(
  for _ in $(seq 10); do
    scope_running && break
    sleep 1
  done
  while scope_running; do
    sleep "$tick"
    state=0
    hold_state || state=$?
    # Only a hold that is definitely gone stops the deploy: a switch often restarts
    # the network, and an unreachable host says nothing about the lock.
    if [ "$state" = 1 ]; then
      echo "deploy-hold: the hold on $host ended while the deploy was running; stopping it" >&2
      touch "$lost"
      systemctl "${user[@]}" stop "$scope" 2>/dev/null || true
      exit 0
    fi
  done
) &
super=$!

# In the background, then wait: bash runs the INT/TERM/HUP trap only between
# commands, and `wait` returns on a signal where a foreground command would not.
systemd-run "${user[@]}" --scope --quiet --expand-environment=no --unit="${scope%.scope}" -- "$@" &
rc=0
wait $! || rc=$?
[ -e "$lost" ] && exit 1
exit "$rc"
