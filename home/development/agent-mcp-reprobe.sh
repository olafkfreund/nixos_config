#!/usr/bin/env bash
# Re-probes agent-mcp backends after a CLI version change, and daily (agent-mcp #124).
#   check  print "start" when a backend CLI changed since the last run, else "skip"
#   queue  the activation's start: no wait, never fails
#   run    the unit: agy-guard-probe when its marker is stale, then
#          `agent-mcp doctor --probe-if-changed` per backend; one issue per failure, closed on a pass
# Settings (from the unit): REPROBE_HOST, REPROBE_GH, REPROBE_REPO, REPROBE_BUS (a command that posts one
# line, or empty), REPROBE_BACKENDS, REPROBE_AGY (1 when agy is enabled in agent-mcp).
set -uo pipefail

state="${XDG_STATE_HOME:-$HOME/.local/state}/agent-mcp-reprobe"
marker="${XDG_CACHE_HOME:-$HOME/.cache}/agy-implement/probed"
host="${REPROBE_HOST:-$(hostname)}"
gh="${REPROBE_GH:-gh}"
repo="${REPROBE_REPO:-olafkfreund/nixos_config}"
backends="${REPROBE_BACKENDS:-claude codex agy}"

# The CLIs' resolved paths: a new version is a new store path, so nothing has to run to see a change.
fingerprint() {
  local b
  for b in $backends; do
    echo "$b $(readlink -f "$(command -v "$b" 2>/dev/null)" 2>/dev/null)"
  done
}

say() { echo "agent-mcp-reprobe: $*"; }

# One line to the agent bus, when configured; a failure is only logged.
bus() {
  [ -n "${REPROBE_BUS:-}" ] || return 0
  "$REPROBE_BUS" "$1" >/dev/null 2>&1 || say "bus post failed: $1"
}

# Opens one issue per host, backend and version; a later failure only refreshes its body (the repair may change).
report_failure() { # $1 backend, $2 version, $3 body file
  local title="$host: $1 $2 probe failed" n
  if ! "$gh" auth status >/dev/null 2>&1; then
    say "gh is not signed in; not filed: $title"
    cat "$3"
    return 0
  fi
  if ! n=$("$gh" issue list -R "$repo" --state open --search "in:title \"$title\"" --json number,title \
    --jq "[.[] | select(.title == \"$title\") | .number] | first // 0" 2>/dev/null); then
    say "gh issue list failed; not filed: $title"
    cat "$3"
    return 0
  fi
  if [ "$n" != 0 ]; then
    "$gh" issue edit "$n" -R "$repo" --body-file "$3" >/dev/null 2>&1 || say "could not update #$n"
    say "already open: #$n $title"
    return 0
  fi
  if "$gh" issue create -R "$repo" --title "$title" --body-file "$3" >/dev/null 2>&1; then
    say "filed: $title"
    bus "agent-mcp-reprobe: $title; see $repo issues"
  else
    say "gh issue create failed; not filed: $title"
    cat "$3"
  fi
}

# Closes every open failure issue of this host and backend, whatever its version.
report_pass() { # $1 backend, $2 body file
  local numbers number
  numbers=$("$gh" issue list -R "$repo" --state open --search "in:title \"$host: $1\" \"probe failed\"" \
    --json number,title --jq ".[] | select(.title | startswith(\"$host: $1 \") and endswith(\" probe failed\")) | .number" \
    2>/dev/null) || return 0
  for number in $numbers; do
    # shellcheck disable=SC2016 # the backticks are Markdown
    if "$gh" issue close "$number" -R "$repo" \
      --comment "$(printf 'Passed on %s:\n\n```\n%s\n```' "$host" "$(cat "$2")")" >/dev/null 2>&1; then
      say "closed #$number: $1 passes"
    else
      say "could not close #$number"
    fi
  done
}

lines() { jq -r '.checks[] | "\(.status)  \(.backend)  \(.check)  \(.message)"' "$1" 2>/dev/null; }

case "${1:-}" in
  check)
    if [ "$(fingerprint)" != "$(cat "$state/stamp" 2>/dev/null)" ]; then echo start; else echo skip; fi
    ;;
  queue)
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    if systemctl --user start --no-block agent-mcp-reprobe.service; then
      say "queued"
    else
      say "NOT queued: run agent-mcp doctor --probe-if-changed by hand"
    fi
    exit 0
    ;;
  run)
    mkdir -p "$state"
    fingerprint >"$state/stamp"
    work=$(mktemp -d) || exit 1
    trap 'rm -rf "$work"' EXIT
    guard_failed=""
    agy_version=""
    if [ "${REPROBE_AGY:-0}" = 1 ]; then
      agy_version=$(timeout 10 agy --version 2>/dev/null | head -n 1 || true)
      if [ -n "$agy_version" ] && [ "$(cat "$marker" 2>/dev/null)" != "$agy_version acp2" ]; then
        today=$(date +%F)
        if grep -qxF -- "$agy_version $today" "$state/guard-tried" 2>/dev/null; then
          guard_failed="agy-guard-probe already tried today for $agy_version"
        else
          echo "$agy_version $today" >>"$state/guard-tried"
          # The helper's own issue would be a second one that no pass closes.
          AGY_PROBE_NO_ISSUE=1 agy-guard-probe >"$work/guard.log" 2>&1 || guard_failed="agy-guard-probe failed for $agy_version"
        fi
      fi
    fi
    for b in $backends; do
      body="$work/$b.md"
      if [ "$b" = agy ] && [ -n "$guard_failed" ]; then
        # A doctor run now would record a guard failure that --probe-if-changed never retries.
        say "$guard_failed; agy not probed"
        # shellcheck disable=SC2016 # the backticks are Markdown
        printf '%s on %s.\n\nRepair: run `agy-guard-probe` on %s, then `agent-mcp doctor --probe-if-changed --backend agy`.\n' \
          "$guard_failed" "$host" "$host" >"$body"
        report_failure agy "${agy_version:-unknown}" "$body"
        continue
      fi
      agent-mcp doctor --probe-if-changed --backend "$b" --json >"$work/$b.json" 2>/dev/null
      rc=$?
      version=$(jq -r '.probed[0].version // empty' "$work/$b.json" 2>/dev/null)
      if [ "$rc" = 0 ] && [ -z "$version" ]; then
        # Disabled, or no version: nothing was proved, so nothing is closed.
        say "$b: not checked (disabled or no version)"
        continue
      fi
      version=${version:-unknown}
      if [ "$rc" = 0 ]; then
        say "$b $version: ok"
        lines "$work/$b.json" >"$body"
        report_pass "$b" "$body"
        continue
      fi
      say "$b $version: failed ($rc)"
      repair="agent-mcp doctor --probe-if-changed --backend $b"
      # A failure run now or recorded earlier: --probe-if-changed never retries it, only --probe does.
      if jq -e '[.probed[0].probes[]? | select(.result == "failed")] + [.checks[] | select(.status == "fail"
          and (.message | test("failed \\(recorded\\)|run doctor --probe$|doctor --probe --backend")))] | length > 0' \
        "$work/$b.json" >/dev/null 2>&1; then
        repair="agent-mcp doctor --probe --backend $b"
      fi
      {
        printf 'agent-mcp doctor --probe-if-changed failed for %s %s on %s.\n\n```\n' "$b" "$version" "$host"
        lines "$work/$b.json" | grep . || echo "(no doctor output)"
        # shellcheck disable=SC2016 # the backticks are Markdown
        printf '```\n\nRepair: run `%s` on %s.\n' "$repair" "$host"
      } >"$body"
      report_failure "$b" "$version" "$body"
    done
    exit 0
    ;;
  *)
    echo "usage: agent-mcp-reprobe check|queue|run" >&2
    exit 2
    ;;
esac
