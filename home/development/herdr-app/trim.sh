# shellcheck shell=bash
# herdr-app-trim: restart the owner's herdr-app window when it has grown or broken (#3606).
# Stopgap until upstream fixes the timer leak. Every check that fails logs one "skip:" line and exits 0.
dry=0
[ "${1:-}" = "--dry-run" ] && dry=1
home=${TRIM_HOME:-$HOME/.config/herdr-app}
idle_dir=${TRIM_IDLE_DIR:-/run/guarded-upgrade-idle}
proc=${TRIM_PROC:-/proc}
max_mb=${TRIM_MAX_MB:-400}
ceiling_mb=${TRIM_CEILING_MB:-800}
uid=${TRIM_UID:-$(id -u)}

app() { HERDR_APP_HOME="$home" timeout 5 herdr-app "$@"; }

listener() {
  local pids
  # A failed query (or no match) is never "one window", even with partial output.
  pids=$(ss -xlpH src "$home/herdr-app.sock" 2>/dev/null | grep -oE 'pid=[0-9]+' | cut -d= -f2 | sort -u) || return 1
  [ "$(printf '%s\n' "$pids" | grep -c .)" = 1 ] && printf '%s\n' "$pids"
}

idle() {
  local f=$idle_dir/$uid sid now
  # Trusted only when the session's own user wrote it: the folder is sticky and writable by all (as guarded_upgrade.py).
  [ -f "$f" ] && [ "$(stat -c %u "$f" 2>/dev/null)" = "$uid" ] || {
    why="no report"; return 1
  }
  sid=$(loginctl show-user "$uid" -p Display --value 2>/dev/null)
  now=$(date +%s)
  jq -e --arg sid "$sid" --argjson now "$now" \
    '.status == "idle" and ($now - .at) >= 0 and ($now - .at) <= 120 and .session == .reported_session and .session == $sid and $sid != ""' \
    "$f" >/dev/null 2>&1 || {
      why="report stale, not idle or another session"; return 1
    }
}

restart() {
  if [ "$dry" = 1 ]; then echo "would restart: $1"; else
    echo "restart: $1"
    app "do" app.restart >/dev/null
  fi
}

pid=$(listener) || {
  echo "skip: no single herdr-app window"; exit 0
}
status=$(app status 2>/dev/null) || status=""

# A window at the host task limit is already failing in every mod: restart it at once.
if [ -n "$status" ] && printf '%s' "$status" \
  | jq -e '[.errors[]? | strings | select(test("outstanding host task limit"))] | length > 0' >/dev/null 2>&1; then
  [ "$(listener)" = "$pid" ] || {
    echo "skip: changed before restart"; exit 0
  }
  restart "host task limit pid $pid"
  exit 0
fi

rss=$(awk '/^VmRSS:/ {print int($2 / 1024)}' "$proc/$pid/status" 2>/dev/null || true)
[ -n "$rss" ] && [ "$rss" -gt "$max_mb" ] || {
  echo "skip: rss ${rss:-unknown} MB"; exit 0
}
# Above the ceiling the window does not wait for the owner to go idle; the overlay and pid guards still apply (#3739).
if [ "$rss" -gt "$ceiling_mb" ]; then
  if [ -z "$status" ] || ! printf '%s' "$status" | jq -e '.overlays == []' >/dev/null 2>&1; then
    echo "skip: overlay open or status unknown"
    exit 0
  fi
  [ "$(listener)" = "$pid" ] || {
    echo "skip: changed before restart"; exit 0
  }
  restart "ceiling rss $rss MB pid $pid"
  exit 0
fi
why=""
idle || {
  echo "skip: not idle ($why)"; exit 0
}
if [ -z "$status" ] || ! printf '%s' "$status" | jq -e '.overlays == []' >/dev/null 2>&1; then
  echo "skip: overlay open or status unknown"
  exit 0
fi
if [ "$(listener)" != "$pid" ] || ! idle; then
  echo "skip: changed before restart"
  exit 0
fi
restart "rss $rss MB pid $pid"
