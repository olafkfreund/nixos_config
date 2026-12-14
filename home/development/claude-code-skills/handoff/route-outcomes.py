#!/usr/bin/env python3
"""Log tiered handoff step outcomes and use them to pick tiers (#3686).

record RUN_ID --outcome accepted|rejected   append one line for the step RUN_ID belongs to
report [--days N]                           per kind and starting tier: steps, shares, median tokens
suggest KIND TIER                           the tier to start a step of KIND at
"""

import argparse
import fcntl
import json
import os
import re
import statistics
import subprocess
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import NoReturn

HOME = Path.home()
STORE = Path(os.environ.get("AGENT_MCP_RUNS") or HOME / ".local/state/agent-mcp/runs")
LOG = Path(
    os.environ.get("ROUTE_OUTCOMES_LOG")
    or HOME / ".local/state/route-outcomes/outcomes.jsonl"
)

UUID = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
TOKEN = re.compile(r"^[A-Za-z0-9._:-]{1,64}$")
TIERS = ("light", "standard", "heavy")
BACKENDS = ("codex", "claude", "agy")
STATES = ("succeeded", "failed", "timed_out", "cancelled")
CLASSES = ("capability", "plan-gap", "environment", "flaky")
KINDS = {
    ".nix": "nix",
    ".sh": "shell",
    ".bash": "shell",
    ".py": "python",
    ".js": "js",
    ".mjs": "js",
    ".ts": "js",
    ".md": "docs",
}
CAPABILITY_DAYS = 28


def fail(msg) -> NoReturn:
    print(f"route-outcomes: {msg}", file=sys.stderr)
    sys.exit(1)


def closed(value, allowed):
    return value if value in allowed else "unknown"


def meta(rid):
    if not UUID.match(rid or ""):
        return None
    try:
        return json.loads((STORE / rid / "meta.json").read_text())
    except (OSError, ValueError):
        return None


def all_runs():
    runs = {}
    for d in STORE.iterdir() if STORE.is_dir() else ():
        m = meta(d.name)
        if isinstance(m, dict):
            runs[d.name] = m
    return runs


def kind_of(paths):
    if not paths:
        return "unknown"
    counts = {}
    for p in paths:
        k = KINDS.get(os.path.splitext(p)[1].lower(), "other")
        counts[k] = counts.get(k, 0) + 1
    k, n = max(counts.items(), key=lambda kv: kv[1])
    return k if n * 2 > len(paths) else "mixed"


def issue_of(cwd):
    try:
        out = subprocess.run(
            ["git", "-C", cwd, "branch", "--show-current"],
            capture_output=True,
            text=True,
            timeout=10,
        ).stdout.strip()
    except (OSError, subprocess.SubprocessError, TypeError):
        return None
    m = re.match(r"^[a-z]+/(\d+)-", out)
    return int(m.group(1)) if m else None


def class_of(rid):
    try:
        words = (STORE / rid / "final.md").read_text(errors="replace").split()
    except OSError:
        return None
    word = words[0].strip(".:,;*`").lower() if words else ""
    return word if word in CLASSES else None


def tokens_of(m):
    t = ((m.get("result") or {}).get("usage") or {}).get("total_tokens")
    return (
        (t, True)
        if isinstance(t, int) and not isinstance(t, bool) and t >= 0
        else (0, False)
    )


def read_log(f):
    rows = []
    for line in f.read().splitlines():
        try:
            rows.append(json.loads(line))
        except ValueError:
            continue
    return rows


def load_log():
    try:
        with LOG.open() as f:
            return read_log(f)
    except FileNotFoundError:
        return []
    except OSError as e:
        fail(f"cannot read {LOG}: {e}")


def record(rid, outcome):
    m = meta(rid)
    if not isinstance(m, dict):
        fail(f"run {rid!r} is missing or unreadable")
    runs = all_runs()
    # Walk to the root: retries name the first run, older ladders named the previous retry.
    first, seen = rid, {rid}
    while (up := (runs.get(first) or {}).get("escalated_from")) and up not in seen:
        if up not in runs:
            fail(f"run {first} names {up!r}, which is missing or unreadable")
        seen.add(up)
        first = up
    root = runs.get(first) or m
    if (
        root.get("tier") not in TIERS
        or (root.get("request") or {}).get("kind") != "implement"
    ):
        fail(
            f"run {first} is not a tiered implement run (an admission refusal ran nothing)"
        )

    def descends(r):
        hops = set()
        while r and r not in hops:
            if r == first:
                return True
            hops.add(r)
            r = (runs.get(r) or {}).get("escalated_from")
        return False

    family = [(r, x) for r, x in runs.items() if descends(r)]
    family.sort(key=lambda rx: (rx[1].get("created_at") or 0, rx[0]))
    attempts, paths, complete, cls = [], [], True, None
    for r, x in family:
        req = x.get("request") or {}
        if req.get("kind") == "implement":
            tokens, ok = tokens_of(x)
            complete &= ok
            attempts.append(
                {
                    "run": r,
                    "tier": closed(x.get("tier"), TIERS),
                    "backend": closed(req.get("backend"), BACKENDS),
                    "model": x.get("model")
                    if TOKEN.match(str(x.get("model") or ""))
                    else "unknown",
                    "effort": x.get("effort")
                    if TOKEN.match(str(x.get("effort") or ""))
                    else "unknown",
                    "state": closed(x.get("state"), STATES),
                    "tokens": tokens,
                }
            )
            paths += [
                str(c.get("path", ""))
                for c in (x.get("result") or {}).get("changed_files") or []
                if isinstance(c, dict)
            ]
        elif req.get("kind") == "ask" and req.get("role") == "explorer" and cls is None:
            cls = class_of(r)

    created = root.get("created_at")
    when = (
        datetime.fromtimestamp(created / 1000, timezone.utc)
        if isinstance(created, (int, float))
        else None
    )
    line = {
        "date": (when or datetime.now(timezone.utc)).strftime("%Y-%m-%d"),
        "issue": issue_of((root.get("request") or {}).get("cwd")),
        "kind": kind_of(paths),
        "start_tier": root["tier"],
        "attempts": attempts,
        "class": cls,
        "outcome": outcome,
        "first_attempt_accepted": outcome == "accepted" and len(attempts) == 1,
        "tokens_complete": complete,
    }
    LOG.parent.mkdir(parents=True, exist_ok=True)
    with LOG.open("a+") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        f.seek(0)
        if any(r.get("attempts", [{}])[0].get("run") == first for r in read_log(f)):
            print(f"already recorded: {first}")
            return
        f.write(json.dumps(line) + "\n")
        f.flush()
        os.fsync(f.fileno())
    print(json.dumps(line))


def since(days):
    return (
        (datetime.now(timezone.utc) - timedelta(days=days)).strftime("%Y-%m-%d")
        if days
        else ""
    )


def report(days):
    start, rows = since(days), {}
    log = load_log()
    for r in log:
        if r.get("date", "") >= start:
            rows.setdefault((r.get("kind"), r.get("start_tier")), []).append(r)
    print(
        f"{'kind':8} {'tier':9} {'steps':>5} {'first_ok':>8} {'accepted':>8} {'escalated':>9} {'median_tokens':>13}"
    )
    for (kind, tier), steps in sorted(
        rows.items(), key=lambda kv: (str(kv[0][0]), str(kv[0][1]))
    ):
        n = len(steps)
        first = sum(1 for s in steps if s.get("first_attempt_accepted"))
        acc = [s for s in steps if s.get("outcome") == "accepted"]
        sums = [
            sum(a.get("tokens", 0) for a in s.get("attempts", []))
            for s in acc
            if s.get("tokens_complete")
        ]
        esc = sum(
            1
            for s in steps
            if any(
                TIERS.index(a["tier"]) > TIERS.index(tier)
                for a in s.get("attempts", [])
                if a.get("tier") in TIERS and tier in TIERS
            )
        )
        med = f"{statistics.median(sums):g}" if sums else "-"
        print(
            f"{kind:8} {tier:9} {n:>5} {first * 100 // n:>7}% {len(acc) * 100 // n:>7}% {esc:>9} {med:>13}"
        )
    covered = {a.get("run") for r in log for a in r.get("attempts", [])}
    cutoff = (
        datetime.strptime(start, "%Y-%m-%d").replace(tzinfo=timezone.utc).timestamp()
        * 1000
        if start
        else 0
    )
    uncovered = sum(
        1
        for r, x in all_runs().items()
        if (x.get("request") or {}).get("kind") == "implement"
        and x.get("tier") in TIERS
        and (x.get("created_at") or 0) >= cutoff
        and r not in covered
    )
    print(f"uncovered tiered runs: {uncovered}")


def suggest(kind, tier):
    log = load_log()
    light = [r for r in log if r.get("kind") == kind and r.get("start_tier") == "light"]
    if tier != "standard":
        print(tier)
        return
    if len(light) < 2:
        print("standard no history")
        return
    accepted = [r for r in light if r.get("first_attempt_accepted")]
    start = since(CAPABILITY_DAYS)
    capability = [
        r
        for r in log
        if r.get("kind") in (kind, "unknown")
        and r.get("start_tier") == "light"
        and r.get("class") == "capability"
        and r.get("date", "") >= start
    ]
    if len(accepted) >= 2 and not capability:
        print("light")
        for r in accepted[-2:]:
            print(json.dumps(r))
    else:
        print("standard")
        for r in capability[-1:]:
            print(json.dumps(r))


def main():
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    sub = ap.add_subparsers(dest="cmd", required=True)
    rec = sub.add_parser("record")
    rec.add_argument("run_id")
    rec.add_argument("--outcome", required=True, choices=("accepted", "rejected"))
    rep = sub.add_parser("report")
    rep.add_argument("--days", type=int, default=0)
    sug = sub.add_parser("suggest")
    sug.add_argument("kind")
    sug.add_argument("tier", choices=TIERS)
    a = ap.parse_args()
    if a.cmd == "record":
        record(a.run_id, a.outcome)
    elif a.cmd == "report":
        report(a.days)
    else:
        suggest(a.kind, a.tier)


if __name__ == "__main__":
    main()
