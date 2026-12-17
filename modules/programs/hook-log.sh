# shellcheck shell=bash disable=SC2016 # jq filters are single-quoted on purpose
# hook-log (#3769): run a hook guard under a time limit, and log every block it causes.
#   hook-log <name> <closed|open> <limit-seconds> <guard>   payload on stdin, as the guard expects it
#   hook-log report [--since Nd]                            counts from the log, nothing else
# Exit 0 allows, exit 2 denies (the guard's own stderr passed through). A guard that times out or fails denies in
# closed mode and allows, with a warning, in open mode. The log holds no command text and no environment: a hash
# of the command, its program name when that is on a fixed list, and the guard's first stderr line, redacted.

log_dir="${XDG_STATE_HOME:-$HOME/.local/state}/claude-hooks"
log="$log_dir/blocks.jsonl"

redact() { # the token shapes the plan lists; a second layer, since guards keep caller text off their first line
  @sed@ -E \
    -e 's/([A-Za-z0-9_]*(TOKEN|SECRET|KEY|PASS|AUTH)[A-Za-z0-9_]*)=[^[:space:]]+/\1=[redacted]/gI' \
    -e 's/gh[pousr]_[A-Za-z0-9]+/[redacted]/g' \
    -e 's/github_pat_[A-Za-z0-9_]+/[redacted]/g' \
    -e 's/sk-[A-Za-z0-9_-]+/[redacted]/g' \
    -e 's/xox[abp]-[A-Za-z0-9-]+/[redacted]/g' \
    -e 's/[A-Za-z0-9+\/=_-]{32,}/[redacted]/g'
}

report() {
  local days=0
  case "${1-}" in
    --since) days="${2%d}" ;;
    "") ;;
    *)
      echo "usage: hook-log report [--since Nd]" >&2; return 2
      ;;
  esac
  [[ $days =~ ^[0-9]+$ ]] || {
    echo "hook-log report: --since takes a number of days, like 7d" >&2; return 2
  }
  [ -s "$log" ] || return 0
  @jq@ -rs --argjson days "$days" '
    (now - $days * 86400) as $from
    | map(select($days == 0 or ((.ts | fromdateiso8601) >= $from)))
    | (group_by([.hook, .outcome, .reason])
       | map({n: length, k: .[0]}) | sort_by(-.n)
       | map("\(.n)\t\(.k.hook)\t\(.k.outcome)\t\(.k.reason)")[]),
      "",
      "top blocked commands (sha256, program):",
      (map(select(.outcome == "deny" or .mode == "closed"))
       | group_by(.cmd_sha256) | map({n: length, s: .[0].cmd_sha256, p: .[0].program})
       | sort_by(-.n) | .[:10] | map("\(.n)\t\(.s)\t\(.p)")[])
  ' "$log"
}

append() { # hook mode outcome exit ms payload reason; a failure here never changes the decision
  local cmd program sha reason
  cmd="$(printf '%s' "$6" | @jq@ -r '
    .tool_input.command // .tool_input.code // (.tool_input.commands // [] | join("\n")) // ""
  ' 2>/dev/null)" || cmd=""
  program="${cmd#"${cmd%%[![:space:]]*}"}"
  program="${program%%[[:space:]]*}"
  program="${program##*/}"
  case "$program" in # a fixed vocabulary: a caller-chosen first word never reaches the log
    git | gh | nix | nix-store | nix-collect-garbage | nixos-rebuild | nh | just | home-manager | agenix | \
      systemctl | journalctl | loginctl | reboot | shutdown | poweroff | ssh | scp | rsync | sudo | doas | \
      rm | mv | cp | chmod | chown | ln | docker | podman | kubectl | k3d | curl | wget | bash | sh | env | \
      python3 | node | npm | cargo | make | hc | herdr | herdr-app | codex | claude | agy) ;;
    *) program="?" ;;
  esac
  # The exact command bytes: jq -j adds no newline and $(...) never sees them.
  sha="$(printf '%s' "$6" | @jq@ -j '
    .tool_input.command // .tool_input.code // (.tool_input.commands // [] | join("\n")) // ""
  ' 2>/dev/null | @coreutils@/bin/sha256sum)" && sha="${sha%% *}" || sha=""
  reason="$(printf '%s\n' "$7" | @coreutils@/bin/head -n1 | redact | @coreutils@/bin/cut -c1-160)"
  (
    umask 077
    line="$(@jq@ -nc --arg ts "$(@coreutils@/bin/date -u +%Y-%m-%dT%H:%M:%SZ)" --arg host "$(@coreutils@/bin/uname -n)" \
      --arg hook "$1" --arg mode "$2" --arg outcome "$3" --argjson exit "$4" --argjson ms "$5" \
      --arg program "$program" --arg sha "$sha" --arg reason "$reason" \
      --arg project "$(@coreutils@/bin/basename "${CLAUDE_PROJECT_DIR:-}" 2>/dev/null)" \
      '{ts: $ts, host: $host, hook: $hook, mode: $mode, outcome: $outcome, exit: $exit, ms: $ms,
        program: $program, cmd_sha256: $sha, reason: $reason, project: $project}')" \
      && @coreutils@/bin/mkdir -p "$log_dir" \
      && { [ ! -e "$log" ] || [ -f "$log" ]; } \
      && exec 9>>"$log" \
      && @coreutils@/bin/chmod 600 "$log" \
      && @flock@ -w 0.3 9 \
      && printf '%s\n' "$line" >&9
  ) 2>/dev/null || true
}

if [ "${1-}" = report ]; then
  shift
  report "$@"
  exit
fi

[ $# = 4 ] || {
  echo "usage: hook-log <name> <closed|open> <limit> <guard> | hook-log report [--since Nd]" >&2; exit 2
}
name=$1 mode=$2 limit=$3 guard=$4
case "$mode" in closed | open) ;; *)
  echo "hook-log: mode is closed or open, not $mode" >&2; exit 2
  ;;
esac
[[ $limit =~ ^[0-9]+$ ]] || {
  echo "hook-log: limit is whole seconds" >&2; exit 2
}

unrun() { # why: the guard could not be run; the mode decides, and it is logged
  append "$name" "$mode" error 1 0 "${payload-}" "guard $name $1"
  if [ "$mode" = open ]; then
    echo "guard $name $1; the command ran unchecked" >&2
    exit 0
  fi
  echo "guard $name $1; blocked" >&2
  exit 2
}
# A payload that cannot be read is a guard failure: the guard never runs on an empty one.
payload="$(cat)" || unrun "could not read the hook payload"
err_file="$(@coreutils@/bin/mktemp)" || unrun "could not run (no temp file)"
trap '@coreutils@/bin/rm -f "$err_file"' EXIT
start=$(@coreutils@/bin/date +%s%N)
rc=0
printf '%s' "$payload" | @coreutils@/bin/timeout -k 0.5 "$limit" "$guard" 2>"$err_file" || rc=$?
ms=$((($(@coreutils@/bin/date +%s%N) - start) / 1000000))
err="$(<"$err_file")"
[ -z "$err" ] || printf '%s\n' "$err" >&2

case "$rc" in
  0) exit 0 ;;
  2)
    append "$name" "$mode" deny 2 "$ms" "$payload" "$err"
    exit 2
    ;;
esac
outcome=error
[ "$rc" = 124 ] || [ "$rc" = 137 ] && outcome=timeout
if [ "$outcome" = timeout ]; then what="timed out"; else what="failed (exit $rc)"; fi
append "$name" "$mode" "$outcome" "$rc" "$ms" "$payload" "guard $name $what"
if [ "$mode" = open ]; then
  echo "guard $name $what; the command ran unchecked" >&2
  exit 0
fi
echo "guard $name $what; blocked" >&2
exit 2
