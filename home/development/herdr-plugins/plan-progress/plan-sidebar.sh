#!/usr/bin/env bash
# The sidebar reporter (#3634): one per herdr server. It gives each agent pane a `plan` metadata token with its task's
# stage, or steps done of total and the next step, and clears it for a pane with no task.
#   --start  detach the loop (herdr waits for a plugin command's stdout and stderr to close)
#   --loop   take the server's lock, then report every 10 s until the server is gone
#   --once   one pass, no lock (tests)
export PATH=@path@:$PATH
set -uo pipefail

source_id=plugin:nixos.plan-progress
state=${HERDR_PLUGIN_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/herdr-plan-sidebar}
sock_hash=$(printf %s "${HERDR_SOCKET_PATH:-}" | sha256sum | cut -c1-12)
map_dir=${XDG_STATE_HOME:-$HOME/.local/state}/herdr-plan-task/$sock_hash
mkdir -p "$state"

# Prints the token text for task <n> in worktree <root>, or nothing.
date="[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]"

task_text() {
  local root=$1 n=$2 plan spec intent st json n_done total k words
  plan=$(find "$root/plan" -maxdepth 1 -name "$date-$n-*.md" 2>/dev/null | sort | tail -n 1)
  spec=$(find "$root/spec" -maxdepth 1 -name "$date-$n-*.md" 2>/dev/null | sort | tail -n 1)
  intent=$(find "$root/intent" -maxdepth 1 -name "$date-$n-*.md" 2>/dev/null | sort | tail -n 1)
  status_of() { sed -n '2,10{s/^status: *//p}' "$1" | head -n 1; }
  if [ -n "$plan" ]; then
    st=$(status_of "$plan")
    if [ "$st" != approved ]; then
      echo "#$n plan ${st:-draft}"
      return
    fi
    json=$(cd "$root" && plan-status "$plan" 2>/dev/null) || return
    read -r n_done total k words < <(jq -r '
      [.steps[] | select(.state == "done")] as $d | (.steps | length) as $t |
      ([.steps[] | select(.state != "done")][0]) as $nx |
      "\($d | length) \($t) \($nx.n // "") \($nx.text // "" | gsub("[`*]"; "") | split(" ")[0:4] | join(" "))"' <<<"$json")
    if [ "$total" -gt 0 ] && [ "$n_done" = "$total" ]; then
      echo "#$n plan $n_done/$total ✓"
    else
      echo "#$n plan $n_done/$total · next: $k $words"
    fi
  elif [ -n "$spec" ]; then
    echo "#$n spec $(status_of "$spec")"
  elif [ -n "$intent" ]; then
    echo "#$n intent $(status_of "$intent")"
  fi
}

# Sets t_root and t_n for a pane: the hook map if under 12 h old, else the pane's cwd git root and branch number.
resolve() {
  local pane=$1 cwd=$2 f="$map_dir/$1" br
  t_root="" t_n=""
  if [ -f "$f" ] && [ -n "$(find "$f" -mmin -720 2>/dev/null)" ]; then
    IFS=$'\t' read -r t_root t_n <"$f"
    [ -d "$t_root" ] && [[ $t_n =~ ^[0-9]+$ ]] && return
    t_root="" t_n=""
  fi
  [ -n "$cwd" ] || return 0
  t_root=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null) || {
    t_root=""; return 0
  }
  br=$(git -C "$t_root" branch --show-current 2>/dev/null)
  t_n=$(grep -o '[0-9]\+' <<<"$br" | head -n 1)
  [ -n "$t_n" ] || t_root=""
}

declare -A last_text=() cache_key=() cache_text=()

# One pass over the agent panes. Fails when the server is gone.
pass() {
  local panes pane cwd text key
  panes=$(herdr pane list 2>/dev/null) || return 1
  while IFS=$'\t' read -r pane cwd; do
    [ -n "$pane" ] || continue
    resolve "$pane" "$cwd"
    text=""
    if [ -n "$t_root" ]; then
      key="$t_root $t_n $(find "$t_root"/intent "$t_root"/spec "$t_root"/plan -maxdepth 1 -name "$date-$t_n-*.md" -printf '%i:%T@ ' 2>/dev/null)"
      if [ "${cache_key[$pane]:-}" != "$key" ]; then
        cache_key[$pane]=$key
        cache_text[$pane]=$(task_text "$t_root" "$t_n" | tr -d '[:cntrl:]' | cut -c1-80)
      fi
      text=${cache_text[$pane]}
    fi
    if [ "${last_text[$pane]-unset}" != "$text" ]; then
      herdr pane report-metadata --source "$source_id" --token "plan=$text" "$pane" >/dev/null 2>&1 \
        && last_text[$pane]=$text
    fi
  done < <(jq -r '.result.panes[]? | select((.agent // "") != "" or (.agent_status // "unknown") != "unknown")
    | [.pane_id, (.foreground_cwd // .cwd // "")] | @tsv' <<<"$panes")
}

case ${1:-} in
  --start)
    setsid -f "$BASH" "${BASH_SOURCE[0]}" --loop </dev/null >>"$state/sidebar.log" 2>&1
    ;;
  --once) pass ;;
  --loop)
    # The hook ships with the visibility option (p620, razer); without it this is a no-op (p510).
    PATH=$PATH:/etc/profiles/per-user/${USER:-$(id -un)}/bin:$HOME/.nix-profile/bin command -v herdr-plan-task >/dev/null \
      || exit 0
    root=${HERDR_PLUGIN_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
    lock=$state/sidebar-$sock_hash.lock pidf=$state/sidebar-$sock_hash.pid
    exec 9>"$lock"
    if ! flock -n 9; then
      read -r holder holder_root <"$pidf" 2>/dev/null || holder=""
      # Only the currently linked plugin root (the newest switch) takes over, and only from a live reporter.
      current=$(readlink -f "${XDG_CONFIG_HOME:-$HOME/.config}/herdr/plugins/nixos.plan-progress" 2>/dev/null)
      [ -n "$holder" ] && [ -n "$current" ] && [ "$root" = "$current" ] && [ "${holder_root:-}" != "$current" ] || exit 0
      grep -qa plan-sidebar.sh "/proc/$holder/cmdline" 2>/dev/null && kill -TERM "$holder" 2>/dev/null
      flock -w 10 9 || exit 0
    fi
    printf '%s %s\n' "$$" "$root" >"$pidf"
    while pass; do sleep 10 9>&-; done
    ;;
  *) exit 2 ;;
esac
