#!/usr/bin/env bash
# The plan pane: this folder's task plan, redrawn every 5 s. Read-only.
# The plan is $PLAN_FILE, else the newest plan/*-<n>-*.md for the first number in the branch name
# (the herdr-app plan-progress mod's rule).
export PATH=@path@:$PATH

frame() {
  local root branch n plan rel
  root=$(git rev-parse --show-toplevel 2>/dev/null) || {
    echo "no plan (not a git repo)"; return
  }
  branch=$(git branch --show-current)
  n=$(grep -o '[0-9]\+' <<<"$branch" | head -n 1)
  plan=${PLAN_FILE:-}
  if [ -z "$plan" ] && [ -n "$n" ]; then
    plan=$(find "$root/plan" -maxdepth 1 -name "*-$n-*.md" 2>/dev/null | sort | tail -n 1)
  fi
  [ -n "$plan" ] || {
    echo "no plan (${branch:-detached})"; return
  }
  cd "$root" || return
  rel=${plan#"$root"/}
  plan-status "$rel" | jq -r '
    if .error then "plan-status: \(.error)" else
      "\(.plan | sub("^plan/"; ""))  [\(.status)]", "",
      (if .steps == null then "steps could not be read" else empty end),
      ((.steps // [])[] | "\(if .state == "done" then "✓" else "·" end) \(.n). \(.text)"), "",
      ((.outcomes // [])[] | "\(if .when == "post-merge" then "◷" elif (.evidence | length) > 0 then "✓" else "·" end) \(.id) \(.text)")
    end'
  if plan-status "$rel" | jq -e '.strict == true and (.steps | length) > 0 and all(.steps[]; .state == "done")' >/dev/null; then
    echo
    plan-report "$rel" 2>&1 | tail -n 1
  fi
}

if [ "${1:-}" = --once ]; then
  frame
  exit
fi
while :; do
  out=$(
    frame
    printf '\n%s\n' "$(date +%T) · every 5 s"
  )
  w=$(tput cols 2>/dev/null || echo 80)
  printf '\033[H\033[2J%s' "$(cut -c1-"$w" <<<"$out")"
  sleep 5
done
