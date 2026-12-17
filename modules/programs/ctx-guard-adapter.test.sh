#!/usr/bin/env bash
# shellcheck disable=SC2016 # single-quoted code and jq filters are payload, not for this shell
# ctx-guard-adapter (#3683): the guards judge context-mode's ctx_execute and ctx_batch like Bash.
# Uses the real bus, shared-checkout and p510 guards. Set CTX_GUARD_BUS, CTX_GUARD_SHARED and CTX_GUARD_DEPLOY to
# their paths, or the test builds them from p620's configuration (slow). Payloads are written from this script, never
# typed on a command line (the bus guard matches words in command text).
set -eu

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export XDG_STATE_HOME="$tmp/state" # the guards it builds run under hook-log (#3769), which logs there

guard() { # name attr: a guard script path from the env or a build
  local var=$1 attr=$2 path
  path=${!var:-}
  if [ -z "$path" ]; then
    path=$(nix build --no-link --print-out-paths \
      "$repo#nixosConfigurations.p620.config.environment.etc.\"codex/hooks/$attr\".source")
  fi
  printf '%s' "$path"
}
bus=$(guard CTX_GUARD_BUS bus-announce)
shared=$(guard CTX_GUARD_SHARED shared-checkout)
deploy=$(guard CTX_GUARD_DEPLOY p510-deploy)

printf '%s\n' '#!/usr/bin/env bash' 'echo crashed >&2' 'exit 1' >"$tmp/crash"
cat >"$tmp/record" <<'EOF'
#!/usr/bin/env bash
jq -r .cwd >>"$CTX_RECORD"
EOF
printf '%s\n' '#!/usr/bin/env bash' 'cat >/dev/null; echo "refused by stub" >&2' 'exit 2' >"$tmp/refuse"
chmod +x "$tmp/crash" "$tmp/record" "$tmp/refuse"
export CTX_RECORD="$tmp/record.log"

mk() { # out guards...: an adapter wired to the given guards
  local out=$1
  shift
  sed -e 's#@jq@#jq#g' -e "s#@guards@#$*#" "$here/ctx-guard-adapter.sh" >"$out"
}
mk "$tmp/all" "$bus" "$shared" "$deploy"
mk "$tmp/bus" "$bus"
mk "$tmp/shared" "$shared"
mk "$tmp/deploy" "$deploy"
mk "$tmp/crashing" "$tmp/crash"
mk "$tmp/refusing" "$tmp/refuse"
mk "$tmp/recording" "$tmp/record"
mk "$tmp/none"

# A project root, and a fake shared checkout at $HOME/.config/nixos for the shared-checkout guard.
proj="$tmp/proj"
mkdir -p "$proj/sub"
git -C "$proj" init -q
export HOME="$tmp/home"
mkdir -p "$HOME/.config/nixos"
git -C "$HOME/.config/nixos" init -q
unset AGENT_MCP_DEPTH GIT_WORK_TREE

X=mcp__plugin_context-mode_context-mode__ctx_execute
B=mcp__plugin_context-mode_context-mode__ctx_batch
host=p510
announce=AGENT_BUS_ANNOUNCED=1
execute() { jq -cn --arg t "$X" --arg code "$1" --arg lang "${2:-shell}" '{tool_name:$t, cwd:"/", tool_input:{language:$lang, code:$code}}'; }
batch() { jq -cn --arg t "$B" '{tool_name:$t, cwd:"/", tool_input:{commands:$ARGS.positional, queries:["q"]}}' --args "$@"; }

n=0
expect() { # allow|deny adapter payload [stderr substring]
  local want=$1 adapter=$2 payload=$3 needle=${4-} rc=0 err
  n=$((n + 1))
  err=$(printf '%s' "$payload" | bash "$adapter" 2>&1 >/dev/null) || rc=$?
  if [ "$want" = allow ] && [ "$rc" -ne 0 ]; then
    printf 'FAIL %d: wanted allow, got rc=%s: %s\npayload=%s\n' "$n" "$rc" "$err" "$payload"
    exit 1
  fi
  if [ "$want" = deny ] && [ "$rc" -ne 2 ]; then
    printf 'FAIL %d: wanted deny (rc 2), got rc=%s: %s\npayload=%s\n' "$n" "$rc" "$err" "$payload"
    exit 1
  fi
  if [ -n "$needle" ] && ! grep -qF -- "$needle" <<<"$err"; then
    printf 'FAIL %d: stderr lacks %q: %s\n' "$n" "$needle" "$err"
    exit 1
  fi
}

export CLAUDE_PROJECT_DIR="$proj"

# Each real guard alone, with its own message.
expect deny "$tmp/deploy" "$(execute "just $host")" "deploy guard"
CLAUDE_PROJECT_DIR="$HOME/.config/nixos" expect deny "$tmp/shared" "$(batch 'git status' 'git checkout -b x')" "shared-checkout guard"
# The bus guard denies a raw disruptive command only while the host lease is held (#3767): hold a
# test lease on fd 9 (a separate open file, so the guard's own flock -n conflicts with it).
lease="$tmp/deploy.lock"
exec 9>"$lease"
flock -n 9
BUS_GUARD_LOCK="$lease" expect deny "$tmp/bus" "$(batch "$announce true" "systemctl restart x")" "lease is held"
BUS_GUARD_LOCK="$lease" expect allow "$tmp/bus" "$(batch "$announce systemctl restart x")"
BUS_GUARD_LOCK="$lease" expect allow "$tmp/bus" "$(batch "just $host")"

# Shapes the guards cannot judge.
expect deny "$tmp/all" "$(execute 'echo ok' just)" "shell only"
expect deny "$tmp/all" "$(execute 'print(1)' python)" "shell only"
expect deny "$tmp/all" "$(execute 'Get-Item .' powershell)" "shell only"
expect deny "$tmp/all" "$(execute 'cat "$CTX_FILE"' | jq -c '.tool_input.file = 1')" "shell only"
expect deny "$tmp/all" '{}' "shell only"
expect deny "$tmp/all" "$(batch)" "shell only"
expect deny "$tmp/all" '{"tool_name":"'"$B"'","tool_input":{"commands":[1],"queries":["q"]}}' "shell only"
AGENT_MCP_DEPTH=1 expect deny "$tmp/all" "$(execute 'echo ok')" "delegated"
AGENT_MCP_DEPTH='' expect deny "$tmp/all" "$(execute 'echo ok')" "delegated"
AGENT_MCP_DEPTH=0 expect allow "$tmp/all" "$(execute 'echo ok')"
env -u CLAUDE_PROJECT_DIR bash -c 'printf %s "$1" | bash "$2"' _ "$(execute 'echo ok')" "$tmp/all" 2>/dev/null \
  && {
    echo "FAIL: allowed without CLAUDE_PROJECT_DIR"; exit 1
  }
CLAUDE_PROJECT_DIR="$tmp/missing" expect deny "$tmp/all" "$(execute 'echo ok')" "CLAUDE_PROJECT_DIR"

# A crashing guard denies.
expect deny "$tmp/crashing" "$(execute 'echo ok')" "crashed"

# Harmless calls pass through all three.
expect allow "$tmp/all" "$(execute 'echo ok')"
expect allow "$tmp/all" "$(batch 'git status' 'ls')"

# file (#3769): an absolute path that resolves inside the run root, judged from a working directory outside it.
withfile() { execute 'cat "$CTX_FILE"' "${2:-shell}" | jq -c --arg f "$1" '.tool_input.file = $f'; }
printf 'x\n' >"$proj/sub/data.txt"
printf 'x\n' >"$tmp/outside.txt"
ln -s /etc/hostname "$proj/link"
cd "$tmp"
expect allow "$tmp/all" "$(withfile "$proj/sub/data.txt")"
expect deny "$tmp/refusing" "$(withfile "$proj/sub/data.txt")" "refused by stub"
expect deny "$tmp/all" "$(withfile "$proj/../outside.txt")" "outside the run root"
expect deny "$tmp/all" "$(withfile "$proj/link")" "outside the run root"
expect deny "$tmp/all" "$(withfile /etc/hostname)" "outside the run root"
expect deny "$tmp/all" "$(withfile proj/sub/data.txt)" "use an absolute path"
expect deny "$tmp/all" "$(withfile "$proj/sub/missing.txt")" "no such path"
expect deny "$tmp/all" "$(withfile "$proj/sub/data.txt" python)" "shell only"
expect deny "$tmp/all" "$(withfile "")" "shell only"
expect deny "$tmp/all" "$(withfile "$proj/sub/data.txt"$'\n')" "shell only"
printf 'x\n' >"$tmp/nl"$'\n'
ln -s "$tmp/nl"$'\n' "$proj/nl-link"
expect deny "$tmp/all" "$(withfile "$proj/nl-link")" "file:"
cd - >/dev/null

# Root parity: the root is the first directory up from CLAUDE_PROJECT_DIR that holds .git, whatever GIT_WORK_TREE says.
: >"$CTX_RECORD"
CLAUDE_PROJECT_DIR="$proj/sub" GIT_WORK_TREE="$proj/sub" expect allow "$tmp/recording" "$(batch 'a' 'b')"
want=$(realpath "$proj")
[ "$(sort -u "$CTX_RECORD")" = "$want" ] || {
  echo "FAIL: guard cwd $(cat "$CTX_RECORD") != $want"; exit 1
}
: >"$CTX_RECORD"
CLAUDE_PROJECT_DIR="$tmp" expect allow "$tmp/recording" "$(execute 'a')"
[ "$(cat "$CTX_RECORD")" = "$(realpath "$tmp")" ] || {
  echo "FAIL: no-git root $(cat "$CTX_RECORD")"; exit 1
}

# With every guard switched off, the shape, root and delegation checks still apply.
expect allow "$tmp/none" "$(execute 'echo ok')"
expect deny "$tmp/none" "$(execute 'print(1)' python)" "shell only"

# An invalid .git (no HEAD behind it) is skipped, as the server skips it: the root is the repo above.
mkdir -p "$proj/sub/bad"
printf 'gitdir: /nonexistent\n' >"$proj/sub/bad/.git"
: >"$CTX_RECORD"
CLAUDE_PROJECT_DIR="$proj/sub/bad" expect allow "$tmp/recording" "$(execute 'a')"
[ "$(cat "$CTX_RECORD")" = "$(realpath "$proj")" ] || {
  echo "FAIL: invalid .git root $(cat "$CTX_RECORD")"; exit 1
}
# A gitdir file pointing at a real git dir is a worktree root.
mkdir -p "$tmp/wt"
printf 'gitdir: %s\n' "$proj/.git" >"$tmp/wt/.git"
: >"$CTX_RECORD"
CLAUDE_PROJECT_DIR="$tmp/wt" expect allow "$tmp/recording" "$(execute 'a')"
[ "$(cat "$CTX_RECORD")" = "$(realpath "$tmp/wt")" ] || {
  echo "FAIL: gitdir-file root $(cat "$CTX_RECORD")"; exit 1
}

echo "ctx-guard-adapter: $n cases passed"
