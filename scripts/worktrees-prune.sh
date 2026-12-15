#!/usr/bin/env bash
set -euo pipefail

if (($# > 1)) || [[ $# == 1 && $1 != apply ]]; then
  echo "usage: worktrees-prune.sh [apply]" >&2
  exit 2
fi
mode=${1:-dry}
common=$(git rev-parse --path-format=absolute --git-common-dir)
origin=$(git remote get-url origin 2>/dev/null || true)
# gh accepts HTTPS URLs and HOST/OWNER/REPO. Normalize SSH remote URLs too.
case "$origin" in
  git@*:*)
    origin=${origin#git@}
    origin=${origin/:/\/}
    ;;
  ssh://git@*) origin=${origin#ssh://git@} ;;
esac
declare -A registered=()
main=
failed=0

unchanged() {
  local current changes
  current=$(git -C "$path" symbolic-ref -q HEAD) && [[ $current == "$ref" ]] \
    && current=$(git -C "$path" rev-parse HEAD) && [[ $current == "$tip" ]] \
    && changes=$(git -C "$path" status --porcelain --untracked-files=all --ignore-submodules=none) \
    && [[ -z $changes ]]
}

# Merged means a merged PR for the branch: its head is the tip, or the tip is in origin/main. A branch with no merged
# PR is never merged, so a worktree just made from origin/main stays (another agent may be starting in it).
merged() {
  [[ -n $origin ]] || return 1
  local heads
  heads=$("${GH:-gh}" pr list --state merged --head "$branch" --base main --json headRefOid \
    --repo "${origin%.git}" --limit 2147483647 --jq '.[].headRefOid' 2>/dev/null) && [[ -n $heads ]] || return 1
  grep -Fxq -- "$tip" <<<"$heads" || git merge-base --is-ancestor "$tip" refs/remotes/origin/main 2>/dev/null
}

while IFS= read -r -d '' field; do
  case "$field" in
    'worktree '*)
      path=${field#worktree }
      ref=
      tip=
      locked=
      ;;
    'branch '*) ref=${field#branch } ;;
    'HEAD '*) tip=${field#HEAD } ;;
    locked | 'locked '*) locked=yes ;;
    '')
      registered["$path"]=1
      if [[ -z $main ]]; then
        main=$path
        cd -- "$main"
        continue
      fi
      branch=${ref#refs/heads/}
      if [[ -n $locked || $ref != refs/heads/* || $branch == main ]] \
        || ! unchanged || ! merged; then
        echo "inspect: $path"
        continue
      fi
      if [[ $mode == apply ]]; then
        if ! unchanged; then
          echo "inspect: $path"
          continue
        fi
        if ! git worktree remove -- "$path"; then
          echo "inspect: $path"
          failed=1
          continue
        fi
        if [[ $(git rev-parse --verify "$ref") == "$tip" ]]; then
          git branch -D -- "$branch"
        fi
      fi
      echo "candidate: $path"
      ;;
  esac
done < <(git --git-dir="$common" worktree list --porcelain -z)
[[ -n $main ]]
for path in "$main"-*; do
  if [[ -d $path && ! -v 'registered[$path]' ]]; then
    echo "inspect: $path"
  fi
done
exit "$failed"
