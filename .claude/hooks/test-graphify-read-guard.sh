#!/usr/bin/env bash
set -euo pipefail
trap 'printf "Fixture failed at line %s\n" "$LINENO" >&2' ERR

hook=$(dirname -- "${BASH_SOURCE[0]}")/graphify-read-guard.sh
bash_path=$(command -v bash)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
mkdir "$scratch/bin" "$scratch/empty"
export GRAPHIFY_TEST_LOG=$scratch/calls
export PATH=$scratch/bin:$PATH
cat >"$scratch/bin/graphify" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ $# == 3 && $1 == hook-guard && $2 == read && $3 == --strict ]]
payload=$(cat)
jq -c . <<<"$payload" >>"$GRAPHIFY_TEST_LOG"
file=$(jq -r .tool_input.file_path <<<"$payload")
case $file in
  */denied)
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny"}}\n\n'
    printf 'denial detail\n\n' >&2
    ;;
  */error)
    printf 'error output\n\n'
    printf 'error detail\n\n' >&2
    exit 2
    ;;
  *)
    printf '{"hookSpecificOutput":{"additionalContext":"soft nudge"}}\n'
    ;;
esac
STUB
chmod +x "$scratch/bin/graphify"

cwd=$scratch/project
tool_payload() {
  jq -nc --arg command "$1" --arg cwd "$cwd" '
    {tool_name: "Bash", session_id: "fixture", cwd: $cwd, tool_input: {command: $command}}
  '
}

run_hook() {
  : >"$GRAPHIFY_TEST_LOG"
  tool_payload "$1" | "$bash_path" "$hook" >"$scratch/stdout" 2>"$scratch/stderr"
}

check_calls() {
  jq -es --arg cwd "$cwd" '
    [.[] | . as $call | $call.tool_input.file_path as $file
      | select($call == {tool_name: "Read", session_id: "fixture", cwd: $cwd,
                         tool_input: {file_path: $file}})
      | $file] == $ARGS.positional and length == ($ARGS.positional | length)
  ' "$GRAPHIFY_TEST_LOG" --args "$@" >/dev/null
}

check_read() {
  run_hook "$1"
  shift
  check_calls "$@"
  [[ ! -s $scratch/stdout && ! -s $scratch/stderr ]]
}

check_read 'cat f g' "$cwd/f" "$cwd/g"
check_read 'head f' "$cwd/f"
check_read 'head -n 5 f' "$cwd/f"
check_read 'tail f' "$cwd/f"
check_read 'tail -n +5 f' "$cwd/f"
check_read "sed -n '2,5p' f" "$cwd/f"
check_read 'cd x && cat f' "$cwd/x/f"
check_read "cd 'x y' && cat 'a b' /absolute" "$cwd/x y/a b" /absolute
check_read 'cat note#1.py' "$cwd/note#1.py"

# shellcheck disable=SC2016  # The shell syntax is literal fixture input.
for command_text in 'sed -i 1p f' 'cat f | grep' 'cat > f' 'cat < f' 'git status' \
  'sed -n 1p f; rm g' 'cd x && cat f && cat g' 'cat $(printf f)' \
  'cat `printf f`' 'cat "$file"' 'cat *.py' $'cat f\n' 'cat f # why'; do
  check_read "$command_text"
done

run_hook 'cat f denied g'
check_calls "$cwd/f" "$cwd/denied"
cmp "$scratch/stdout" <(printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny"}}\n\n')
cmp "$scratch/stderr" <(printf 'denial detail\n\n')

status=0
run_hook 'cat f error g' || status=$?
[[ $status == 2 ]]
check_calls "$cwd/f" "$cwd/error"
cmp "$scratch/stdout" <(printf 'error output\n\n')
cmp "$scratch/stderr" <(printf 'error detail\n\n')

: >"$GRAPHIFY_TEST_LOG"
for missing_path in "$scratch/empty" "$scratch/bin"; do
  tool_payload 'cat f' | PATH=$missing_path "$bash_path" "$hook" >"$scratch/stdout" 2>"$scratch/stderr"
  [[ ! -s $GRAPHIFY_TEST_LOG && ! -s $scratch/stdout && ! -s $scratch/stderr ]]
done

printf 'Graphify Bash read guard fixtures passed.\n'
