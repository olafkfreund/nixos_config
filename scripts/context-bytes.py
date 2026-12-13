#!/usr/bin/env python3
"""Median tool-result bytes per Claude Code session in a time window (#3683).

Usage: python3 -I scripts/context-bytes.py --since ISO --until ISO [--projects DIR]
A session is one ~/.claude/projects/*/*.jsonl file whose first timestamp lies in [since, until). Its size is the
UTF-8 length of every tool_result content: strings, and the text of content blocks.
"""

import argparse
import json
import statistics
from datetime import datetime, timezone
from pathlib import Path


def when(text):
    t = datetime.fromisoformat(text.replace("Z", "+00:00"))
    return t if t.tzinfo else t.replace(tzinfo=timezone.utc)


def result_bytes(content):
    if isinstance(content, str):
        return len(content.encode())
    if isinstance(content, list):
        return sum(
            len(b.get("text", "").encode()) for b in content if isinstance(b, dict)
        )
    return 0


def session(path):
    """(first timestamp or None, tool-result bytes) for one transcript."""
    first, total = None, 0
    with path.open(encoding="utf-8", errors="replace") as f:
        for line in f:
            try:
                rec = json.loads(line)
            except json.JSONDecodeError:
                continue
            if first is None and isinstance(rec.get("timestamp"), str):
                first = when(rec["timestamp"])
            content = (rec.get("message") or {}).get("content")
            if isinstance(content, list):
                total += sum(
                    result_bytes(b.get("content"))
                    for b in content
                    if isinstance(b, dict) and b.get("type") == "tool_result"
                )
    return first, total


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--since", required=True, type=when)
    ap.add_argument("--until", required=True, type=when)
    ap.add_argument(
        "--projects", type=Path, default=Path.home() / ".claude" / "projects"
    )
    a = ap.parse_args()
    sizes = []
    for p in sorted(a.projects.glob("*/*.jsonl")):
        first, total = session(p)
        if first is not None and a.since <= first < a.until:
            sizes.append(total)
    median = statistics.median(sizes) if sizes else 0
    print(f"sessions: {len(sizes)}")
    print(f"median tool-result bytes: {median:g}")


if __name__ == "__main__":
    main()
