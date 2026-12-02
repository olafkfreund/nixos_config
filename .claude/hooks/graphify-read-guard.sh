#!/usr/bin/env bash
# graphify 0.9.91 denies with hookSpecificOutput.permissionDecision="deny" on
# stdout and status 0. Its 30-minute window uses cache/last_query_stamp mtime,
# with GRAPHIFY_HOOK_STRICT_TTL in seconds. A fresh GRAPHIFY_OUT isolates that
# stamp and the once-per-session markers in cache/hook_sessions.
command -v graphify >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || exit 0

payload=$(cat)
command_text=$(jq -er '
  .tool_input.command | select(type == "string" and (test("[\r\n\u0000]") | not))
' <<<"$payload" 2>/dev/null) || exit 0
cwd=$(jq -er '
  .cwd | select(type == "string" and startswith("/") and (test("[\r\n\u0000]") | not))
' <<<"$payload" 2>/dev/null) || exit 0

case $command_text in
  *'|'* | *'>'* | *'<'* | *';'* | *\$\(* | *$'\x60'*) exit 0 ;;
esac

unquote() {
  case $1 in
    \'* | \"*) printf '%s' "${1:1:-1}" ;;
    *) printf '%s' "$1" ;;
  esac
}

# shortcut: whole literal words only, use a shell parser if expansion or mixed quoting is needed.
single="'[^']*'"
double='"[^"$\\]*"'
# # is literal inside a word; a word starting with # is a comment and stops the match.
word="([[:alnum:]_./+,:=@%-][[:alnum:]_./+,:=@%#-]*|$single|$double)"
prefix="^[[:blank:]]*cd[[:blank:]]+${word}[[:blank:]]*&&"
base=$cwd
if [[ $command_text =~ $prefix ]]; then
  directory=$(unquote "${BASH_REMATCH[1]}")
  command_text=${command_text:${#BASH_REMATCH[0]}}
  case $directory in
    '' | -* | *'&&'*) exit 0 ;;
    /*) base=$directory ;;
    *) base=${cwd%/}/$directory ;;
  esac
fi
[[ $command_text != *'&&'* ]] || exit 0

token="^[[:blank:]]*$word([[:blank:]]+|$)"
words=()
while [[ $command_text =~ $token ]]; do
  words+=("$(unquote "${BASH_REMATCH[1]}")")
  command_text=${command_text:${#BASH_REMATCH[0]}}
done
[[ -z $command_text && ${#words[@]} -ge 2 ]] || exit 0

case ${words[0]} in
  cat) files=("${words[@]:1}") ;;
  head | tail)
    if [[ ${#words[@]} == 2 ]]; then
      files=("${words[1]}")
    elif [[ ${#words[@]} == 4 && ${words[1]} == -n && ${words[2]} =~ ^[+-]?[0-9]+$ ]]; then
      files=("${words[3]}")
    else
      exit 0
    fi
    ;;
  sed)
    range='^([0-9]+|\$)(,([0-9]+|\$))?p$'
    [[ ${#words[@]} == 4 && ${words[1]} == -n && ${words[2]} =~ $range ]] || exit 0
    files=("${words[3]}")
    ;;
  *) exit 0 ;;
esac
for file in "${files[@]}"; do
  [[ -n $file && $file != -* ]] || exit 0
done

capture=$(mktemp -d) || exit 0
trap 'rm -f -- "$capture/stdout" "$capture/stderr"; rmdir -- "$capture"' EXIT
for file in "${files[@]}"; do
  [[ $file == /* ]] || file=${base%/}/$file
  read_payload=$(jq -c --arg file "$file" '
    {tool_name: "Read", session_id, cwd, tool_input: {file_path: $file}}
  ' <<<"$payload") || exit 0
  status=0
  graphify hook-guard read --strict <<<"$read_payload" >"$capture/stdout" 2>"$capture/stderr" || status=$?
  if ((status != 0)) || jq -es 'any(.[]; .hookSpecificOutput.permissionDecision == "deny")' "$capture/stdout" >/dev/null 2>&1; then
    cat -- "$capture/stdout"
    cat -- "$capture/stderr" >&2
    exit "$status"
  fi
done
