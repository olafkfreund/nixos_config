#!/usr/bin/env python3
"""Tests for steer-usage.py (#3671). Run: python3 -I scripts/test_steer_usage.py"""

import json
import subprocess
import sys
import tempfile
from pathlib import Path

SCRIPT = Path(__file__).resolve().with_name("steer-usage.py")
DENY = "llm-index has this identifier: call search(...)"


def use(i, name, **inp):
    return {"type": "tool_use", "id": f"t{i}", "name": name, "input": inp}


def res(i, text):
    return {
        "type": "tool_result",
        "tool_use_id": f"t{i}",
        "content": [{"type": "text", "text": text}],
    }


def write(path, ts, blocks):
    lines = [{"timestamp": ts, "type": "user", "message": {"content": "hi"}}]
    lines += [{"timestamp": ts, "message": {"content": [b]}} for b in blocks]
    path.write_text("\n".join(json.dumps(x) for x in lines) + "\n")


def run(projects, *extra):
    p = subprocess.run(
        [
            sys.executable,
            "-I",
            str(SCRIPT),
            "--since",
            "2026-12-01T00:00:00Z",
            "--until",
            "2026-12-15T00:00:00Z",
            "--projects",
            str(projects),
            *extra,
        ],
        capture_output=True,
        text=True,
    )
    return p.returncode, p.stdout


def main():
    with tempfile.TemporaryDirectory() as tmp:
        proj = Path(tmp) / "proj"
        proj.mkdir()
        # session a: search then whole Read; Grep then ranged Read; Glob then Edit
        write(
            proj / "a.jsonl",
            "2026-12-05T10:00:00Z",
            [
                use(1, "mcp__llm-index__search", query="x"),
                use(2, "Read", file_path="/f"),
                use(3, "Grep", pattern="y"),
                use(4, "Read", file_path="/f", offset=1, limit=5),
                use(5, "Glob", pattern="*.py"),
                use(6, "Edit", file_path="/f"),
            ],
        )
        # session b: a denied Grep, repeated; a second denied Grep never repeated
        write(
            proj / "b.jsonl",
            "2026-12-06T10:00:00Z",
            [
                use(1, "Grep", pattern="adopt_uuid", path="/r"),
                res(1, DENY),
                use(2, "Grep", pattern="adopt_uuid", path="/r"),
                res(2, "match"),
                use(3, "Grep", pattern="other_id", path="/r"),
                res(3, DENY),
                use(4, "mcp__llm-index__search", query="other_id"),
            ],
        )
        # session c: outside the window
        write(
            proj / "c.jsonl",
            "2026-11-01T10:00:00Z",
            [use(1, "Grep", pattern="z"), use(2, "Read", file_path="/f")],
        )
        # a subagent transcript under the session folder counts too
        (proj / "a" / "subagents").mkdir(parents=True)
        write(
            proj / "a" / "subagents" / "agent-1.jsonl",
            "2026-12-05T10:05:00Z",
            [use(1, "Grep", pattern="sub")],
        )
        code, out = run(proj.parent)
        assert code == 0, out
        assert "transcripts: 3" in out, out
        assert "lookups: search 2, Grep 5, Glob 1" in out, out
        assert "search share: 2/8 = 25.0%" in out, out
        assert "lookup then whole-file Read: 1/8 = 12.5%" in out, out
        assert "steer denials: 2, repeated: 1" in out, out
        code, out = run(proj.parent, "--check")
        assert code == 0 and "check: pass" in out, out
        # below the search threshold: add Grep-only sessions
        for i in range(3):
            write(
                proj / f"g{i}.jsonl",
                "2026-12-07T10:00:00Z",
                [use(1, "Grep", pattern="q"), use(2, "Grep", pattern="r")],
            )
        code, out = run(proj.parent, "--check")
        assert code == 1 and "check: fail" in out, out
        empty = Path(tmp) / "empty"
        empty.mkdir()
        code, out = run(empty, "--check")
        assert code == 1 and "0/0 = n/a" in out, out
        assert "adopt_uuid" not in out
    print("steer-usage: all cases passed")


if __name__ == "__main__":
    main()
