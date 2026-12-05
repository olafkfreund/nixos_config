#!/usr/bin/env bash
# Runs the owner's agy guard probe once per new agy version (#3440).
#   check  print "start" when the installed version needs a probe, else "skip"
#   run    the unit: probe (and agent-mcp doctor) once per version
#   queue  the activation's start: no wait, never fails
set -uo pipefail

dir="${XDG_CACHE_HOME:-$HOME/.cache}/agy-implement"
probed="$dir/probed"
attempted="$dir/auto-attempted"

version() { timeout 10 agy --version 2>/dev/null | head -n 1 || true; }
stamped() { [ "$(cat "$probed" 2>/dev/null)" = "$1 acp2" ]; }
tried() { [ -f "$attempted" ] && grep -qxF -- "$1" "$attempted"; }

case "${1:-}" in
  check)
    v=$(version)
    if [ -n "$v" ] && ! tried "$v" && ! stamped "$v"; then echo start; else echo skip; fi
    ;;
  queue)
    v=$(version)
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    if systemctl --user start --no-block agy-guard-probe-auto.service; then
      echo "agy guard probe queued for $v"
    else
      echo "agy guard probe NOT queued for $v: run agy-guard-probe by hand"
    fi
    ;;
  run)
    v=$(version)
    if [ -z "$v" ]; then
      echo "agy-guard-probe-auto: cannot read the agy version" >&2
      exit 1
    fi
    if tried "$v"; then
      echo "agy-guard-probe-auto: $v already attempted; recover by hand (docs/tooling/agy-coder-guard.md)"
      exit 0
    fi
    mkdir -p "$dir"
    echo "$v" >>"$attempted"
    if stamped "$v"; then
      echo "agy-guard-probe-auto: guard stamp already current for $v"
    elif ! agy-guard-probe; then
      echo "agy-guard-probe-auto: guard probe failed for $v; run agy-guard-probe by hand" >&2
      exit 1
    fi
    if [ "${AGY_PROBE_DOCTOR:-0}" = 1 ]; then
      agent-mcp doctor --probe --backend agy || {
        rc=$?
        echo "agy-guard-probe-auto: agent-mcp doctor failed ($rc) for $v; run it by hand" >&2
        exit "$rc"
      }
    fi
    echo "agy-guard-probe-auto: $v probed"
    ;;
  *)
    echo "usage: agy-guard-probe-auto check|run|queue" >&2
    exit 2
    ;;
esac
