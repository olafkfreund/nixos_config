#!/usr/bin/env bash
# The plan pane: this folder's task plan, redrawn every 5 s. Read-only.
# The plan is $PLAN_FILE, else the newest plan/*-<n>-*.md for the first number in the branch name
# (the herdr-app plan-progress mod's rule). On a branch with no number, it follows the worktree whose
# intent/, spec/ or plan/ file for its issue changed last, within 7 days (the mod's pickTask, #3616).
export PATH=@path@:$PATH

# Sets f_root, f_branch and f_plan to the numbered worktree with the newest task file, if one changed in 7 days.
follow() {
  local wt="" br="" best=0 t n
  f_root="" f_branch="" f_plan=""
  while read -r k v; do
    case $k in
      worktree) wt=$v ;;
      branch)
        br=${v#refs/heads/}
        n=$(grep -o '[0-9]\+' <<<"$br" | head -n 1)
        [ -n "$n" ] || continue
        t=$(find "$wt"/intent "$wt"/spec "$wt"/plan -maxdepth 1 -name "*-$n-*.md" -mtime -7 -printf '%T@\n' 2>/dev/null \
          | sort -n | tail -n 1)
        if [ -n "$t" ] && [ "${t%.*}" -ge "$best" ]; then
          best=${t%.*} f_root=$wt f_branch=$br
          f_plan=$(find "$wt/plan" -maxdepth 1 -name "*-$n-*.md" 2>/dev/null | sort | tail -n 1)
        fi
        ;;
    esac
  done < <(git worktree list --porcelain 2>/dev/null)
  [ -n "$f_root" ]
}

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
  if [ -z "$plan" ] && [ -z "$n" ] && follow; then
    root=$f_root plan=$f_plan
    echo "following $f_branch"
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
