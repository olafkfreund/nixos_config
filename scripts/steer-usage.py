#!/usr/bin/env python3
"""llm-index steering counts for Claude Code sessions in a time window (#3671).

Usage: python3 -I scripts/steer-usage.py --since ISO --until ISO [--projects DIR] [--check]
A transcript is any ~/.claude/projects/**/*.jsonl file (sessions and their subagents) whose first timestamp lies
in [since, until). Lookups are
llm-index `search`, `Grep` and `Glob` calls. A lookup "is followed by a whole-file Read" when the session's next tool
call is a `Read` without `offset` or `limit`. Denials are Grep results carrying the steer hook's message; a denial is
repeated when the same Grep input is called again later in the session. Prints counts only, never transcript text.
--check exits 1 unless the search share is at least 20% and search-then-whole-file-Read at most 35%.
"""

import argparse
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

SEARCH = "mcp__llm-index__search"
LOOKUPS = (SEARCH, "Grep", "Glob")
DENY = "llm-index has this identifier"


def when(text):
    t = datetime.fromisoformat(text.replace("Z", "+00:00"))
    return t if t.tzinfo else t.replace(tzinfo=timezone.utc)


def text_of(content):
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return " ".join(b.get("text", "") for b in content if isinstance(b, dict))
    return ""


def session(path):
    """(first timestamp or None, [tool uses in order], {tool_use_id: result text})."""
    first, uses, results = None, [], {}
    with path.open(encoding="utf-8", errors="replace") as f:
        for line in f:
            try:
                rec = json.loads(line)
            except json.JSONDecodeError:
                continue
            if first is None and isinstance(rec.get("timestamp"), str):
                first = when(rec["timestamp"])
            content = (rec.get("message") or {}).get("content")
            if not isinstance(content, list):
                continue
            for b in content:
                if not isinstance(b, dict):
                    continue
                if b.get("type") == "tool_use":
                    uses.append(b)
                elif b.get("type") == "tool_result":
                    results[b.get("tool_use_id")] = text_of(b.get("content"))
    return first, uses, results


def count(uses, results, c):
    denied = set()
    for i, u in enumerate(uses):
        name = u.get("name")
        inp = u.get("input") if isinstance(u.get("input"), dict) else {}
        key = json.dumps(inp, sort_keys=True)
        if name == "Grep" and key in denied:
            c["repeated"] += 1
            denied.discard(key)
        if name not in LOOKUPS:
            continue
        c[name] += 1
        nxt = uses[i + 1] if i + 1 < len(uses) else None
        if nxt and nxt.get("name") == "Read":
            ni = nxt.get("input") if isinstance(nxt.get("input"), dict) else {}
            if "offset" not in ni and "limit" not in ni:
                c["then_read"] += 1
        if name == "Grep" and DENY in results.get(u.get("id"), ""):
            c["denied"] += 1
            denied.add(key)


def pct(n, d):
    return f"{n}/{d} = {n * 100 / d:.1f}%" if d else f"{n}/0 = n/a"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--since", required=True, type=when)
    ap.add_argument("--until", required=True, type=when)
    ap.add_argument(
        "--projects", type=Path, default=Path.home() / ".claude" / "projects"
    )
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    c = dict.fromkeys((*LOOKUPS, "then_read", "denied", "repeated", "sessions"), 0)
    for p in sorted(a.projects.rglob("*.jsonl")):
        first, uses, results = session(p)
        if first is not None and a.since <= first < a.until:
            c["sessions"] += 1
            count(uses, results, c)
    total = sum(c[k] for k in LOOKUPS)
    print(f"transcripts: {c['sessions']}")
    print(f"lookups: search {c[SEARCH]}, Grep {c['Grep']}, Glob {c['Glob']}")
    print(f"search share: {pct(c[SEARCH], total)}")
    print(f"lookup then whole-file Read: {pct(c['then_read'], total)}")
    print(f"steer denials: {c['denied']}, repeated: {c['repeated']}")
    if a.check:
        good = (
            total > 0
            and c[SEARCH] * 100 >= 20 * total
            and c["then_read"] * 100 <= 35 * total
        )
        print("check: " + ("pass" if good else "fail"))
        return 0 if good else 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
