# shellcheck shell=bash disable=SC2016 # jq filters are single-quoted on purpose
# ctx-guard-adapter (#3683): the Bash guards judge context-mode's ctx_execute and ctx_batch.
# Shell code only, one unit at a time, in the root the server runs in (CLAUDE_PROJECT_DIR's git worktree).
# Exit 2 denies with the reason on stderr; anything the adapter cannot judge is denied.
# shortcut: matching words in code text is a tripwire, as it is for Bash; enforcement is #3677.

deny() { # $1 is the adapter's own text (hook-log logs it, #3769); a guard's stderr goes in $2, on later lines
  echo "BLOCKED by the ctx guard adapter (#3683): $1" >&2
  [ -z "${2-}" ] || printf '%s\n' "$2" >&2
  exit 2
}

case "${AGENT_MCP_DEPTH-0}" in # unset is the owner session; empty is not
  0) ;;
  *) deny "ctx_execute and ctx_batch are not available in delegated sessions" ;;
esac

payload="$(cat)" || deny "could not read the payload"
units="$(printf '%s' "$payload" | @jq@ -ce '
  if .tool_name == "mcp__plugin_context-mode_context-mode__ctx_execute"
     and (.tool_input | type == "object")
     and .tool_input.language == "shell"
     and (.tool_input.code | type == "string")
     and (.tool_input.file == null
          or (.tool_input.file | type == "string" and length > 0 and (test("[\u0000-\u001f\u007f]") | not)))
  then [.tool_input.code]
  elif .tool_name == "mcp__plugin_context-mode_context-mode__ctx_batch"
     and (.tool_input | type == "object")
     and (.tool_input.commands | type == "array" and length > 0 and all(type == "string"))
  then .tool_input.commands
  else error("shape") end
' 2>/dev/null)" || deny "shell only: ctx_execute needs language shell, code and at most a file path; ctx_batch needs string commands"

dir="${CLAUDE_PROJECT_DIR:-}"
[ -n "$dir" ] && [ -d "$dir" ] || deny "CLAUDE_PROJECT_DIR is not a directory, so the run root is unknown"
# The server's own walk (gitDirs/gitDirAt in context-mode 2.2.20): up from the real path to the first directory whose
# .git is a directory holding HEAD, or a file whose first line is "gitdir: X" with X/HEAD; else the real path.
git_dir_at() {
  local dot=$1 line g
  if [ -d "$dot" ]; then
    g=$dot
  elif [ -f "$dot" ]; then
    IFS= read -r line <"$dot" || [ -n "$line" ] || return 1
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    case "$line" in "gitdir: "*) ;; *) return 1 ;; esac
    g="${line#gitdir: }"
    case "$g" in /*) ;; *) g="$(dirname "$dot")/$g" ;; esac
  else
    return 1
  fi
  [ -e "$g/HEAD" ]
}
start="$(cd "$dir" && pwd -P)" || deny "cannot resolve CLAUDE_PROJECT_DIR"
root="$start"
d="$start"
while :; do
  if git_dir_at "$d/.git"; then
    root="$d"
    break
  fi
  [ "$d" = / ] && break
  d="$(dirname "$d")"
done

# file is read into CTX_FILE by the server: only an absolute path that resolves inside the run root (#3769).
# The shape check above refused an empty file and control characters, so $(...) loses nothing here.
file="$(@jq@ -r '.tool_input.file // empty' <<<"$payload")" || deny "could not read the file field"
if [ -n "$file" ]; then
  case "$file" in /*) ;; *) deny "file: use an absolute path inside the run root" ;; esac
  # The x keeps a resolved name's own trailing newlines; any newline in it is refused.
  real="$(realpath -e -- "$file" 2>/dev/null && printf x)" || deny "file: no such path"
  real="${real%x}"
  real="${real%$'\n'}"
  case "$real" in *$'\n'*) deny "file: a resolved path with a newline" ;; esac
  case "$real" in "$root" | "$root"/*) ;; *) deny "file: outside the run root" ;; esac
fi

guards=(@guards@) # replaced by the enabled guard paths at build time; may be empty
count="$(@jq@ -r length <<<"$units")"
for ((i = 0; i < count; i++)); do
  bash_payload="$(@jq@ -c --argjson i "$i" --arg root "$root" \
    '{tool_name: "Bash", tool_input: {command: .[$i]}, cwd: $root}' <<<"$units")"
  for g in "${guards[@]}"; do
    rc=0
    err="$(printf '%s' "$bash_payload" | "$g" 2>&1 >/dev/null)" || rc=$?
    if [ "$rc" -ne 0 ]; then
      deny "unit $((i + 1)) of $count refused by $(basename "$g") (exit $rc)" "$err"
    fi
  done
done
exit 0
