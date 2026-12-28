#!/usr/bin/env python3
"""Median tool-result bytes per Claude Code session in a time window (#3683).

Usage: python3 -I scripts/context-bytes.py --since ISO --until ISO [--projects DIR] [--trial | --count]
A session is one ~/.claude/projects/*/*.jsonl file whose first timestamp lies in [since, until). Its size is the
UTF-8 length of every tool_result content: strings, and the text of content blocks.

--trial compares the halves of the #3975 trial (hooks off when the session id ends in an odd hex digit): all
tool-result bytes per new result, with a 95% bootstrap interval. --count prints only the number of sessions per half.
"""

import argparse
import json
import math
import random
import re
import statistics
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path


# The same test as trialHook in pkgs/context-mode/default.nix.
OFF = re.compile(r"[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{11}[13579bdfBDF]")

# Running the search helper that a cut result names, not merely mentioning it.
HELPER = re.compile(r"\bnode\s+['\"]?[^\s'\"]*context-mode/search\.mjs")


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


def trial_session(path, until):
    """Trial numbers for one transcript; results at or after until are ignored."""
    s = {"half": "off" if OFF.fullmatch(path.stem) else "on", "first": None}
    s |= {"ids": set(), "bytes": 0, "results": 0, "lookups": 0, "repeats": 0}
    now, kind, seen = None, {}, set()
    with path.open(encoding="utf-8", errors="replace") as f:
        for line in f:
            try:
                rec = json.loads(line)
            except json.JSONDecodeError:
                continue
            if isinstance(rec.get("timestamp"), str):
                now = when(rec["timestamp"])
                s["first"] = s["first"] or now
            content = (rec.get("message") or {}).get("content")
            for b in content if isinstance(content, list) else []:
                if not isinstance(b, dict):
                    continue
                if b.get("type") == "tool_use":
                    name, args = b.get("name", ""), dict(b.get("input") or {})
                    if name == "Bash":
                        args.pop("description", None)  # a label, not part of the call
                    call = name + json.dumps(args, sort_keys=True)
                    shell = args.get("command") if name == "Bash" else args.get("code")
                    if name.endswith("ctx_search") or HELPER.search(str(shell)):
                        kind[b.get("id")] = "lookups"
                    elif call in seen:
                        kind[b.get("id")] = "repeats"
                    seen.add(call)
                    if now is None or now < until:
                        s["ids"].add(b.get("id"))
                elif b.get("type") == "tool_result" and (now is None or now < until):
                    s["ids"].add(b.get("tool_use_id"))
                    s["bytes"] += result_bytes(b.get("content"))
                    s["results"] += 1
                    if b.get("tool_use_id") in kind:
                        s[kind[b["tool_use_id"]]] += 1
    s["new"] = s["results"] - s["lookups"] - s["repeats"]
    return s


def per_new(sessions):
    return sum(s["bytes"] for s in sessions) / sum(s["new"] for s in sessions)


def on_off(on, off):
    """The ratio; without any bytes in the off half it is infinite, which counts against the hooks."""
    base = per_new(off)
    return per_new(on) / base if base else math.inf


def trial(paths, since, until, count_only):
    every = [trial_session(p, until) for p in paths]
    owners = Counter(i for s in every for i in s["ids"])
    window = [s for s in every if s["first"] and since <= s["first"] < until]
    single = [s for s in window if all(owners[i] == 1 for i in s["ids"])]
    used = [s for s in single if s["new"]]
    on, off = ([s for s in used if s["half"] == h] for h in ("on", "off"))
    print(f"sessions: {len(used)} (hooks on {len(on)}, off {len(off)})")
    print(
        f"left out: {len(window) - len(single)} sharing a call with another session, "
        f"{len(single) - len(used)} without a new result"
    )
    if count_only:
        return
    if not on or not off:
        print("on/off: n/a, a half is empty")
        return
    for name, half in (("on", on), ("off", off)):
        results = sum(s["results"] for s in half)
        lookups, repeats = (
            100 * sum(s[k] for s in half) / results for k in ("lookups", "repeats")
        )
        print(
            f"hooks {name}: {per_new(half):.0f} bytes per new result, {results / len(half):.1f} results per session, "
            f"{lookups:.1f} lookups and {repeats:.1f} repeats per 100 results"
        )
    ratio = on_off(on, off)
    rng = random.Random(3975)
    draws = sorted(
        on_off(rng.choices(on, k=len(on)), rng.choices(off, k=len(off)))
        for _ in range(10_000)
    )
    low, high = draws[249], draws[9750]
    print(f"on/off: {ratio:.3f}, 95% interval {low:.3f} to {high:.3f}")
    keep = ratio <= 0.85 and high < 1
    print(f"rule (at most 0.85, interval below 1): {'keep' if keep else 'remove'}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--since", required=True, type=when)
    ap.add_argument("--until", required=True, type=when)
    ap.add_argument(
        "--projects", type=Path, default=Path.home() / ".claude" / "projects"
    )
    mode = ap.add_mutually_exclusive_group()
    mode.add_argument("--trial", action="store_true", help="compare the #3975 halves")
    mode.add_argument("--count", action="store_true", help="sessions per half only")
    a = ap.parse_args()
    paths = sorted(a.projects.glob("*/*.jsonl"))
    if a.trial or a.count:
        trial(paths, a.since, a.until, a.count)
        return
    sizes = []
    for p in paths:
        first, total = session(p)
        if first is not None and a.since <= first < a.until:
            sizes.append(total)
    median = statistics.median(sizes) if sizes else 0
    print(f"sessions: {len(sizes)}")
    print(f"median tool-result bytes: {median:g}")


if __name__ == "__main__":
    main()
