#!/usr/bin/env bash
# Run from the repo root with the output path of a built Zoetrope package.
set -euo pipefail

pkg=$(realpath "$1")
herdr=$(realpath "$(command -v herdr)")
test_dir=$(mktemp -d "$PWD/.zoe-smoke.XXXXXX")
server_pid=
cleanup() {
  if [[ -n "$server_pid" ]]; then
    kill "$server_pid" 2>/dev/null || true
    wait "$server_pid" 2>/dev/null || true
  fi
  rm -rf -- "$test_dir"
}
trap cleanup EXIT

# Never address an inherited server or load the user's configuration or rollouts.
for var in "${!HERDR_@}"; do unset "$var"; done
export HOME="$test_dir/home" CODEX_HOME="$test_dir/codex"
export XDG_CONFIG_HOME="$test_dir/config" XDG_STATE_HOME="$test_dir/state"
export XDG_RUNTIME_DIR="$test_dir/run" XDG_CACHE_HOME="$test_dir/cache"
SHELL=$(command -v bash)
export TERM=xterm-256color SHELL
export ZOE_SMOKE_PACKAGE="$pkg" ZOE_SMOKE_HERDR="${herdr%/bin/herdr}"
mkdir -p "$HOME/.cargo/bin" "$XDG_CONFIG_HOME/herdr/plugins" "$XDG_RUNTIME_DIR"
printf '#!%s\nexit 97\n' "$SHELL" >"$HOME/.cargo/bin/zoe"
chmod +x "$HOME/.cargo/bin/zoe"
export PATH="$HOME/.cargo/bin:$PATH"
[[ $(command -v zoe) == "$HOME/.cargo/bin/zoe" ]]

# Render the actual link, activation and bindings with disposable paths.
nix eval --impure --json --expr '
  let
    inputs = (builtins.getFlake (toString ./.)).inputs;
    pkgs = import inputs.nixpkgs { system = builtins.currentSystem; };
    lib = import (inputs.home-manager + "/modules/lib/stdlib-extended.nix") pkgs.lib;
    module = import ./home/development/herdr.nix {
      inherit lib;
      pkgs = pkgs // {
        herdr = builtins.getEnv "ZOE_SMOKE_HERDR";
        customPkgs.zoetrope = builtins.getEnv "ZOE_SMOKE_PACKAGE";
      };
      config.xdg.configHome = builtins.getEnv "XDG_CONFIG_HOME";
      config.features.development.enable = false;
    };
  in {
    inherit (module.config.xdg.configFile."herdr/plugins/nixarchy.zoetrope") source;
    activation = module.config.home.activation.herdrZoetrope.data;
    config = module.config.xdg.configFile."herdr/config.toml".text;
  }
' >"$test_dir/module.json"
jq -r .config "$test_dir/module.json" >"$test_dir/rendered.toml"
HERDR_CONFIG_PATH="$test_dir/rendered.toml" "$herdr" config check
mapfile -t actions < <(
  python3 -I - "$test_dir/rendered.toml" <<'PY'
import sys
import tomllib

with open(sys.argv[1], 'rb') as source:
    config = tomllib.load(source)
bindings = {binding['key']: binding for binding in config['keys']['command']}
for key, action in [('prefix+shift+z', 'open'), ('prefix+alt+z', 'open-tab')]:
    binding = bindings[key]
    assert binding['type'] == 'plugin_action'
    assert binding['command'] == f'nixarchy.zoetrope.{action}'
    print(binding['command'].split('.', 2)[2])
PY
)
[[ ${#actions[@]} == 2 ]]

ln -s "$(jq -r .source "$test_dir/module.json")" "$XDG_CONFIG_HOME/herdr/plugins/nixarchy.zoetrope"
mkdir "$test_dir/legacy"
cat >"$test_dir/legacy/herdr-plugin.toml" <<'TOML'
id = "furkankly.zoetrope"
name = "Original Zoetrope"
version = "0.1.0"
min_herdr_version = "0.8.2"
TOML
"$herdr" plugin link "$test_dir/legacy" >/dev/null
legacy_before=$("$herdr" plugin list --plugin furkankly.zoetrope --json | jq -c .result.plugins)
{
  printf 'set -euo pipefail\nrun() { "$@"; }\n'
  jq -r .activation "$test_dir/module.json"
} >"$test_dir/activate.sh"
bash "$test_dir/activate.sh" >/dev/null
registry="$XDG_CONFIG_HOME/herdr/plugins.json"
# A second activation should leave the registry file alone.
inode=$(stat -c %i "$registry")
bash "$test_dir/activate.sh" >/dev/null
[[ $(stat -c %i "$registry") == "$inode" ]]
[[ $("$herdr" plugin list --plugin furkankly.zoetrope --json | jq -c .result.plugins) == "$legacy_before" ]]
"$herdr" plugin list --plugin nixarchy.zoetrope --json | jq -e --arg pkg "$pkg" '
  .result.plugins[0] | .enabled and .source.kind == "local" and
  (.manifest_path == ($pkg + "/share/herdr/plugins/nixarchy.zoetrope/herdr-plugin.toml"))
' >/dev/null

root=00000000-0000-4000-8000-000000000001
child_a=00000000-0000-4000-8000-000000000002
child_b=00000000-0000-4000-8000-000000000003
rollouts="$CODEX_HOME/sessions/2026/09/07"
mkdir -p "$rollouts"
cat >"$rollouts/rollout-2026-09-07T16-25-00-$root.jsonl" <<JSON
{"timestamp":"2026-09-07T16:25:00Z","ordinal":0,"type":"session_meta","payload":{"id":"$root","session_id":"$root","originator":"codex-tui","source":"cli","thread_source":"user"}}
{"timestamp":"2026-09-07T16:25:03Z","ordinal":1,"type":"event_msg","payload":{"type":"user_message","message":"Fixture session"}}
JSON
for child in "$child_a FixtureAlpha" "$child_b FixtureBeta"; do
  read -r id name <<<"$child"
  cat >"$rollouts/rollout-2026-09-07T16-25-01-$id.jsonl" <<JSON
{"timestamp":"2026-09-07T16:25:01Z","ordinal":0,"type":"session_meta","payload":{"id":"$id","session_id":"$root","source":{"subagent":{"thread_spawn":{"parent_thread_id":"$root","depth":1,"agent_nickname":"$name"}}},"thread_source":"subagent"}}
JSON
done
touch -d '2026-09-07 16:25:03 UTC' "$rollouts"/*.jsonl
report=$("$pkg/bin/zoe" inspect --provider codex "$root")
[[ $report == *'3 agent(s)'* ]]
grep -q "^session $root " <<<"$report"
grep -Eq '^  .+\[main\].*id=main$' <<<"$report"
grep -Eq "^    .+\[subagent\].*id=$child_a$" <<<"$report"
grep -Eq "^    .+\[subagent\].*id=$child_b$" <<<"$report"

cat >"$XDG_CONFIG_HOME/herdr/config.toml" <<TOML
onboarding = false
[terminal]
default_shell = "$SHELL"
[update]
manifest_check = false
version_check = false
TOML
"$herdr" --session smoke server >"$test_dir/server.log" 2>&1 &
server_pid=$!
h() { "$herdr" --session smoke "$@"; }
for ((i = 0; i < 50; i++)); do
  [[ -S "$XDG_CONFIG_HOME/herdr/sessions/smoke/herdr.sock" ]] && break
  sleep 0.1
done
pane=$(h workspace create --cwd "$HOME" --focus | jq -er .result.root_pane.pane_id)
parent_tab=$(h pane get "$pane" | jq -er .result.pane.tab_id)
h pane report-agent-session --source herdr:codex --agent codex \
  --session-start-source startup --seq 1 --agent-session-id "$root" "$pane" >/dev/null
for action in "${actions[@]}"; do
  h pane get "$pane" | jq -e --arg id "$root" '
    .result.pane | .focused and
    (.agent_session | .source == "herdr:codex" and .agent == "codex" and .kind == "id" and .value == $id)
  ' >/dev/null
  h plugin action invoke --plugin nixarchy.zoetrope "$action" >/dev/null
  for ((i = 0; i < 50; i++)); do
    graph=$(h pane list | jq -r '.result.panes[] | select(.label == "zoetrope (managed)") | .pane_id')
    [[ -n "$graph" ]] && break
    sleep 0.1
  done
  for name in FixtureAlpha FixtureBeta; do
    if ! h pane wait-output "$graph" --source visible --match "$name" --timeout 5000 >/dev/null; then
      h pane read "$graph" --source visible >&2
      exit 1
    fi
  done
  h pane process-info --pane "$graph" | jq -e --arg exe "$pkg/bin/zoe" --arg id "$root" '
    any(.result.process_info.foreground_processes[]; .argv == [$exe, "--provider", "codex", "--follow", $id])
  ' >/dev/null
  graph_tab=$(h pane get "$graph" | jq -er .result.pane.tab_id)
  if [[ $action == open ]]; then
    [[ $graph_tab == "$parent_tab" ]]
  else
    [[ $graph_tab != "$parent_tab" ]]
  fi
  h plugin pane close "$graph" >/dev/null
  [[ $(h pane current | jq -er .result.pane.pane_id) == "$pane" ]]
done
printf 'Zoetrope inspection, managed registry, overlay and tab passed.\n'
