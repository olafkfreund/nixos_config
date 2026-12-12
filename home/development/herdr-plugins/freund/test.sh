#!/usr/bin/env bash
# Fixture test for the nixos.freund herdr plugin (#3616): bash home/development/herdr-plugins/freund/test.sh -> ok
# Stubs for hc, herdr and fzf record every call; nothing reaches a running herdr or hc core.
# shellcheck disable=SC2030,SC2031 # the probe tests set their environment inside subshells on purpose
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
fail() {
  echo "FAIL: $*" >&2
  exit 1
}
unset HERDR_BIN_PATH HERDR_SOCKET_PATH HERDR_PLUGIN_ID HERDR_PLUGIN_ROOT HERDR_PANE_ID FZF_PROMPT
export W

mkdir -p "$W/bin" "$W/src"
cat >"$W/bin/hc" <<'EOF'
#!/usr/bin/env bash
case $1 in
  ls) cat "$W/hc.json" ;;
  attach) echo "attach $2" >>"$W/hc.calls"; sleep "${FIX_ATTACH_S:-0}" ;;
esac
EOF
cat >"$W/bin/herdr" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$W/herdr.calls"
case "$1 $2" in
  "workspace list") cat "$W/ws.json" ;;
  "workspace create") echo '{"result":{"workspace":{"workspace_id":"w9"},"tab":{"tab_id":"w9:t1"},"root_pane":{"pane_id":"w9:p1"}}}' ;;
  "pane report-agent") if [ -e "$W/report.fail" ]; then rm "$W/report.fail"; exit 1; fi ;;
  "tab create")
    n=$(($(cat "$W/tab.n" 2>/dev/null || echo 0) + 1)); echo "$n" >"$W/tab.n"
    echo "{\"result\":{\"tab\":{\"tab_id\":\"w1:t$n\",\"root_pane\":{\"pane_id\":\"w1:p$n\"}}}}" ;;
  "pane list") cat "$W/panes.json" ;;
  "pane process-info") cat "$W/proc-$4.json" 2>/dev/null || echo '{"result":{"process_info":{"foreground_processes":[]}}}' ;;
  "pane read") echo '❯' ;;
  "pane current") echo '{"result":{"pane":{"pane_id":"w1:p7"}}}' ;;
esac
EOF
cat >"$W/bin/fzf" <<'EOF'
#!/usr/bin/env bash
grep -F -- "$FIX_PICK" | head -n 1
EOF
cat >"$W/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$W/gh.calls"
case "$1 $2" in
  "issue list") cat "$W/issues.json" ;;
  "issue view") printf 'issue %s preview\n' "$3" ;;
  "run list") cat "$W/actions.json" ;;
  "run view")
    case ${4:-} in
      --json) if [ "$3" = 100 ]; then echo failure; else echo success; fi ;;
      --log-failed) for n in $(seq 45); do printf 'failed log %s\n' "$n"; done ;;
      "") printf 'run %s preview\n' "$3" ;;
      *) exit 2 ;;
    esac
    ;;
  "api -i")
    ep=${*: -1}
    read -r st et <"$W/api/$(printf %s "$ep" | tr '/?&=' '____')" || exit 1
    [ "$st" = err ] && { echo 'gh: connection refused' >&2; exit 1; }
    printf 'HTTP/2.0 %s X\r\nEtag: %s\r\n\r\n{}\n' "$st" "$et"
    [ "$st" = 200 ] || exit 1
    ;;
  "repo view") echo owner/repo ;;
  *) exit 2 ;;
esac
EOF
chmod +x "$W/bin/"*
for f in "$here"/*.sh; do
  [ "$(basename "$f")" = test.sh ] && continue
  sed "s|@path@|$W/bin:$PATH|" "$f" >"$W/src/$(basename "$f")"
done
[ "$(PATH="$W/bin:$PATH" command -v herdr)" = "$W/bin/herdr" ] || fail "stub herdr not first on PATH"
reset() { rm -f "$W/herdr.calls" "$W/hc.calls" "$W/tab.n" "$W"/proc-*.json; }
runs() { grep '^pane send-text' "$W/herdr.calls" 2>/dev/null | awk '{print $NF}' | sort | tr '\n' ' '; }

cat >"$W/hc.json" <<'EOF'
{"terminals":[
 {"address":"t3","agent":"claude-code","status":"idle","state":"live","where":"nixos / 1"},
 {"address":"razer/t3","agent":"x-hc-shell","state":"live","where":"~ / 1"},
 {"address":"t5","agent":"codex","status":"working","state":"live","where":"nixos / 2","cwd":"/tmp"},
 {"address":"t9","agent":"codex","status":"done","state":"finished","where":"nixos / 3"},
 {"address":"t8f","agent":"claude-code","status":"idle","state":"live","name":"probe"}]}
EOF
echo '{"result":{"workspaces":[{"workspace_id":"w1","label":"nixos"}]}}' >"$W/ws.json"
proc() { # pane id, argv as JSON
  printf '{"result":{"process_info":{"foreground_processes":[{"argv":%s}]}}}\n' "$2" >"$W/proc-$1.json"
}

# One pick: a tab in the existing "nixos" workspace, then the attach pane with the exact address.
reset
FIX_PICK="· t5" bash "$W/src/attach.sh" --pick
grep -qx 'tab create --workspace w1 --label nixos / 2 --cwd /tmp --no-focus' "$W/herdr.calls" || fail "pick: tab create"
grep -q "^pane send-text w1:p1 .*attach-pane.sh t5 $" "$W/herdr.calls" || fail "pick: send-text t5"
grep -qx "pane send-keys w1:p1 Enter" "$W/herdr.calls" || fail "pick: Enter"

# attach-all: t3 already shown, so razer/t3 (in a new "razer: ~" workspace) and t5; t9 is finished.
reset
echo '{"result":{"panes":[{"pane_id":"w1:p1"}]}}' >"$W/panes.json"
proc w1:p1 '["bash","/x/attach-pane.sh","t3"]'
bash "$W/src/attach-all.sh"
[ "$(runs)" = "razer/t3 t5 t8f " ] || fail "attach-all: got $(runs)"
grep -qx 'workspace create --label probe --no-focus' "$W/herdr.calls" || fail "attach-all: no-where terminal labelled by name"
grep -qx 'workspace create --label razer: ~ --no-focus' "$W/herdr.calls" || fail "attach-all: razer workspace (no local cwd)"
grep -qx 'tab rename w9:t1 ~ / 1' "$W/herdr.calls" || fail "attach-all: first tab of a new workspace not labelled"
grep -q '^pane send-text w9:p1 .*attach-pane.sh razer/t3 $' "$W/herdr.calls" || fail "attach-all: razer in its workspace"

# A second attach-all, with all three shown (one through hc's own argv), attaches nothing.
reset
echo '{"result":{"panes":[{"pane_id":"w1:p1"},{"pane_id":"w9:p1"},{"pane_id":"w1:p2"}]}}' >"$W/panes.json"
proc w1:p1 '["bash","/x/attach-pane.sh","t3"]'
proc w9:p1 '["hc","attach","razer/t3"]'
proc w1:p2 '["docker","attach","t5"]'
echo '{"result":{"panes":[{"pane_id":"w1:p1"},{"pane_id":"w9:p1"},{"pane_id":"w1:p2"},{"pane_id":"w1:p3"}]}}' >"$W/panes.json"
proc w1:p3 '["bash","/x/attach-pane.sh","t8f"]'
bash "$W/src/attach-all.sh"
[ "$(runs)" = "t5 " ] || fail "docker attach t5 counted as attached: $(runs)"
reset
proc w1:p1 '["bash","/x/attach-pane.sh","t3"]'
proc w9:p1 '["hc","attach","razer/t3"]'
proc w1:p2 '["/nix/store/x-herdr-core/bin/hc","attach","t5"]'
proc w1:p3 '["bash","/x/attach-pane.sh","t8f"]'
bash "$W/src/attach-all.sh"
[ -z "$(runs)" ] || fail "second attach-all attached $(runs)"

# attach-pane: hc's status reaches the TUI mapped, and the agent is released on exit; a shell gets neither.
pane_case() { # address, status in hc ls, expected report state or "none"
  reset
  jq --arg a "$1" --arg s "$2" '.terminals |= map(if .address == $a then (if $s == "" then del(.status) else .status = $s end) else . end)' \
    "$W/hc.json" >"$W/hc2.json"
  cp "$W/hc.json" "$W/hc.keep"
  cp "$W/hc2.json" "$W/hc.json"
  FIX_ATTACH_S=0.6 FREUND_POLL=0.2 HERDR_PANE_ID=w1:p7 bash "$W/src/attach-pane.sh" "$1"
  cp "$W/hc.keep" "$W/hc.json"
  grep -qx "attach $1" "$W/hc.calls" || fail "attach-pane $1: no hc attach"
  if [ "$3" = none ]; then
    ! grep -q 'report-agent\|release-agent' "$W/herdr.calls" 2>/dev/null || fail "attach-pane $1: reported a shell"
  else
    [ "$(grep -c report-agent "$W/herdr.calls")" = "${pane_case_n:-1}" ] \
      || fail "attach-pane $1 $2: ${pane_case_n:-1} report(s) expected"
    grep -q "^pane report-agent w1:p7 --source nixos.freund --agent .* --state $3$" "$W/herdr.calls" \
      || fail "attach-pane $1 $2: state $3"
    grep -q '^pane release-agent w1:p7 --source nixos.freund --agent ' "$W/herdr.calls" || fail "attach-pane $1: no release"
  fi
}
pane_case t3 "done" idle
pane_case t3 error unknown
pane_case t5 working working
# A report the TUI refused is sent again on the next poll.
touch "$W/report.fail"
pane_case_n=2 pane_case t5 working working
pane_case t3 blocked blocked
pane_case razer/t3 "" none

git init -q "$W/repo"
git -C "$W/repo" remote add origin git@github.com:owner/repo.git
cat >"$W/issues.json" <<'EOF'
[
  {"number":12,"title":"First issue","state":"OPEN","author":{"login":"alice"},"updatedAt":"2026-12-11T10:00:00Z"},
  {"number":34,"title":"Second issue","state":"OPEN","author":{"login":"bob"},"updatedAt":"2026-12-11T09:00:00Z"}
]
EOF
issues() { (cd "$W/repo" && bash "$W/src/issues.sh" "$@"); }
out=$(issues --once)
grep -qx $'12\tOPEN\talice\t2026-12-11T10:00:00Z\tFirst issue' <<<"$out" || fail "issues: first row"
grep -q 'Second issue' <<<"$out" || fail "issues: second row"
grep -qx 'issue 12 preview' <<<"$out" || fail "issues: first preview"
issues --rows --state closed >/dev/null
grep -qx 'issue list --json number,title,state,author,updatedAt --state closed' "$W/gh.calls" || fail "issues: closed filter"
FZF_PROMPT='mine> ' issues --rows >/dev/null
grep -qx 'issue list --json number,title,state,author,updatedAt --assignee @me' "$W/gh.calls" || fail "issues: mine filter"
git -C "$W/repo" remote set-url origin https://gitlab.com/owner/repo.git
rm "$W/gh.calls"
[ "$(issues --once)" = "not a GitHub repository" ] || fail "issues: GitLab message"
[ ! -e "$W/gh.calls" ] || fail "issues: called gh in a GitLab repo"

git -C "$W/repo" remote set-url origin ssh://git@github.com/owner/repo.git
git -C "$W/repo" symbolic-ref HEAD refs/heads/topic
cat >"$W/actions.json" <<'EOF'
[
  {"databaseId":100,"displayTitle":"Failed main","status":"completed","conclusion":"failure","headBranch":"main","event":"push","createdAt":"2026-12-11T11:00:00Z","url":"https://github.com/owner/repo/actions/runs/100"},
  {"databaseId":101,"displayTitle":"Passed topic","status":"completed","conclusion":"success","headBranch":"topic","event":"push","createdAt":"2026-12-11T10:00:00Z","url":"https://github.com/owner/repo/actions/runs/101"},
  {"databaseId":102,"displayTitle":"Queued topic","status":"queued","conclusion":"","headBranch":"topic","event":"push","createdAt":"2026-12-11T09:00:00Z","url":"https://github.com/owner/repo/actions/runs/102"}
]
EOF
actions() { (cd "$W/repo" && bash "$W/src/actions.sh" "$@"); }
out=$(actions --rows)
[ "$(cut -f1 <<<"$out")" = $'#active\n101\n102\n100' ] || fail "actions: marker and current branch first"
jq '.[2].status = "in_progress"' "$W/actions.json" >"$W/runs.json"
mv "$W/runs.json" "$W/actions.json"
out=$(actions --rows)
[ "${out%%$'\n'*}" = "#active" ] || fail "actions: in-progress marker"
jq 'map(select(.status == "completed"))' "$W/actions.json" >"$W/runs.json"
mv "$W/runs.json" "$W/actions.json"
out=$(actions --rows)
[ "$(cut -f1 <<<"$out")" = $'101\n100' ] || fail "actions: completed runs have no marker"
out=$(actions --once)
grep -qx 'run 101 preview' <<<"$out" || fail "actions: first preview"
out=$(actions --preview 100)
grep -qx 'run 100 preview' <<<"$out" || fail "actions: failed summary"
[ "$(grep -c '^failed log ' <<<"$out")" = 40 ] || fail "actions: failed log tail length"
grep -qx 'failed log 45' <<<"$out" || fail "actions: failed log tail end"
out=$(actions --preview 101)
[ "$out" = 'run 101 preview' ] || fail "actions: passed preview"
! grep -qx 'run view 101 --log-failed' "$W/gh.calls" || fail "actions: passed run fetched failed logs"

# gitlab: issue rows and a preview, Alt-R's merge requests, and a GitHub folder's one line.
gl="$W/gl"
git init -q "$gl"
git -C "$gl" remote add origin git@gitlab.com:group/project.git
cat >"$W/bin/glab" <<'GLAB'
#!/usr/bin/env bash
echo "$*" >>"$W/glab.calls"
case "$1 $2 ${3:-}" in
  "issue list --output") echo '[{"iid":4,"title":"issue title","author":{"username":"alice"}}]' ;;
  "mr list --output") echo '[{"iid":8,"title":"merge title","author":{"username":"bob"}}]' ;;
  "issue view 4") echo 'issue 4 preview' ;;
  "mr view 8") echo 'mr 8 preview' ;;
esac
GLAB
chmod +x "$W/bin/glab"
out=$(cd "$gl" && bash "$W/src/gitlab.sh" --once)
grep -qx $'4\talice\tissue title' <<<"$out" || fail "gitlab: issue rows: $out"
grep -qx 'issue 4 preview' <<<"$out" || fail "gitlab: issue preview: $out"
out=$(cd "$gl" && bash "$W/src/gitlab.sh" --rows --mr)
[ "$out" = $'8\tbob\tmerge title' ] || fail "gitlab: MR rows: $out"
out=$(cd "$gl" && bash "$W/src/gitlab.sh" --once --mr)
grep -qx 'mr 8 preview' <<<"$out" || fail "gitlab: MR preview: $out"
gh_repo="$W/ghrepo"
git init -q "$gh_repo"
git -C "$gh_repo" remote add origin git@github.com:owner/repo.git
out=$(cd "$gh_repo" && bash "$W/src/gitlab.sh" --once)
[ "$out" = "not a GitLab repository" ] || fail "gitlab: GitHub folder: $out"

# reviewer: one committed, one staged and one unstaged change, each previewed on its own; ctrl-s toggles both ways.
(
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t \
    GIT_COMMITTER_EMAIL=t@t
  r="$W/rev"
  mkdir -p "$r" && cd "$r"
  git init -q -b main .
  echo base >u.txt && echo base >c.txt && git add . && git commit -qm base
  git update-ref refs/remotes/origin/main HEAD
  echo committed-line >>c.txt && git commit -qam c
  echo staged-line >s.txt && git add s.txt
  echo unstaged-line >>u.txt
  rv() { bash "$W/src/reviewer.sh" "$@"; }
  [ "$(rv --rows)" = "$(printf 'committed\tc.txt\nstaged\ts.txt\nunstaged\tu.txt')" ] || fail "reviewer rows: $(rv --rows)"
  for m in committed:c staged:s unstaged:u; do
    out=$(rv --preview "${m%:*}" "${m#*:}.txt")
    grep -q "${m%:*}-line" <<<"$out" || fail "reviewer preview ${m%:*}: own change missing"
    [ "$(grep -c -- '-line' <<<"$out")" = 1 ] || fail "reviewer preview ${m%:*}: shows another change"
  done
  rv --once | grep -q committed-line || fail "reviewer --once: no first preview"
  rv --toggle unstaged u.txt
  [ "$(git diff --cached --name-only | tr '\n' ' ')" = "s.txt u.txt " ] || fail "reviewer toggle: not staged"
  rv --toggle staged u.txt
  [ "$(git diff --cached --name-only)" = s.txt ] || fail "reviewer toggle again: not unstaged"
  ! git diff --quiet -- u.txt || fail "reviewer toggle: lost the unstaged change"
  # A partly staged file has two rows; ctrl-s on its staged row unstages, it does not stage the rest.
  echo more >>s.txt
  rv --toggle staged s.txt
  git diff --cached --quiet -- s.txt || fail "reviewer toggle: staged row of a partly staged file did not unstage"
  # A file name Git would quote, with a pathspec character, previews and stages as itself.
  echo odd-line >'café[1].md'
  rv --rows | grep -qxF $'unstaged\tcafé[1].md' || fail "reviewer: quoted file name row: $(rv --rows)"
  rv --preview unstaged 'café[1].md' | grep -q odd-line || fail "reviewer: odd file name preview"
  rv --toggle unstaged 'café[1].md'
  [ "$(git -c core.quotePath=false diff --cached --name-only -- ':(literal)café[1].md')" = 'café[1].md' ] \
    || fail "reviewer: odd file name not staged"
)

# agent-plans, end to end from the focused pane's argv: open.sh passes it, the pane renders the hook's file.
plans_case() { # pane argv (JSON) -> agent-plans.sh --once output
  reset
  proc w1:p7 "$1"
  HERDR_PLUGIN_CONTEXT_JSON='{"focused_pane_id":"w1:p7","focused_pane_cwd":"/tmp"}' bash "$W/src/open.sh" agent-plans
  grep -q '^plugin pane open .*--entrypoint agent-plans .*--placement split' "$W/herdr.calls" || fail "agent-plans: open"
  FREUND_PANE_ARGV=$(grep -o 'FREUND_PANE_ARGV=[^ ]*' "$W/herdr.calls" | cut -d= -f2-) HERDR_APP_HOME="$W/app" \
    bash "$W/src/agent-plans.sh" --once
}
mkdir -p "$W/app/data/agent-plans"
cat >"$W/app/data/agent-plans/t3.json" <<'EOF'
{"app":"claude-code","source":"tasks","title":"Fix the pane","steps":[
 {"text":"read code","status":"completed","items":[]},
 {"text":"write test","status":"in_progress","items":["edge case"]},
 {"text":"ship","status":"pending","items":[]}]}
EOF
out=$(plans_case '["bash","/x/attach-pane.sh","t3"]')
[ "$out" = "$(printf 'Fix the pane\n\n✓ read code\n▸ write test\n    edge case\n· ship')" ] || fail "agent-plans t3: $out"
out=$(plans_case '["bash","/x/attach-pane.sh","razer/t3"]')
[ "$out" = "plan on razer: not shown" ] || fail "agent-plans razer/t3: $out"
out=$(plans_case '["bash","/x/attach-pane.sh","t5"]')
[ "$out" = "no plan for t5" ] || fail "agent-plans missing file: $out"
out=$(plans_case '["nvim","x"]')
grep -q '^no plan: ' <<<"$out" || fail "agent-plans no attach pane: $out"

# popup actions: markdown.sh and lazygit.sh, plus open.sh without --placement.
cat >"$W/bin/glow" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$W/glow.calls"
EOF
cat >"$W/bin/lazygit" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$W/lazygit.calls"
EOF
chmod +x "$W/bin/glow" "$W/bin/lazygit"
mkdir -p "$W/repo"
: >"$W/repo/README.md"
reset
FIX_PICK="README.md" bash "$W/src/markdown.sh" "$W/repo"
grep -qx -- "-p $W/repo/README.md" "$W/glow.calls" || fail "markdown.sh: glow call"
bash "$W/src/lazygit.sh" "$W/repo"
grep -qx -- "-p $W/repo" "$W/lazygit.calls" || fail "lazygit.sh: lazygit call"
for entry in markdown lazygit; do
  reset
  HERDR_PLUGIN_CONTEXT_JSON="{\"focused_pane_cwd\":\"$W/repo\"}" bash "$W/src/open.sh" "$entry"
  grep -qx "plugin pane open --plugin nixos.freund --entrypoint $entry --cwd $W/repo" "$W/herdr.calls" \
    || fail "open.sh $entry: herdr call"
  ! grep -q -- "--placement" "$W/herdr.calls" || fail "open.sh $entry: unexpected --placement"
done

# #3634 refresh: conditional probes reload on a changed ETag only; the full reload is every 300 s.
P=$(mktemp -d "$W/probe.XXXX")
api() {
  mkdir -p "$W/api"
  printf '%s %s\n' "$2" "${3:--}" >"$W/api/$(printf %s "$1" | tr '/?&=' '____')"
}
probe_in() (
  export FREUND_PANE_SCRIPT=$1 PATH=$W/bin:$PATH
  # shellcheck source=/dev/null
  . "$here/lib.sh"
  if probe "$P"; then echo changed; else echo same; fi
)
issues_ep='repos/owner/repo/issues?state=all&sort=updated&direction=desc&per_page=20'
rm -f "$W/gh.calls"
api "$issues_ep" 200 '"e0"'
[ "$(probe_in "$W/src/issues.sh")" = changed ] || fail "probe: first ETag did not reload"
api "$issues_ep" 304
[ "$(probe_in "$W/src/issues.sh")" = same ] || fail "probe: 304 reloaded"
api "$issues_ep" 200 '"e1"'
[ "$(probe_in "$W/src/issues.sh")" = changed ] || fail "probe: new ETag did not reload"
[ "$(probe_in "$W/src/issues.sh")" = same ] || fail "probe: same ETag reloaded twice"
api "$issues_ep" err
[ "$(probe_in "$W/src/issues.sh")" = same ] || fail "probe: error reloaded"
grep -q 'If-None-Match: "e1"' "$W/gh.calls" || fail "probe: stored ETag not sent"
[ "$(grep -c '^repo view' "$W/gh.calls")" = 1 ] || fail "probe: repo resolved more than once"

# Runs: page one stays 304 while an active run's own GET changes.
rm -f "$P"/etag-* && echo 55 >"$P/active"
runs_ep='repos/owner/repo/actions/runs?per_page=20'
api "$runs_ep" 200 '"r0"'
api 'repos/owner/repo/actions/runs/55' 200 '"a0"'
[ "$(probe_in "$W/src/actions.sh")" = changed ] || fail "probe: runs first pass did not reload"
api "$runs_ep" 304
api 'repos/owner/repo/actions/runs/55' 200 '"a1"'
[ "$(probe_in "$W/src/actions.sh")" = changed ] || fail "probe: active run change missed"
[ "$(probe_in "$W/src/gitlab.sh")" = same ] || fail "probe: gitlab pane probed"

# The cadence is 300 s, and the runs pane records its active runs.
printf '[{"databaseId":7,"displayTitle":"ci","status":"in_progress","conclusion":"","headBranch":"main","event":"push","createdAt":"t","url":"u"},{"databaseId":8,"displayTitle":"ci","status":"completed","conclusion":"success","headBranch":"main","event":"push","createdAt":"t","url":"u"}]' >"$W/actions.json"
(
  cd "$W/repo" && export FREUND_PANE_SCRIPT=$W/src/actions.sh FREUND_PANE_DIR=$P PATH=$W/bin:$PATH
  # shellcheck source=/dev/null
  . "$here/lib.sh"
  freund_rows >/dev/null
)
[ "$(cut -d' ' -f2 "$P/cadence")" = 300 ] || fail "cadence is not 300"
[ "$(cat "$P/active")" = 7 ] || fail "active runs: $(cat "$P/active")"

echo ok
