"""Read agent-mcp status metadata on the host that owns this terminal."""

import curses
import datetime
import json
import os
import re
import socket
import stat
import subprocess
import time
from functools import lru_cache


def query(*args):
    result = subprocess.run(args, capture_output=True, check=True, timeout=10)
    return json.loads(result.stdout)


def live_group(origin, lookup):
    host = socket.gethostname()
    if not origin or os.environ.get("HERDR_ENV") != "1":
        return host
    try:
        sock = os.lstat(os.environ["HERDR_SOCKET_PATH"])
        pane_id = origin["pane"]
        if (
            origin["host"] != host
            or origin["uid"] != os.getuid()
            or sock.st_uid != os.getuid()
            or not stat.S_ISSOCK(sock.st_mode)
            or origin["socket"] != f"{sock.st_dev}:{sock.st_ino}"
            or origin["session"] != (os.getenv("HERDR_SESSION") or "default")
            or not re.fullmatch(
                r"w[0-9A-HJKMNP-TV-Z]{1,13}:p[0-9A-HJKMNP-TV-Z]{1,13}", pane_id
            )
        ):
            return host
        pane = lookup(pane_id)
        session = pane.get("agent_session") or {}
        if (
            pane["pane_id"] == pane_id
            and origin["terminal"] == pane["terminal_id"]
            and origin["agent"] == pane["agent"] == session.get("agent")
            and origin["parent"] == session.get("value")
        ):
            return f"{host}/{origin['session']}/{pane_id} {origin['agent']}"
    except (KeyError, ValueError, OSError, TypeError, subprocess.SubprocessError):
        pass
    return host


def listing(rows):
    @lru_cache(maxsize=None)
    def lookup(pane):
        return query("herdr", "pane", "get", pane)["result"]["pane"]

    groups = [(live_group(row.get("origin"), lookup), row) for row in rows]
    groups.sort(key=lambda pair: pair[0])
    active = sum(row["state"] in {"queued", "running", "cancelling"} for row in rows)
    return f"{socket.gethostname()}   {active} active   {len(rows)} runs", [
        (
            row["run_id"],
            f"{group}  {row['backend']} {row['kind']} {row.get('role') or '—'}  "
            f"{int(row['elapsed_s'])}s  {row['state']}  {row['run_id']}",
        )
        for group, row in groups
    ]


def view(screen):
    screen.keypad(True)
    screen.timeout(500)
    selected = None
    cursor = index = 0
    lines = []
    due = 0
    while True:
        if time.monotonic() >= due:
            due = time.monotonic() + 3
            try:
                if selected is None:
                    title, lines = listing(query("agent-mcp", "runs", "observe"))
                else:
                    rows = query(
                        "agent-mcp",
                        "runs",
                        "observe",
                        selected,
                        "--after-event",
                        str(cursor),
                    )
                    title = f"{selected}  {rows[0]['state'] if rows else 'unavailable'}"
                    if rows:
                        row = rows[0]
                        for event in row["events"]:
                            when = datetime.datetime.fromtimestamp(
                                event["t"] / 1000
                            ).astimezone()
                            lines.append(
                                (None, f"{when:%Y-%m-%d %H:%M:%S %Z}  {event['type']}")
                            )
                        cursor = row["after_event"]
                        if len(row["events"]) == 100:
                            due = 0
            except (
                KeyError,
                TypeError,
                ValueError,
                OSError,
                subprocess.SubprocessError,
            ):
                title = "Managed run metadata unavailable"
                if selected is None:
                    lines = []
        height, width = screen.getmaxyx()
        page = max(1, height - 2)
        index = max(0, min(index, len(lines) - 1))
        first = max(0, index - page + 1)
        screen.erase()

        def draw(y, value, style=0):
            if y < height and width > 1:
                screen.addnstr(
                    y,
                    0,
                    "".join(c if c.isprintable() else "?" for c in value),
                    width - 1,
                    style,
                )

        draw(0, title, curses.A_BOLD)
        for y, (_, label) in enumerate(lines[first : first + page], 1):
            draw(y, label, curses.A_REVERSE if first + y - 1 == index else 0)
        draw(height - 1, "↑↓ scroll   Enter timeline   b back   r refresh   q quit")
        key = screen.getch()
        if key in (ord("q"), 27):
            return
        if key in (curses.KEY_DOWN, ord("j")):
            index += 1
        elif key in (curses.KEY_UP, ord("k")):
            index -= 1
        elif key == curses.KEY_NPAGE:
            index += page
        elif key == curses.KEY_PPAGE:
            index -= page
        elif key in (10, 13, curses.KEY_ENTER) and selected is None and lines:
            selected = lines[index][0]
            cursor = index = due = 0
            lines = []
        elif key == ord("b"):
            selected = None
            index = due = 0
        elif key == ord("r"):
            due = 0


if __name__ == "__main__":
    curses.wrapper(view)
