"""Publish native Codex worker activity on its owning Herdr pane."""

from contextlib import closing
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import sqlite3
import subprocess
import sys
import time


ID = re.compile(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}")
LIFECYCLE = {"SessionStart", "SessionEnd"}
START = {"task_started", "turn_started"}
END = {"task_complete", "turn_complete", "turn_aborted"}
ERRORS = (
    OSError,
    ValueError,
    KeyError,
    TypeError,
    sqlite3.Error,
    subprocess.SubprocessError,
)


def database():
    home = (
        os.environ.get("CODEX_SQLITE_HOME")
        or os.environ.get("CODEX_HOME")
        or Path.home() / ".codex"
    )
    uri = (Path(home).resolve() / "state_5.sqlite").as_uri()
    return closing(sqlite3.connect(uri + "?mode=ro", uri=True, timeout=0.5))


def root_event(event, root):
    # A child can report the shared session ID or overwrite Herdr's agent_session.
    path = event.get("transcript_path")
    if (
        event.get("agent_id")
        or not isinstance(path, str)
        or not path.endswith(f"-{root}.jsonl")
    ):
        return False
    with database() as db:
        return (
            db.execute(
                "SELECT 1 FROM threads WHERE id=? AND source IN ('cli', 'exec', 'vscode')",
                (root,),
            ).fetchone()
            is not None
        )


def update(state, event, kind, root):
    current = state.get("root")
    if kind == "SessionStart":
        if current == root:
            return True
        if root in state["retired"] and event.get("source") != "resume":
            return False
        if current:
            state["retired"].append(current)
        state.update(root=root, turns={})
    elif current != root:
        # A repeat end can repair a failed token clear after state was saved.
        return (
            kind == "SessionEnd" and current is None and state["retired"][-1:] == [root]
        )
    elif kind == "SessionEnd":
        state["retired"].append(root)
        state.update(root=None, turns={})
    else:
        child, turn = event.get("agent_id"), event.get("turn_id")
        if (
            not all(isinstance(i, str) and ID.fullmatch(i) for i in (child, turn))
            or child == root
        ):
            return False
        turns = state["turns"].setdefault(child, {})
        if kind == "SubagentStop":
            turns[turn] = False
        else:
            turns.setdefault(turn, True)
    return True


def pane_details(pane):
    reply = subprocess.check_output(
        ["herdr", "pane", "get", pane], timeout=1, stderr=subprocess.DEVNULL
    )
    return json.loads(reply)["result"]["pane"]


def publish(pane, count):
    token = (
        ["--token", f"agents={count}", "--ttl-ms", "4500"]
        if count
        else ["--clear-token", "agents"]
    )
    subprocess.run(
        [
            "herdr",
            "pane",
            "report-metadata",
            pane,
            "--source",
            "codex-subagents",
            *token,
        ],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        timeout=1,
        check=True,
    )


def rollout_activity(path, previous):
    """Index the latest lifecycle event, rereading only appended lines."""
    with Path(path).open("rb") as stream:
        info = os.fstat(stream.fileno())
        identity = (info.st_dev, info.st_ino)
        offset, active = 0, None
        if previous and previous[0] == identity and previous[1] <= info.st_size:
            _, offset, active = previous
        stream.seek(offset)
        while line := stream.readline():
            if not line.endswith(b"\n"):
                break
            offset = stream.tell()
            if b'"event_msg"' not in line or not any(
                marker in line
                for marker in (
                    b'"task_started"',
                    b'"task_complete"',
                    b'"turn_started"',
                    b'"turn_complete"',
                    b'"turn_aborted"',
                )
            ):
                continue
            try:
                event = json.loads(line)
                if event["type"] != "event_msg":
                    continue
                kind = event["payload"]["type"]
            except (ValueError, KeyError, TypeError):
                continue
            if kind in START or kind in END:
                active = kind in START
        return identity, offset, active


def open_children(root):
    with database() as db:
        return db.execute(
            """
            WITH RECURSIVE children(id) AS (
                SELECT child_thread_id FROM thread_spawn_edges WHERE parent_thread_id = ?
                UNION
                SELECT edge.child_thread_id FROM thread_spawn_edges edge
                    JOIN children ON children.id = edge.parent_thread_id
            )
            SELECT children.id, threads.rollout_path, edge.status
                FROM children
                JOIN thread_spawn_edges edge ON edge.child_thread_id = children.id
                LEFT JOIN threads ON threads.id = children.id
        """,
            (root,),
        ).fetchall()


def watch_lock(path, root):
    return path.with_suffix(f".{root}.watch").open("a")


def has_observer(path, root):
    with watch_lock(path, root) as owner:
        try:
            fcntl.flock(owner, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return True
        return False


def watch(pane, terminal, path, root):
    # One observer per pane generation. Each update rechecks the root under
    # the same lock used by the hooks, so an old observer cannot clear a new row.
    open_children(root)  # Verify this Codex version exposes the relationship data.
    with watch_lock(path, root) as owner:
        fcntl.flock(owner, fcntl.LOCK_EX | fcntl.LOCK_NB)
        seen = {}
        misses = 0
        last = None
        while True:
            details = pane_details(pane)
            if details["pane_id"] != pane or details["terminal_id"] != terminal:
                return
            session = details.get("agent_session")
            matching_session = (
                isinstance(session, dict)
                and session.get("agent") == "codex"
                and session.get("value") == root
            )
            misses = (
                0 if details.get("agent") == "codex" or matching_session else misses + 1
            )
            if misses > 3:
                # Without a running Codex pane published counts expire.
                return
            observed = {}
            for child, rollout, status in open_children(root):
                if status == "closed":
                    observed[child] = False
                elif rollout:
                    try:
                        index = rollout_activity(rollout, seen.get(child))
                    except OSError:
                        continue
                    seen[child] = index
                    if index[2] is not None:
                        observed[child] = index[2]
            with path.with_suffix(".lock").open("a") as lock:
                fcntl.flock(lock, fcntl.LOCK_EX)
                state = json.loads(path.read_bytes())
                if state.get("root") != root:
                    return
                active = {
                    child
                    for child, turns in state["turns"].items()
                    if any(turns.values())
                }
                active.difference_update(observed)
                active.update(child for child, running in observed.items() if running)
                count = len(active)
                stamp = (count, state["changed"])
                if count or stamp != last:
                    publish(pane, count)
                last = stamp
            time.sleep(1.5)


def main():
    env = os.environ
    if (
        env.get("HERDR_ENV") != "1"
        or not env.get("HERDR_SOCKET_PATH")
        or not env.get("HERDR_PANE_ID")
    ):
        return
    event = json.load(sys.stdin)
    if not isinstance(event, dict):
        return
    kind, root = event.get("hook_event_name"), event.get("session_id")
    if not isinstance(root, str) or not ID.fullmatch(root):
        return
    if kind in LIFECYCLE:
        if not root_event(event, root):
            return
    elif kind not in {"SubagentStart", "SubagentStop"}:
        return

    pane = env["HERDR_PANE_ID"]
    details = pane_details(pane)
    terminal = details["terminal_id"]
    if not isinstance(terminal, str) or not terminal or details["pane_id"] != pane:
        return
    key = hashlib.sha256(
        os.fsencode(env["HERDR_SOCKET_PATH"]) + b"\0" + terminal.encode()
    ).hexdigest()
    directory = Path(env["XDG_RUNTIME_DIR"]) / "codex-herdr-subagents"
    directory.mkdir(mode=0o700, exist_ok=True)
    path = directory / key
    with path.with_suffix(".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        state = (
            json.loads(path.read_bytes())
            if path.exists()
            else {"retired": [], "turns": {}}
        )
        if not update(state, event, kind, root):
            return
        state["changed"] = time.monotonic_ns()
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps(state))
        tmp.replace(path)
        if kind in LIFECYCLE or not has_observer(path, root):
            publish(pane, sum(any(turns.values()) for turns in state["turns"].values()))
    if kind == "SessionStart":
        subprocess.Popen(
            [
                sys.executable,
                "-I",
                __file__,
                "--watch",
                pane,
                terminal,
                str(path),
                root,
            ],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )


if __name__ == "__main__":
    try:
        if len(sys.argv) == 6 and sys.argv[1] == "--watch":
            pane, terminal, path, root = sys.argv[2:]
            watch(pane, terminal, Path(path), root)
        else:
            main()
    except ERRORS:
        pass  # Display metadata must never interfere with the Codex session.
