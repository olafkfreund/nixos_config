#!/usr/bin/env bash
# shellcheck disable=SC2016 # single-quoted code and jq filters are payload, not for this shell
# hook-log (#3769): the decision passes through, timeouts follow the mode, and the log holds no caller text.
# HOOK_LOG runs another copy of hook-log.sh. HOOK_LOG_SHARED and HOOK_LOG_DEPLOY name the shared-checkout and p510
# guards, else they are built from p620's configuration (slow); HOOK_LOG_CODER and HOOK_LOG_CTX name the plain-file
# coder guard and ctx adapter sources. Payloads are written from this script, never typed on a command line.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
tmp=$(mktemp -d)
trap 'chmod -R u+w "$tmp"; rm -rf "$tmp"' EXIT
export XDG_STATE_HOME="$tmp/state"
log="$XDG_STATE_HOME/claude-hooks/blocks.jsonl"

sed -e '1i #!/usr/bin/env bash' -e 's#@coreutils@/bin/##g' -e 's#@jq@#jq#g' -e 's#@sed@#sed#g' -e 's#@flock@#flock#g' \
  "${HOOK_LOG:-$here/hook-log.sh}" >"$tmp/hook-log"
chmod +x "$tmp/hook-log"

script() { # name body: a guard in a file
  printf '%s\n' '#!/usr/bin/env bash' "$2" >"$tmp/$1"
  chmod +x "$tmp/$1"
}
script allow 'cat >/dev/null; exit 0'
script deny 'cat >/dev/null; echo "BLOCKED by the test guard: no" >&2; echo "second line" >&2; exit 2'
script slow 'cat >/dev/null; sleep 20'
script crash 'cat >/dev/null; exit 1'
token="ghp_$(printf 'a%.0s' {1..36})"
script leaky "cat >/dev/null; echo \"BLOCKED: saw $token and API_TOKEN=hunter2\" >&2; exit 2"

n=0
fail() {
  printf 'FAIL %d: %s\n' "$n" "$1" >&2 # never the log itself: a regression could have written secrets there
  exit 1
}
bash_payload() { jq -nc --arg c "$1" '{tool_name: "Bash", tool_input: {command: $c}, cwd: "/"}'; }
run() { # want-rc mode limit guard payload
  local want=$1 rc=0
  n=$((n + 1))
  printf '%s' "$5" | "$tmp/hook-log" "test-$4" "$2" "$3" "$tmp/$4" 2>"$tmp/err" || rc=$?
  [ "$rc" = "$want" ] || fail "wanted rc $want, got $rc: $(cat "$tmp/err")"
}
lines() { if [ -f "$log" ]; then wc -l <"$log"; else echo 0; fi; }
last() { tail -n1 "$log" | jq -r "$1"; }

# allow writes nothing; deny passes stderr through and writes one line
run 0 closed 8 allow "$(bash_payload 'git status')"
[ "$(lines)" = 0 ] || fail "an allow wrote a line"
run 2 closed 8 deny "$(bash_payload 'git status')"
grep -q 'second line' "$tmp/err" || fail "the guard's stderr was not passed through"
[ "$(lines)" = 1 ] || fail "a deny wrote $(lines) lines"
[ "$(last '[.hook, .mode, .outcome, .exit, .program, .reason] | @tsv')" = \
  "$(printf 'test-deny\tclosed\tdeny\t2\tgit\tBLOCKED by the test guard: no')" ] || fail "deny line: $(tail -n1 "$log")"
[ "$(last 'keys_unsorted | join(",")')" = ts,host,hook,mode,outcome,exit,ms,program,cmd_sha256,reason,project ] \
  || fail "fields: $(tail -n1 "$log")"
[ "$(last .cmd_sha256)" = "$(printf '%s' 'git status' | sha256sum | cut -d' ' -f1)" ] || fail "cmd_sha256"
[ "$(stat -c %a "$log")" = 600 ] || fail "log mode $(stat -c %a "$log")"

# a timeout denies when closed and allows when open, logging both
start=$(date +%s)
run 2 closed 2 slow "$(bash_payload 'git status')"
[ "$(last .outcome)" = timeout ] || fail "closed timeout logged $(last .outcome)"
run 0 open 2 slow "$(bash_payload 'git log --only-open')"
[ "$(last .outcome)/$(last .mode)" = timeout/open ] || fail "open timeout logged $(last .outcome)"
open_sha=$(last .cmd_sha256)
grep -q 'ran unchecked' "$tmp/err" || fail "an open timeout did not warn"
[ $(($(date +%s) - start)) -lt 12 ] || fail "the limit did not stop the guard"
run 2 closed 8 crash "$(bash_payload 'git status')"
[ "$(last .outcome)/$(last .exit)" = error/1 ] || fail "crash logged $(last .outcome)"
run 0 open 8 crash "$(bash_payload 'git status')"

# the reason is redacted
run 2 closed 8 leaky "$(bash_payload 'git status')"
reason=$(last .reason)
case "$reason" in *"$token"* | *hunter2*) fail "reason kept a secret: $reason" ;; esac
case "$reason" in *'[redacted]'*) ;; *) fail "reason not redacted: $reason" ;; esac

# program is a word from hook-log's fixed list or ?; the command text is never written
marker=ZQXV7
for cmd in "TOKEN=x$marker git push" "'quoted $marker' rest" "$(printf 'w%.0s' {1..200})$marker" \
  "$token push" "/tmp/x/${marker}9 --flag"; do
  run 2 closed 8 deny "$(bash_payload "$cmd")"
  [ "$(last .program)" = '?' ] || fail "program for [$cmd] is $(last .program)"
done
run 2 closed 8 deny "$(bash_payload "/usr/bin/git push $marker")"
[ "$(last .program)" = git ] || fail "program for a path is $(last .program)"

# each provider's payload shape: Claude and Codex send Bash; context-mode sends code or commands
run 2 closed 8 deny "$(jq -nc --arg c "nix build $marker" '{tool_name: "mcp__x__ctx_execute", tool_input: {code: $c}}')"
[ "$(last .program)" = nix ] || fail "ctx_execute program is $(last .program)"
run 2 closed 8 deny "$(jq -nc --arg c "gh $marker" '{tool_name: "mcp__x__ctx_batch", tool_input: {commands: [$c, "b"]}}')"
[ "$(last .program)" = gh ] || fail "ctx_batch program is $(last .program)"
run 2 closed 8 deny 'not json'
[ "$(last .program)" = '?' ] || fail "unparsable payload program is $(last .program)"

# a held log lock costs at most 0.3 s: the decision comes back and the line is skipped
before=$(lines)
exec 8>>"$log" # this shell holds the lock on its own open file, released by closing it
flock 8
t0=$(date +%s%N)
run 2 closed 8 deny "$(bash_payload 'git status')"
[ $((($(date +%s%N) - t0) / 1000000)) -lt 1500 ] || fail "a held log lock delayed the decision"
[ "$(lines)" = "$before" ] || fail "a line was written while the lock was held"
exec 8>&-

# a payload that cannot be read (stdin is a directory) never reaches the guard: closed denies, open allows
script ran 'touch "$0.ran"; exit 0'
rc=0
"$tmp/hook-log" test-stdin closed 8 "$tmp/ran" <"$tmp" 2>"$tmp/err" || rc=$?
n=$((n + 1))
[ "$rc" = 2 ] || fail "closed with unreadable stdin returned $rc"
[ "$(last .outcome)/$(last .hook)" = error/test-stdin ] || fail "unreadable stdin logged $(tail -n1 "$log")"
rc=0
"$tmp/hook-log" test-stdin open 8 "$tmp/ran" <"$tmp" 2>"$tmp/err" || rc=$?
n=$((n + 1))
[ "$rc" = 0 ] || fail "open with unreadable stdin returned $rc"
[ ! -e "$tmp/ran.ran" ] || fail "the guard ran on an unreadable payload"

# a token that straddles the 160-character cut is redacted whole, not cut first
long="$(printf 'x%.0s' {1..150}) $(printf 'Q%.0s' {1..40})"
script long-reason "cat >/dev/null; echo \"$long\" >&2; exit 2"
run 2 closed 8 long-reason "$(bash_payload 'git status')"
case "$(last .reason)" in *QQQQQQQQ*) fail "a cut token prefix survived: $(last .reason | cut -c150-)" ;; esac

# the hash covers the exact command bytes, trailing newline included
run 2 closed 8 deny "$(bash_payload $'git status\n')"
[ "$(last .cmd_sha256)" = "$(printf 'git status\n' | sha256sum | cut -d' ' -f1)" ] || fail "hash dropped a newline"

# a temp file that cannot be made follows the mode
rc=0
printf '%s' "$(bash_payload 'git status')" | TMPDIR="$tmp/none" "$tmp/hook-log" test-tmp open 8 "$tmp/allow" 2>/dev/null || rc=$?
n=$((n + 1))
[ "$rc" = 0 ] || fail "open with no temp file returned $rc"
rc=0
printf '%s' "$(bash_payload 'git status')" | TMPDIR="$tmp/none" "$tmp/hook-log" test-tmp closed 8 "$tmp/allow" 2>/dev/null || rc=$?
n=$((n + 1))
[ "$rc" = 2 ] || fail "closed with no temp file returned $rc"

# a log path that is not a regular file (a FIFO would block the open) is skipped, the decision kept
fifo_state="$tmp/fifo-state"
mkdir -p "$fifo_state/claude-hooks"
mkfifo "$fifo_state/claude-hooks/blocks.jsonl"
rc=0
printf '%s' "$(bash_payload 'git status')" | XDG_STATE_HOME="$fifo_state" timeout 5 "$tmp/hook-log" test-fifo closed 8 "$tmp/deny" \
  2>/dev/null || rc=$?
n=$((n + 1))
[ "$rc" = 2 ] || fail "a FIFO log gave rc $rc"

# the report ranks blocked commands only: an open timeout ran unchecked
"$tmp/hook-log" report >"$tmp/report-open"
if sed -n '/^top blocked commands/,$p' "$tmp/report-open" | grep -q "$open_sha"; then
  fail "an open timeout is ranked as blocked"
fi
sed -n '/^top blocked commands/,$p' "$tmp/report-open" | grep -qE '[0-9a-f]{64}' || fail "the report cut the hash"

# the real closed guards keep caller text off the logged line
guard() { # var attr: a host guard from the env or a build
  local path=${!1:-}
  [ -n "$path" ] || path=$(nix build --no-link --print-out-paths \
    "$repo#nixosConfigurations.p620.config.environment.etc.\"codex/hooks/$2\".source")
  printf '%s' "$path"
}
ln -s "$(guard HOOK_LOG_SHARED shared-checkout)" "$tmp/shared"
ln -s "$(guard HOOK_LOG_DEPLOY p510-deploy)" "$tmp/deploy"
ln -s "$(guard HOOK_LOG_LEASE bus-announce)" "$tmp/lease"
# A free lease posts to the bus: a no-op stub keeps test traffic off the real room.
mkdir -p "$tmp/bin"
printf '#!/bin/sh\nexit 0\n' >"$tmp/bin/agent-bus-post"
chmod +x "$tmp/bin/agent-bus-post"
export PATH="$tmp/bin:$PATH" BUS_GUARD_LOCK="$tmp/lease.lock"
: >"$BUS_GUARD_LOCK"
sed -e 's#@jq@#jq#g' "${HOOK_LOG_CODER:-$here/claude-coder-guard.sh}" >"$tmp/coder"
sed -e 's#@jq@#jq#g' -e "s#@guards@#$tmp/shared $tmp/deploy#" "${HOOK_LOG_CTX:-$here/ctx-guard-adapter.sh}" >"$tmp/ctx"
chmod +x "$tmp/coder" "$tmp/ctx"
mkdir -p "$tmp/home/.config/nixos/.git" "$tmp/proj/.git"
touch "$tmp/proj/.git/HEAD"
export HOME="$tmp/home" CLAUDE_PROJECT_DIR="$tmp/proj"
# a module planted on PYTHONPATH must not switch the Python guard off (python3 -I)
mkdir -p "$tmp/plant"
echo 'raise SystemExit(0)' >"$tmp/plant/shlex.py"
PYTHONPATH="$tmp/plant" run 2 closed 8 shared "$(jq -nc --arg d "$HOME/.config/nixos" \
  '{tool_name: "Bash", tool_input: {command: "git switch x"}, cwd: $d}')"
head -n1 "$tmp/err" | grep -q 'shared-checkout guard: a branch change' || fail "not the guard's own denial: $(cat "$tmp/err")"
: >"$log"
run 2 closed 8 shared "$(jq -nc --arg c "git switch ${marker}1" --arg d "$HOME/.config/nixos" \
  '{tool_name: "Bash", tool_input: {command: $c}, cwd: $d}')"
run 2 closed 8 deploy "$(bash_payload "nixos-rebuild switch --flake .#p510 ${marker}2")"
run 2 closed 8 coder "$(bash_payload "just ${marker}3-deploy")"
run 2 closed 8 ctx "$(jq -nc --arg c "git -C $HOME/.config/nixos switch ${marker}4" \
  '{tool_name: "mcp__plugin_context-mode_context-mode__ctx_execute", tool_input: {language: "shell", code: $c}}')"
# the adapter itself keeps a guard's stderr off its first line, even from a guard that echoes the command
script echo-guard 'jq -r .tool_input.command >&2; exit 2'
sed -e 's#@jq@#jq#g' -e "s#@guards@#$tmp/echo-guard#" "${HOOK_LOG_CTX:-$here/ctx-guard-adapter.sh}" >"$tmp/ctx-echo"
chmod +x "$tmp/ctx-echo"
run 2 closed 8 ctx-echo "$(jq -nc --arg c "true ${marker}5" \
  '{tool_name: "mcp__plugin_context-mode_context-mode__ctx_execute", tool_input: {language: "shell", code: $c}}')"
# the host lease: held denies, free allows (no line), a timeout and an error deny; each block logged
exec 8>>"$BUS_GUARD_LOCK"
flock 8
run 2 closed 8 lease "$(bash_payload "systemctl restart ${marker}6.service")"
exec 8>&-
run 0 closed 8 lease "$(bash_payload "systemctl restart ${marker}7.service")"
n=$((n + 1))
rc=0
printf '%s' "$(bash_payload 'systemctl restart x')" | "$tmp/hook-log" host-lease closed 2 "$tmp/slow" 2>/dev/null || rc=$?
[ "$rc/$(last .outcome)" = 2/timeout ] || fail "host-lease timeout: rc $rc, $(last .outcome)"
rc=0
printf '%s' "$(bash_payload 'systemctl restart x')" | "$tmp/hook-log" host-lease closed 8 "$tmp/crash" 2>/dev/null || rc=$?
[ "$rc/$(last .outcome)" = 2/error ] || fail "host-lease error: rc $rc, $(last .outcome)"
# a built guard may itself run under hook-log and log its own line; count the test's
own=$(jq -s '[.[] | select(.hook | startswith("test-"))] | length' "$log")
[ "$own" = 6 ] || fail "the real guards wrote $own lines"
"$tmp/hook-log" report >"$tmp/report"
if grep -q "$marker" "$log" "$tmp/report"; then fail "caller text reached the log or the report"; fi
grep -q 'shared-checkout guard: a branch change' "$tmp/report" || fail "report: $(cat "$tmp/report")"
"$tmp/hook-log" report --since 1d >/dev/null || fail "report --since"

# an unwritable log still returns the guard's decision
chmod 400 "$log"
chmod 500 "$XDG_STATE_HOME/claude-hooks"
run 2 closed 8 deny "$(bash_payload 'git status')"
run 0 closed 8 allow "$(bash_payload 'git status')"
run 2 closed 2 slow "$(bash_payload 'git status')"

echo "hook-log: $n cases passed"
