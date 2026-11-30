# shellcheck shell=bash
usage() {
  printf 'usage: agy-review [--agent NAME] PROMPT_FILE LOG_DIR\n' >&2
  exit 2
}

agent=()
if [[ ${1:-} == --agent ]]; then
  [[ -n ${2:-} ]] || usage
  agent=(--agent "$2")
  shift 2
fi
[[ $# == 2 ]] || usage
prompt_file=$1
log_dir=$2

fail() {
  printf 'agy-review: %s (logs: %s)\n' "$1" "$log_dir" >&2
  exit 1
}

[[ -f $prompt_file && -r $prompt_file ]] || fail 'prompt must be a readable regular file'
prompt_size=$(wc -c <"$prompt_file") || fail 'could not measure prompt'
((prompt_size <= 102400)) || fail 'prompt exceeds 100 KiB; trim it before retrying'

# Read through EOF to preserve trailing newlines. An argument cannot contain NUL.
prompt=
if LC_ALL=C IFS= read -r -d '' -n 102401 prompt <"$prompt_file"; then
  (($(printf '%s' "$prompt" | wc -c) <= 102400)) || fail 'prompt exceeds 100 KiB; trim it before retrying'
  fail 'prompt contains a NUL byte'
fi
[[ $prompt =~ [^[:space:]] ]] || fail 'prompt is blank'

umask 077
mkdir -- "$log_dir" || fail 'could not create a fresh log directory'

# agent-run.nix assigns review_model before including this file.
# shellcheck disable=SC2154
herdr-run agy timeout --kill-after=5s 11m agent-env agy \
  --model "$review_model" --mode plan --dangerously-skip-permissions \
  --output-format json --print-timeout 10m "${agent[@]}" -p "$prompt" \
  </dev/null >"$log_dir/result.json" 2>"$log_dir/stderr.log" \
  || case $? in
    124) fail 'outer timeout (exit 124)' ;;
    137) fail 'terminated by SIGKILL (exit 137)' ;;
    *) fail "process failed (exit $?)" ;;
  esac

# Slurp the whole stream so a partial or concatenated result cannot reach stdout.
jq -ers '
  if length != 1 or (.[0] | type) != "object" then null | halt_error(10)
  else .[0]
  | if (.status | type) != "string"
       or (.denied_actions != null and (.denied_actions | type) != "array")
       or (.response != null and (.response | type) != "string")
    then null | halt_error(10)
    elif .status == "DEADLINE_EXCEEDED" then null | halt_error(11)
    elif (.denied_actions | length) > 0 then null | halt_error(12)
    elif .status != "SUCCESS" then null | halt_error(13)
    elif (.response // "" | test("\\S") | not) then null | halt_error(14)
    else .response
    end
  end
' -- "$log_dir/result.json" 2>/dev/null \
  || case $? in
    11) fail 'provider timeout (DEADLINE_EXCEEDED)' ;;
    12) fail 'provider reported denied actions' ;;
    13) fail 'provider returned a failure status' ;;
    14) fail 'provider response is empty' ;;
    *) fail 'malformed provider result' ;;
  esac
