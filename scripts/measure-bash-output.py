#!/usr/bin/env python3
"""Measure Bash tool output size per command in Claude Code transcripts (#3361).

Read-only. Prints sizes and command keys only, never transcript content.
Run with `python3 -I scripts/measure-bash-output.py --days 7`.
"""

import argparse
import glob
import json
import os
import re
import time
from collections import defaultdict

TWO_WORD = {"git", "nix", "just", "gh", "nh"}
CD_PREFIX = re.compile(r"^\s*cd\s+\S+\s*&&\s*")


def key(cmd: str) -> str:
    cmd = CD_PREFIX.sub("", cmd)
    words = cmd.split()
    if not words:
        return "(empty)"
    if "=" in words[0]:  # VAR=value prefix: never print it, it may be a secret
        return "(env assignment)"
    if words[0] in TWO_WORD and len(words) > 1:
        return f"{words[0]} {words[1]}"
    return os.path.basename(words[0])


def size(content) -> int:
    if isinstance(content, str):
        return len(content)
    if isinstance(content, list):
        return sum(len(b.get("text", "")) for b in content if isinstance(b, dict))
    return 0


def scan(path: str, stats: dict) -> None:
    pending = {}
    with open(path, encoding="utf-8", errors="ignore") as fh:
        for line in fh:
            try:
                msg = json.loads(line).get("message")
            except ValueError:
                continue
            content = msg.get("content") if isinstance(msg, dict) else None
            if not isinstance(content, list):
                continue
            for block in content:
                if not isinstance(block, dict):
                    continue
                if block.get("type") == "tool_use" and block.get("name") == "Bash":
                    cmd = (block.get("input") or {}).get("command")
                    if isinstance(cmd, str):
                        pending[block.get("id")] = key(cmd)
                elif block.get("type") == "tool_result":
                    k = pending.pop(block.get("tool_use_id"), None)
                    if k:
                        stats[k][0] += size(block.get("content")) / 4
                        stats[k][1] += 1


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--days", type=int, default=30)
    ap.add_argument("--glob", default="~/.claude/projects/*/*.jsonl")
    ap.add_argument("--top", type=int, default=15)
    args = ap.parse_args()

    cutoff = time.time() - args.days * 86400
    stats = defaultdict(lambda: [0.0, 0])
    files = 0
    for path in glob.glob(os.path.expanduser(args.glob)):
        if os.path.getmtime(path) >= cutoff:
            files += 1
            scan(path, stats)

    total = sum(t for t, _ in stats.values()) or 1
    calls = sum(n for _, n in stats.values())
    print(f"{files} sessions, {calls} Bash calls, ~{total / 1e6:.1f}M tokens")
    print(f"{'command':<24}{'share':>8}{'calls':>9}{'avg tok':>9}")
    rows = sorted(stats.items(), key=lambda kv: -kv[1][0])[: args.top]
    for k, (tok, n) in rows:
        print(f"{k:<24}{tok / total:>8.1%}{n:>9}{tok / n:>9.0f}")


if __name__ == "__main__":
    main()
