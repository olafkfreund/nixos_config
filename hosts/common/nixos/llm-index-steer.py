#!/usr/bin/env python3
"""Steer identifier Grep calls to the llm-index search (#3671).

  pre      PreToolUse hook for Grep: deny once (exit 2) when the index answers it
  start    SessionStart hook: a short note when the index is healthy
  refresh  update the status cache from the public MCP server (started detached)

Any error allows the call. Nix substitutes @root@, @rootname@, @exclude@ and @mcp@.
"""

import fcntl
import hashlib
import json
import math
import os
import re
import subprocess
import sys
import time

ROOT = "@root@"
ROOT_NAME = "@rootname@"
EXCLUDE = json.loads("""@exclude@""")
MCP = json.loads("""@mcp@""")
IDENT = re.compile(r"[A-Za-z_][A-Za-z0-9_.:-]{2,63}")
SESSION = re.compile(r"[A-Za-z0-9-]{1,64}")
TTL = 600  # 10 min: subagents Grep in bursts minutes apart (#3671 follow-up)
NOTE = (
    f"llm-index indexes the code under {ROOT}. For an exact identifier there, use the llm-index search tool "
    'with mode "words" (about 10 ms) before Grep; Grep still works for regex.'
)


def state_dir():
    d = os.path.join(os.environ["XDG_RUNTIME_DIR"], "llm-index-steer")
    os.makedirs(d, mode=0o700, exist_ok=True)
    return d


def read_cache(d):
    """(ok, fresh); a missing, broken or future-dated cache is (False, False)."""
    try:
        with open(os.path.join(d, "status.json")) as f:
            c = json.load(f)
        age = time.time() - float(c["at"])
        return c.get("ok") is True, math.isfinite(age) and 0 <= age < TTL
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        return False, False


def spawn_refresh():
    subprocess.Popen(
        [sys.executable, "-I", os.path.abspath(__file__), "refresh"],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )


def under(path, top):
    return path == top or path.startswith(top.rstrip("/") + "/")


def memory_lock(d):
    """One lock file that is never removed: it orders deny lookups against expiry."""
    f = open(os.path.join(d, "memory.lock"), "a")
    fcntl.flock(f, fcntl.LOCK_EX)
    return f


def pre(ev):
    if ev.get("tool_name") != "Grep":
        return 0
    ti = ev.get("tool_input") or {}
    pattern = ti.get("pattern")
    if (
        not isinstance(pattern, str)
        or not IDENT.fullmatch(pattern)
        or ti.get("glob")
        or ti.get("type")
    ):
        return 0
    cwd = ev.get("cwd") or ""
    raw = ti.get("path") or cwd
    if not isinstance(raw, str) or not raw or not (os.path.isabs(raw) or cwd):
        return 0
    path = os.path.realpath(os.path.join(cwd, raw))
    root = os.path.realpath(ROOT)
    # a file or a missing path is a narrower search than a folder filter can repeat
    if not os.path.isdir(path) or not under(path, root):
        return 0
    if any(under(path, os.path.realpath(e)) for e in EXCLUDE):
        return 0
    p = path
    while True:  # graphify covers repos that have a graph
        if os.path.exists(os.path.join(p, "graphify-out", "graph.json")):
            return 0
        if p == root:
            break
        p = os.path.dirname(p)
    d = state_dir()
    ok, fresh = read_cache(d)
    if not fresh:
        spawn_refresh()
        return 0
    session = ev.get("session_id")
    if not ok or not isinstance(session, str) or not SESSION.fullmatch(session):
        return 0
    key = hashlib.sha256(f"{pattern}\0{path}".encode()).hexdigest()
    with memory_lock(d), open(os.path.join(d, f"denied-{session}"), "a+") as f:
        f.seek(0)
        if key in f.read().split():
            return 0
        f.write(key + "\n")
    print(
        f'llm-index has this identifier: call search(query="{pattern}", folder="{path}", mode="words") '
        "(about 10 ms). Repeat this Grep unchanged if you need its exact regex semantics; it will pass.",
        file=sys.stderr,
    )
    return 2


def start(_ev):
    d = state_dir()
    ok, fresh = read_cache(d)
    if not fresh:
        spawn_refresh()
    elif ok:
        print(
            json.dumps(
                {
                    "hookSpecificOutput": {
                        "hookEventName": "SessionStart",
                        "additionalContext": NOTE,
                    }
                }
            )
        )
    return 0


def public_ok():
    """Ask the public MCP server (public store only) whether the configured public root is ok."""
    msgs = [
        {
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": {
                "protocolVersion": "2025-06-18",
                "capabilities": {},
                "clientInfo": {"name": "llm-index-steer", "version": "1"},
            },
        },
        {"jsonrpc": "2.0", "method": "notifications/initialized"},
        {
            "jsonrpc": "2.0",
            "id": 2,
            "method": "tools/call",
            "params": {"name": "status", "arguments": {}},
        },
    ]
    out = subprocess.run(
        MCP,
        input="".join(json.dumps(m) + "\n" for m in msgs),
        capture_output=True,
        text=True,
        timeout=60,
    ).stdout
    for line in out.splitlines():
        try:
            m = json.loads(line)
        except ValueError:
            continue
        if m.get("id") == 2:
            roots = json.loads(m["result"]["content"][0]["text"])["roots"]
            mine = [r for r in roots if r.get("name") == ROOT_NAME]
            return len(mine) == 1 and mine[0].get("state") == "ok"
    return False


def refresh():
    d = state_dir()
    with open(os.path.join(d, "refresh.lock"), "w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            return 0  # another refresh is running
        if read_cache(d)[1]:
            return 0  # a refresh that just finished already answered this miss
        try:
            ok = public_ok()
        except Exception:  # noqa: BLE001 - any failure means not ok
            ok = False
        tmp = os.path.join(d, f"status.json.{os.getpid()}")
        with open(tmp, "w") as f:
            json.dump({"ok": ok, "at": int(time.time())}, f)
        os.replace(tmp, os.path.join(d, "status.json"))
        with memory_lock(d):
            for name in os.listdir(d):
                p = os.path.join(d, name)
                if (
                    name.startswith("denied-")
                    and time.time() - os.path.getmtime(p) > 86400
                ):
                    os.unlink(p)
    return 0


def main():
    if os.environ.get("LLM_INDEX_STEER") == "0":
        return 0
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "refresh":
        return refresh()
    ev = json.load(sys.stdin)
    if not isinstance(ev, dict):
        return 0
    return {"pre": pre, "start": start}.get(cmd, lambda _e: 0)(ev)


if __name__ == "__main__":
    try:
        code = main()
    except Exception:  # noqa: BLE001 - a broken hook must never block a call
        code = 0
    sys.exit(code)
