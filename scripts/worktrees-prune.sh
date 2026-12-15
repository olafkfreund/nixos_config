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
# Ignored files that builds and tools regenerate; any other ignored file (.ci-dash/, scratch, .aifactory/) keeps the
# worktree for inspection, because git worktree remove deletes ignored files without --force.
disposable='^!! (result(-[^/]*)?|\.ruff_cache/|graphify-out/|\.direnv/|(.*/)?__pycache__/|.*/(gpui-kit\.d\.ts|jsconfig\.json))$'
declare -A registered=()
main=
failed=0

unchanged() {
  local current changes
  current=$(git -C "$path" symbolic-ref -q HEAD) && [[ $current == "$ref" ]] \
    && current=$(git -C "$path" rev-parse HEAD) && [[ $current == "$tip" ]] \
    && changes=$(git -C "$path" status --porcelain --untracked-files=all --ignored=matching --ignore-submodules=none) \
    && [[ $(grep -c -v -E "$disposable|^$" <<<"$changes") == 0 ]] # not grep -q: its early exit is SIGPIPE under pipefail
}

# Merged means the tip is exactly the head of a merged PR for the branch. A tip that is only in origin/main is not
# enough: a worktree just made from origin/main, even on a reused branch name, stays (another agent may be in it).
merged() {
  [[ -n $origin ]] || return 1
  local heads
  heads=$("${GH:-gh}" pr list --state merged --head "$branch" --base main --json headRefOid \
    --repo "${origin%.git}" --limit 2147483647 --jq '.[].headRefOid' 2>/dev/null) || return 1
  grep -Fxq -- "$tip" <<<"$heads"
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
