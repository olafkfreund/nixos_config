#!/usr/bin/env bash
set -Eeuo pipefail
umask 022
trap 'printf "agy-review fixture failed at line %s (%s)\n" "$LINENO" "${case_name:-setup}" >&2' ERR

tool=${1:?usage: agy-review.test.sh AGY_REVIEW REVIEW_MODEL}
review_model=${2:?expected reviewer model}
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/home"
{
  printf '#!%s\n' "$(command -v bash)"
  cat <<'FAKE'
set -Eeuo pipefail
trap 'echo "fake Agy assertion failed at line $LINENO" >&2' ERR
[[ /proc/$$/fd/0 -ef /dev/null ]]
[[ ! -v OPENAI_API_KEY && ! -v OPENAI_API_KEY_FILE && ! -v GEMINI_API_KEY &&
   ! -v GEMINI_API_KEY_FILE && ! -v GOOGLE_API_KEY && ! -v ANTHROPIC_API_KEY &&
   ! -v ANTHROPIC_API_KEY_FILE && ! -v NIX_CONFIG ]]
mapfile -d '' -t parent <"/proc/$PPID/cmdline"
[[ ${parent[0]##*/} == timeout && ${parent[1]} == --kill-after=5s &&
   ${parent[2]} == 11m && ${parent[3]} == agent-env && ${parent[4]} == agy ]]
printf '%s\0' "$@" | cmp "$HOME/argv" -
cat "$HOME/result"
echo 'fake provider diagnostic' >&2
exit "$(<"$HOME/exit")"
FAKE
} >"$tmp/bin/agy"
chmod +x "$tmp/bin/agy"

prompt=$tmp/prompt
printf 'Reviewer contract\nDo not modify anything.\n\n' >"$prompt"
expected_argv() {
  {
    printf '%s\0' --model "$review_model" --mode plan --dangerously-skip-permissions \
      --output-format json --print-timeout 10m "$@" -p
    cat "$prompt"
    printf '\0'
  } >"$tmp/home/argv"
}

invoke() {
  env -i HOME="$tmp/home" PATH="$tmp/bin:$PATH" \
    OPENAI_API_KEY=decoy OPENAI_API_KEY_FILE=decoy GEMINI_API_KEY=decoy \
    GEMINI_API_KEY_FILE=decoy GOOGLE_API_KEY=decoy ANTHROPIC_API_KEY=decoy \
    ANTHROPIC_API_KEY_FILE=decoy NIX_CONFIG=decoy \
    "$tool" "$@" >"$tmp/stdout" 2>"$tmp/stderr" <<<"stdin decoy"
}

check_logs() {
  local logs=$1
  cmp "$tmp/home/result" "$logs/result.json"
  printf 'fake provider diagnostic\n' | cmp - "$logs/stderr.log"
  [[ $(stat -c %a "$logs") == 700 &&
  $(stat -c %a "$logs/result.json") == 600 &&
  $(stat -c %a "$logs/stderr.log") == 600 ]]
}

success() {
  case_name=$1
  printf '%s' "$2" >"$tmp/home/result"
  shift 2
  expected_argv "$@"
  local logs=$tmp/$case_name
  invoke "$@" "$prompt" "$logs" || {
    cat "$tmp/stderr" >&2
    return 1
  }
  printf 'Review complete\n' | cmp - "$tmp/stdout"
  [[ ! -s $tmp/stderr ]]
  check_logs "$logs"
}

expect_failure() {
  local reason=$1 logs=${*: -1}
  shift
  if invoke "$@"; then
    printf 'unexpected success (%s)\n' "$case_name" >&2
    return 1
  fi
  [[ ! -s $tmp/stdout ]]
  grep -qF -- "$reason" "$tmp/stderr"
  grep -qF -- "$logs" "$tmp/stderr"
}

printf '0\n' >"$tmp/home/exit"
success normal '{"status":"SUCCESS","response":"Review complete"}'
success specialist '{"status":"SUCCESS","denied_actions":[],"response":"Review complete"}' --agent security-patrol
printf '%*s' "$((102400 - $(wc -c <"$prompt")))" '' >>"$prompt"
success at-cap '{"status":"SUCCESS","denied_actions":null,"response":"Review complete"}'

case_name=existing-dir
expect_failure 'fresh log directory' "$prompt" "$tmp/at-cap"
check_logs "$tmp/at-cap"

case_name=oversize
printf x >>"$prompt"
expect_failure 'exceeds 100 KiB' "$prompt" "$tmp/$case_name"
[[ ! -e $tmp/$case_name ]]
case_name=blank
printf ' \t\n' >"$prompt"
expect_failure 'prompt is blank' "$prompt" "$tmp/$case_name"
[[ ! -e $tmp/$case_name ]]
case_name=missing
expect_failure 'readable regular file' "$tmp/missing.md" "$tmp/$case_name"
[[ ! -e $tmp/$case_name ]]
case_name=nul
printf 'Reviewer contract\0truncated\n' >"$prompt"
expect_failure 'prompt contains a NUL byte' "$prompt" "$tmp/$case_name"
[[ ! -e $tmp/$case_name ]]

printf 'Reviewer contract\nDo not modify anything.\n' >"$prompt"
expected_argv
failure() {
  case_name=$1
  local logs=$tmp/$case_name
  printf '%s\n' "$2" >"$tmp/home/exit"
  printf '%s' "$3" >"$tmp/home/result"
  expect_failure "$4" "$prompt" "$logs"
  check_logs "$logs"
}

ok='{"status":"SUCCESS","response":"Review complete"}'
failure process 7 "$ok" 'process failed (exit 7)'
failure outer-timeout 124 "$ok" 'outer timeout (exit 124)'
failure sigkill 137 "$ok" 'SIGKILL (exit 137)'
failure provider-timeout 0 '{"status":"DEADLINE_EXCEEDED","error":"provider detail"}' 'provider timeout (DEADLINE_EXCEEDED)'
failure provider-error 0 '{"status":"FAILURE","error":"provider detail","response":"Partial review"}' 'failure status'
failure invalid-json 0 '{invalid' 'malformed provider result'
failure trailing-garbage 0 "${ok} trailing garbage" 'malformed provider result'
failure empty-json 0 '' 'malformed provider result'
failure multiple-json 0 "$ok"$'\n'"$ok" 'malformed provider result'
failure wrong-envelope 0 '[]' 'malformed provider result'
failure wrong-status-type 0 '{"status":true}' 'malformed provider result'
failure denied 0 '{"status":"SUCCESS","denied_actions":[{}],"response":"Review complete"}' 'denied actions'
failure wrong-denial-type 0 '{"status":"SUCCESS","denied_actions":false,"response":"Review complete"}' 'malformed provider result'
failure wrong-response-type 0 '{"status":"SUCCESS","response":false}' 'malformed provider result'
failure missing-response 0 '{"status":"SUCCESS"}' 'response is empty'
failure null-response 0 '{"status":"SUCCESS","response":null}' 'response is empty'
failure empty-response 0 '{"status":"SUCCESS","response":""}' 'response is empty'
failure blank-response 0 '{"status":"SUCCESS","response":" \t\n"}' 'response is empty'
