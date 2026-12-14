#!/usr/bin/env bash
# Register or remove context-mode in Codex's config.toml, search tools only (#3683).
# Usage: codex-context-mode.sh <config.toml> <context-mode-mcp> on|off. Needs python3 on PATH.
# on: write our [mcp_servers.context-mode] table in place, or append it; a table with another command is the
# owner's and stays. off: remove the table only when its command is ours. A non-empty DRY_RUN_CMD changes nothing.
set -euo pipefail

config=$1 server=$2 mode=$3
# mv would replace a symlinked config with a plain file.
if [ -L "$config" ]; then config=$(readlink -f "$config"); fi
if [ ! -e "$config" ]; then
  [ "$mode" = on ] || exit 0
  [ -z "${DRY_RUN_CMD:-}" ] || {
    echo "would create $config with the context-mode table"; exit 0
  }
  mkdir -p "${config%/*}"
  : >"$config"
fi

tmp=$(mktemp "$config.XXXXXX")
trap 'rm -f "$tmp"' EXIT
cp -p "$config" "$tmp"
before=$(cksum <"$config")
rc=0
python3 -I - "$tmp" "$server" "$mode" <<'PYTHON' || rc=$?
import json
import re
import sys
import tomllib
from pathlib import Path

path, server, mode = sys.argv[1:]
target = Path(path)
data = target.read_text()
try:
    settings = tomllib.loads(data)
except tomllib.TOMLDecodeError:
    print(f"WARNING: codex context-mode: {path} is not valid TOML; left unchanged", file=sys.stderr)
    sys.exit(4)
servers = settings.get("mcp_servers", {})
cur = servers.get("context-mode")
tools = ["ctx_index", "ctx_search", "ctx_stats", "ctx_resume"]
desired = {"command": server, "args": ["--agent", "codex"], "enabled_tools": tools}
table = "\n".join([
    "[mcp_servers.context-mode]",
    f"command = {json.dumps(server)}",
    'args = ["--agent", "codex"]',
    f"enabled_tools = {json.dumps(tools)}",
]) + "\n"

if cur is not None and cur.get("command") != server:
    if mode == "on":
        print(f"WARNING: codex context-mode: {path} has its own context-mode entry; left unchanged", file=sys.stderr)
    sys.exit(3)
if mode == "off" and cur is None:
    sys.exit(3)
if mode == "on" and cur == desired:
    sys.exit(3)

# Any TOML spelling of the table header: bare, basic or literal key, spaces around the dot.
header = re.search(
    r"""(?m)^[ \t]*\[[ \t]*mcp_servers[ \t]*\.[ \t]*(?:context-mode|"context-mode"|'context-mode')[ \t]*\][ \t]*(?:#.*)?\n?""",
    data,
)
if cur is not None and header is None:
    print(f"WARNING: codex context-mode: cannot find the context-mode table in {path}; left unchanged", file=sys.stderr)
    sys.exit(4)
if header is None:
    sep = "" if not data or data.endswith("\n\n") else ("\n" if data.endswith("\n") else "\n\n")
    updated = data + sep + table
else:
    # The section runs to the next header that is not one of our own subtables ([mcp_servers.context-mode.env]).
    own = re.compile(r"""\[\[?[ \t]*mcp_servers[ \t]*\.[ \t]*(?:context-mode|"context-mode"|'context-mode')[ \t]*\.""")
    nxt = None
    for m in re.finditer(r"(?m)^[ \t]*\[.*$", data[header.end():]):
        if not own.match(m.group().lstrip()):
            nxt = m
            break
    end = header.end() + nxt.start() if nxt else len(data)
    body = table + ("\n" if nxt else "") if mode == "on" else ""
    updated = data[:header.start()] + body + data[end:]

want = dict(settings)
want["mcp_servers"] = dict(servers)
if mode == "on":
    want["mcp_servers"]["context-mode"] = desired
else:
    del want["mcp_servers"]["context-mode"]
    if not want["mcp_servers"] and "mcp_servers" not in tomllib.loads(updated):
        del want["mcp_servers"]
if tomllib.loads(updated) != want:
    print(f"WARNING: codex context-mode: editing {path} would change other settings; left unchanged", file=sys.stderr)
    sys.exit(4)
target.write_text(updated)
PYTHON
case $rc in
  0)
    if [ -n "${DRY_RUN_CMD:-}" ]; then
      echo "would $mode context-mode in $config"
    elif [ "$(cksum <"$config")" != "$before" ]; then
      # shortcut: a writer between the snapshot and here wins; the next activation retries.
      echo "WARNING: codex context-mode: $config changed during the edit; left as the other writer left it" >&2
    else
      mv "$tmp" "$config"
    fi
    ;;
  3) ;; # nothing to do
  4) ;; # refused; the script printed why
  *) echo "WARNING: codex context-mode: edit failed (exit $rc); $config unchanged" >&2 ;;
esac
