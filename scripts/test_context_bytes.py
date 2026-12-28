#!/usr/bin/env python3
"""Tests for context-bytes.py (#3975). Run: python3 -I scripts/test_context_bytes.py"""

import json
import subprocess
import sys
import tempfile
from pathlib import Path

SCRIPT = Path(__file__).resolve().with_name("context-bytes.py")
IN, LATE = "2026-12-05T10:00:00Z", "2026-12-20T10:00:00Z"
WINDOW = ["--since", "2026-12-01T00:00:00Z", "--until", "2026-12-15T00:00:00Z"]
ids = iter(range(10**6))


def call(size, name="Bash", ts=IN, id=None, **inp):
    """The two transcript lines of one tool call whose result has size bytes."""
    id = id or f"t{next(ids)}"
    inp = inp or {"command": id}
    use = {"type": "tool_use", "id": id, "name": name, "input": inp}
    res = {"type": "tool_result", "tool_use_id": id, "content": "x" * size}
    return [{"timestamp": ts, "message": {"content": [b]}} for b in (use, res)]


def write(proj, last, *calls):
    """A transcript whose id ends in the given hex digit."""
    path = proj / f"{next(ids):08x}-0000-4000-8000-00000000000{last}.jsonl"
    lines = [{"timestamp": IN, "message": {"content": "hi"}}]
    lines += [line for c in calls for line in c]
    path.write_text("\n".join(json.dumps(x) for x in lines) + "\n")


def run(projects, *args):
    return subprocess.run(
        [sys.executable, "-I", SCRIPT, *WINDOW, "--projects", projects, *args],
        capture_output=True,
        text=True,
        check=True,
    ).stdout


def main():
    with tempfile.TemporaryDirectory() as tmp:
        proj = Path(tmp) / "all" / "p"
        proj.mkdir(parents=True)
        assert "on/off: n/a" in run(proj.parent, "--trial")
        # on: 300 + 60 (lookup) + 40 (lookup) + 100 (repeat) bytes over 1 + 1 new results = 250
        write(
            proj,
            "e",
            call(300, command="a", description="first"),
            call(
                60, "mcp__plugin_context-mode_context-mode__ctx_search", queries=["a"]
            ),
            call(40, command="node '/nix/store/x/lib/context-mode/search.mjs' s1 a"),
            call(100, command="a", description="again"),
            call(0, command="empty"),
            call(9999, ts=LATE),
        )
        # off, in both cases: 500 + 500 bytes over 2 new results = 500
        write(proj, "b", call(500))
        write(proj, "B", call(500))
        write(proj, "3")  # no tools at all
        write(proj, "4", call(9999, ts=LATE))  # results only after the window
        write(proj, "5", call(7777, id="shared"))
        write(proj, "6", call(7777, id="shared"))
        (proj / "agent-1.jsonl").write_text("not json\n")

        out = run(proj.parent, "--trial")
        assert "sessions: 3 (hooks on 1, off 2)" in out, out
        assert "left out: 2 sharing a call" in out, out
        assert "2 without a new result" in out, out
        assert "hooks on: 250 bytes per new result, 5.0 results" in out, out
        assert "40.0 lookups and 20.0 repeats per 100" in out, out
        assert "hooks off: 500 bytes per new result" in out, out
        assert "on/off: 0.500, 95% interval 0.500 to 0.500" in out, out
        assert out.rstrip().endswith("keep"), out

        count = run(proj.parent, "--count")
        assert count == "".join(out.splitlines(keepends=True)[:2]), count

        # the same numbers without the flags as before the trial existed
        assert run(proj.parent) == "sessions: 7\nmedian tool-result bytes: 7777\n"

        # writing about the helper is no lookup, a description matters outside Bash, and a call without a result
        # still marks a fork
        kinds = Path(tmp) / "kinds" / "p"
        kinds.mkdir(parents=True)
        note = "node '/nix/store/x/lib/context-mode/search.mjs' s1 a"
        write(
            kinds,
            "2",
            call(10, "Write", file_path="a", content=note),
            call(10, command="grep context-mode/search.mjs f"),
            call(10, "TaskCreate", subject="s", description="one"),
            call(10, "TaskCreate", subject="s", description="two"),
        )
        write(kinds, "1", call(0))
        write(kinds, "3", call(5), call(5, id="fork"))
        write(kinds, "5", call(5), call(5, id="fork")[:1])
        out = run(kinds.parent, "--trial")
        assert "left out: 2 sharing a call" in out, out
        assert "0.0 lookups and 0.0 repeats per 100" in out.split("hooks off")[0], out
        assert "on/off: inf" in out and out.rstrip().endswith("remove"), out

        # noisy halves: the interval has a width, a second run repeats it, and no clear saving means remove
        noisy = Path(tmp) / "noisy" / "p"
        noisy.mkdir(parents=True)
        for i in range(12):
            write(noisy, "2", call(100 + 90 * i))
            write(noisy, "1", call(150 + 90 * i))
        out = run(noisy.parent, "--trial")
        low, high = map(float, out.split("interval ")[1].split("\n")[0].split(" to "))
        assert low < 1 < high and out.rstrip().endswith("remove"), out
        assert out == run(noisy.parent, "--trial")
    print("context-bytes: all cases passed")


if __name__ == "__main__":
    main()
