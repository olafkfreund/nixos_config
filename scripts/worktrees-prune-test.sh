#!/usr/bin/env bash
set -euo pipefail

script=$(realpath "$(dirname "$0")/worktrees-prune.sh")
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
git init -qb main seed
printf 'result\n.ci-dash/\n*.data\n' >seed/.gitignore
git -C seed add .gitignore
git -C seed commit -q -m base
git -C seed commit -q --allow-empty -m merged
git clone -q --bare seed remote.git
git clone -q remote.git repo
cd repo
for branch in ancestor fresh pr cache ignored dirty untracked unpushed reused locked; do
  git worktree add -q -b "$branch" "../repo-$branch" HEAD^
done
git worktree add -q --detach ../repo-detached
git worktree lock ../repo-locked
mkdir ../repo-orphan
touch ../repo-dirty/tracked
git -C ../repo-dirty add tracked
touch ../repo-untracked/file
touch ../repo-cache/result                                                # ignored and disposable: still a candidate
mkdir ../repo-ignored/.ci-dash && touch ../repo-ignored/.ci-dash/artifact # ignored, not disposable: inspect
(cd ../repo-ignored && seq -f "f%g.data" 20000 | xargs touch)             # enough lines to SIGPIPE an early-exit grep
for branch in pr cache ignored unpushed reused; do
  git -C "../repo-$branch" commit -q --allow-empty -m "$branch"
done
export GH="$tmp/gh"
cat >"$GH" <<'STUB'
#!/usr/bin/env bash
set -eu
[[ $1 == pr && $2 == list && $3 == --state && $4 == merged && $5 == --head &&
   $7 == --base && $8 == main && $9 == --json && ${10} == headRefOid ]]
case "$6" in
    pr | cache | ignored) git rev-parse "refs/heads/$6" ;;
    ancestor) git rev-parse refs/heads/pr ;; # merged PR whose head is not the tip; the tip is only in origin/main
    reused) git rev-parse refs/heads/reused^ ;;
esac
STUB
chmod +x "$GH"
cd ../repo-untracked
before=$(git worktree list --porcelain)
dry=$(bash "$script")
[[ $(git worktree list --porcelain) == "$before" ]]
for branch in pr cache; do
  grep -Fx "candidate: $tmp/repo-$branch" <<<"$dry"
done
for branch in ancestor fresh ignored dirty untracked unpushed reused locked detached orphan; do
  grep -Fx "inspect: $tmp/repo-$branch" <<<"$dry"
done
if grep -Fxq -e "inspect: $tmp/repo" -e "candidate: $tmp/repo" <<<"$dry"; then exit 1; fi
offline=$(GH=false bash "$script")
# Offline nothing is merged: no worktree is a candidate.
grep -Fx "inspect: $tmp/repo-pr" <<<"$offline"
grep -Fx "inspect: $tmp/repo-cache" <<<"$offline"
if grep -q '^candidate:' <<<"$offline"; then exit 1; fi
bash "$script" apply
for branch in pr cache; do
  [[ ! -e ../repo-$branch ]]
  if git show-ref --verify --quiet "refs/heads/$branch"; then exit 1; fi
done
for branch in ancestor fresh ignored dirty untracked unpushed reused locked; do
  git show-ref --verify --quiet "refs/heads/$branch"
  [[ -d ../repo-$branch ]]
done
[[ -d ../repo && -d ../repo-detached && -d ../repo-orphan && -e ../repo-ignored/.ci-dash/artifact ]]
echo "worktrees-prune tests passed"
