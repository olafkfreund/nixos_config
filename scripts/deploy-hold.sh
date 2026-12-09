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
user=(--user)
[ "$EUID" = 0 ] && user=()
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

# The deploy's scope: 0 running, 1 gone, 2 cannot tell. Gone needs a successful
# query, and a failed scope counts as gone only once its cgroup has no process
# left (systemd can leave one behind after its stop timeout).
# shellcheck disable=SC2329 # used by the supervisor, through declare -f
scope_state() {
  local out s cg ev
  out=$(systemctl "${user[@]}" show -p ActiveState -p ControlGroup "$scope" 2>/dev/null) || return 2
  s=$(sed -n 's/^ActiveState=//p' <<<"$out")
  cg=$(sed -n 's/^ControlGroup=//p' <<<"$out")
  case $s in
    active | activating | deactivating | reloading | refreshing) return 0 ;;
    inactive | failed)
      # cgroup.events covers child cgroups too; a cgroup that no longer exists is empty.
      [ -n "$cg" ] && [ -e "/sys/fs/cgroup$cg" ] || return 1
      ev=$(cat "/sys/fs/cgroup$cg/cgroup.events" 2>/dev/null) || return 2
      case $ev in
        *"populated 0"*) return 1 ;;
        *"populated 1"*) return 0 ;;
        *) return 2 ;;
      esac
      ;;
    *) return 2 ;;
  esac
}

# SIGKILL every process in the scope, through systemd and through its cgroup.
# shellcheck disable=SC2329 # used by the supervisor, through declare -f
scope_kill() {
  local cg p f
  systemctl "${user[@]}" kill --signal=SIGKILL "$scope" 2>/dev/null || true
  cg=$(systemctl "${user[@]}" show -P ControlGroup "$scope" 2>/dev/null) || return 0
  [ -n "$cg" ] || return 0
  # shellcheck disable=SC2044 # cgroup paths have no newlines
  for f in $(find "/sys/fs/cgroup$cg" -name cgroup.procs 2>/dev/null); do
    while read -r p; do kill -9 "$p" 2>/dev/null || true; done <"$f"
  done
}

# The supervisor owns the hold from before the command's scope exists until that
# scope is empty. It runs as its own transient unit, so neither the end of this
# script nor of its cgroup (a closed pane) takes it away. It:
# - refreshes the beat every tick, and opens the command's gate only right after
#   a refresh succeeded, once the scope is registered;
# - stops the scope when asked ($work/stop), when the hold is gone, when no
#   refresh succeeded for TTL/2, or at DEADLINE (10 minutes before the hold's
#   12 h cap, counted from before the hold started), escalating to SIGKILL after
#   two ticks, until the scope is confirmed empty;
# - then releases the hold and writes $work/done.
# A scope that never registers ends it once the wrapper cancels ($work/cancel).
# shellcheck disable=SC2329,SC2154 # run as its own unit through declare -f; its unit sets deadline and wrapper
supervise() {
  local ok=$SECONDS last=-1 st hs seen=0 opened=0 stopping=0 since=0 up
  stop_scope() {
    [ "$stopping" = 1 ] && return
    [ -n "$1" ] && echo "deploy-hold: $1" >"$work/lost"
    stopping=1
    since=$SECONDS
    touch "$work/cancel" # a command still at its gate never starts
    systemctl "${user[@]}" stop --no-block "$scope" 2>/dev/null || true
  }
  while :; do
    st=0
    scope_state || st=$?
    [ "$st" = 0 ] && seen=1
    # A wrapper gone before its scope registered never opens it: its gate refuses.
    [ "$seen" = 0 ] && ! kill -0 "$wrapper" 2>/dev/null && touch "$work/cancel"
    if [ "$st" = 1 ] && { [ "$seen" = 1 ] || [ -e "$work/cancel" ]; }; then
      break
    fi
    [ -e "$work/stop" ] && stop_scope ""
    read -r up _ </proc/uptime
    [ "${up%.*}" -ge "$deadline" ] \
      && stop_scope "the deploy on $host reached the hold's time limit; stopping it"
    if [ "$stopping" = 1 ] && [ "$st" != 1 ]; then
      if [ $((SECONDS - since)) -ge $((2 * tick)) ]; then
        scope_kill
      else
        systemctl "${user[@]}" stop --no-block "$scope" 2>/dev/null || true
      fi
    fi
    if [ "$last" = -1 ] || [ $((SECONDS - last)) -ge "$tick" ]; then
      last=$SECONDS
      hs=0
      hold_state || hs=$?
      if [ "$hs" = 0 ]; then
        ok=$SECONDS
        if [ "$seen" = 1 ] && [ "$opened" = 0 ] && [ "$stopping" = 0 ]; then
          touch "$work/go"
          opened=1
        fi
      elif [ "$hs" = 1 ]; then
        stop_scope "the hold on $host ended while the deploy was running; stopping it"
      elif [ $((SECONDS - ok)) -ge $((ttl / 2)) ]; then
        stop_scope "could not refresh the hold on $host for $((SECONDS - ok)) s; stopping the deploy before the hold ends"
      fi
    fi
    sleep 1
  done
  # A hold that has already ended needs no release.
  on_host "sudo systemctl stop $unit 2>/dev/null || ! systemctl is-active --quiet $unit" \
    || echo "deploy-hold: could not release $unit on $host; run: ssh $host sudo systemctl stop $unit" >"$work/warn"
  touch "$work/done"
  kill -0 "$wrapper" 2>/dev/null || rm -rf "$work"
}
read -r born _ </proc/uptime # monotonic; the hold's 12 h cap starts after this
born=${born%.*}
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

work=$(mktemp -d) # private: the go, cancel, stop, lost, warn and done markers live here
super="" lost=0
# shellcheck disable=SC2329 # called from the traps below
release() {
  trap - EXIT INT TERM HUP
  touch "$work/cancel" "$work/stop" # a command at its gate never starts; a running one stops
  if [ -n "$super" ]; then
    # The supervisor keeps the hold until the scope is empty, then releases it.
    # No time limit: it escalates to SIGKILL; a second interrupt ends this script,
    # and the supervisor carries on without it.
    local said=$SECONDS
    while [ ! -e "$work/done" ] && systemctl "${user[@]}" is-active --quiet "$super"; do
      if [ $((SECONDS - said)) -ge 30 ]; then
        echo "deploy-hold: waiting for the deploy on $host to stop" >&2
        said=$SECONDS
      fi
      sleep 1
    done
    if [ ! -e "$work/done" ]; then
      echo "deploy-hold: the supervisor $super ended early; check $scope and $unit on $host" >&2
    fi
  else
    on_host "sudo systemctl stop $unit 2>/dev/null || ! systemctl is-active --quiet $unit" \
      || echo "deploy-hold: could not release $unit on $host; run: ssh $host sudo systemctl stop $unit" >&2
  fi
  if [ -s "$work/lost" ]; then
    cat "$work/lost" >&2
    lost=1
  fi
  [ -s "$work/warn" ] && cat "$work/warn" >&2
  rm -rf "$work"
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

# The supervisor (see supervise) takes over the hold before COMMAND's scope
# exists. Its unit gets this script's PATH and ssh agent, which a remote host needs.
super=$unit-super
# shellcheck disable=SC2016 # expanded by the supervisor's own bash
sup="$(declare -f on_host hold_state scope_state scope_kill supervise)"'
host=$1 unit=$2 qb=$3 tick=$4 ttl=$5 scope=$6 work=$7 deadline=$8 wrapper=$9; user=(${10})
supervise'
if ! systemd-run "${user[@]}" --quiet --collect --expand-environment=no -p Type=exec \
  --unit="$super" --setenv=PATH="$PATH" ${SSH_AUTH_SOCK:+--setenv=SSH_AUTH_SOCK="$SSH_AUTH_SOCK"} \
  -- bash -c "$sup" supervise "$host" "$unit" "$qb" "$tick" "$ttl" "$scope" "$work" \
  $((born + 43200 - 600)) $$ "${user[*]}"; then
  super=
  echo "deploy-hold: could not start the supervisor" >&2
  exit 1
fi

# COMMAND starts in its own scope, behind a gate that the supervisor opens; it
# never starts once cancelled or once this script is gone. In the background,
# then wait: bash runs the INT/TERM/HUP trap only between commands, and `wait`
# returns on a signal where a foreground command would not.
# shellcheck disable=SC2016 # expanded by the gate's own bash
gate='g=$1 c=$2 w=$3; shift 3
while :; do
  if [ -e "$c" ] || ! kill -0 "$w" 2>/dev/null; then exit 125; fi
  [ -e "$g" ] && break
  sleep 0.2
done
exec "$@"'
systemd-run "${user[@]}" --scope --quiet --collect --expand-environment=no --unit="${scope%.scope}" \
  -- bash -c "$gate" gate "$work/go" "$work/cancel" $$ "$@" &
cmd=$!
while kill -0 "$cmd" 2>/dev/null; do
  if [ ! -e "$work/done" ] && ! systemctl "${user[@]}" is-active --quiet "$super"; then
    echo "deploy-hold: the supervisor $super ended; stopping the deploy on $host" >"$work/lost"
    touch "$work/cancel"
    systemctl "${user[@]}" stop "$scope" 2>/dev/null || scope_kill
    super=""
    break
  fi
  sleep 1
done
rc=0
wait "$cmd" || rc=$?
# COMMAND has ended (or never registered): release stops what it left behind.
release
[ "$lost" = 1 ] && exit 1
exit "$rc"
