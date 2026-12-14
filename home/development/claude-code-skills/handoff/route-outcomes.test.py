#!/usr/bin/env python3
"""Tests for route-outcomes.py (#3686). Run: python3 -I route-outcomes.test.py"""

import json
import os
import subprocess
import sys
import tempfile
import time
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

SCRIPT = Path(__file__).resolve().with_name("route-outcomes.py")
KEYS = {
    "date",
    "issue",
    "kind",
    "start_tier",
    "attempts",
    "class",
    "outcome",
    "first_attempt_accepted",
    "tokens_complete",
}
ATTEMPT_KEYS = {"run", "tier", "backend", "model", "effort", "state", "tokens"}
NOW_MS = int(time.time() * 1000)


class Env:
    def __init__(self, tmp):
        self.tmp = Path(tmp)
        self.store = self.tmp / "runs"
        self.store.mkdir()
        self.log = self.tmp / "state" / "outcomes.jsonl"
        self.repo = self.tmp / "repo"
        self.repo.mkdir()
        subprocess.run(
            ["git", "init", "-q", "-b", "feat/42-x", str(self.repo)], check=True
        )
        self.tick = 0

    def run(
        self,
        kind="implement",
        role="worker",
        tier="light",
        esc=None,
        model="gpt-6-luna",
        effort="low",
        state="succeeded",
        tokens=1000,
        files=("a.nix",),
        final=None,
        result=True,
        backend="codex",
    ):
        rid = str(uuid.uuid4())
        self.tick += 1
        meta = {
            "run_id": rid,
            "request": {
                "backend": backend,
                "kind": kind,
                "role": role,
                "cwd": str(self.repo),
                "timeout_s": 1800,
            },
            "tier": tier,
            "escalated_from": esc,
            "model": model,
            "effort": effort,
            "state": state,
            "created_at": NOW_MS - 3_600_000 + self.tick * 1000,
        }
        if result:
            usage = {"input_tokens": 1, "output_tokens": 1}
            if tokens is not None:
                usage["total_tokens"] = tokens
            meta["result"] = {
                "usage": usage,
                "changed_files": [{"status": "M", "path": p} for p in files],
                "tool_calls": 3,
            }
        d = self.store / rid
        d.mkdir()
        (d / "meta.json").write_text(json.dumps(meta))
        if final is not None:
            (d / "final.md").write_text(final)
        return rid

    def cli(self, *args):
        env = {
            "PATH": os.environ["PATH"],
            "HOME": str(self.tmp),
            "AGENT_MCP_RUNS": str(self.store),
            "ROUTE_OUTCOMES_LOG": str(self.log),
        }
        return subprocess.run(
            [sys.executable, "-I", str(SCRIPT), *args],
            env=env,
            capture_output=True,
            text=True,
        )

    def lines(self):
        if not self.log.exists():
            return []
        return [json.loads(x) for x in self.log.read_text().splitlines() if x.strip()]

    def write_lines(self, rows):
        self.log.parent.mkdir(parents=True, exist_ok=True)
        with self.log.open("a") as f:
            for r in rows:
                f.write(json.dumps(r) + "\n")


def day(days_ago):
    return (datetime.now(timezone.utc) - timedelta(days=days_ago)).strftime("%Y-%m-%d")


def logged(
    kind="nix",
    tier="light",
    outcome="accepted",
    first=True,
    cls=None,
    days_ago=1,
    tokens=100,
    complete=True,
    n=1,
):
    runs = [
        {
            "run": str(uuid.uuid4()),
            "tier": tier,
            "backend": "codex",
            "model": "m",
            "effort": "low",
            "state": "succeeded",
            "tokens": tokens,
        }
        for _ in range(n)
    ]
    return {
        "date": day(days_ago),
        "issue": 1,
        "kind": kind,
        "start_tier": tier,
        "attempts": runs,
        "class": cls,
        "outcome": outcome,
        "first_attempt_accepted": first,
        "tokens_complete": complete,
    }


CASES = []


def case(fn):
    CASES.append(fn)
    return fn


def check_shape(rows):
    for r in rows:
        assert set(r) == KEYS, sorted(r)
        for a in r["attempts"]:
            assert set(a) == ATTEMPT_KEYS, sorted(a)


@case
def first_attempt_accept(e):
    rid = e.run(files=("a.nix", "b.nix", "c.md"))
    p = e.cli("record", rid, "--outcome", "accepted")
    assert p.returncode == 0, p.stderr
    [r] = e.lines()
    check_shape([r])
    assert (
        r["first_attempt_accepted"] is True and r["issue"] == 42 and r["kind"] == "nix"
    ), r
    assert (
        r["start_tier"] == "light"
        and r["tokens_complete"] is True
        and r["class"] is None
    ), r
    assert r["attempts"][0]["run"] == rid and r["attempts"][0]["tokens"] == 1000, r


@case
def escalated_step(e):
    first = e.run(state="failed")
    resume = e.run(esc=first, state="failed")
    e.run(
        kind="ask",
        role="explorer",
        tier=None,
        esc=first,
        final="capability: the model looped",
    )
    last = e.run(tier="standard", esc=first, model="gpt-6.2-sol", effort="medium")
    assert e.cli("record", last, "--outcome", "accepted").returncode == 0
    [r] = e.lines()
    assert [a["run"] for a in r["attempts"]] == [first, resume, last], r
    assert r["class"] == "capability" and r["start_tier"] == "light", r
    assert r["first_attempt_accepted"] is False and r["outcome"] == "accepted", r
    assert [a["tier"] for a in r["attempts"]] == ["light", "light", "standard"], r


@case
def chained_step(e):
    # Older ladders named the previous retry, not the first run.
    first = e.run(state="failed")
    mid = e.run(esc=first, state="failed")
    last = e.run(tier="standard", esc=mid)
    assert e.cli("record", last, "--outcome", "accepted").returncode == 0
    [r] = e.lines()
    assert [a["run"] for a in r["attempts"]] == [first, mid, last], r


@case
def missing_ancestor(e):
    first = e.run(state="failed")
    retry = e.run(tier="standard", esc=first)
    (e.store / first / "meta.json").unlink()
    p = e.cli("record", retry, "--outcome", "accepted")
    assert p.returncode == 1 and e.lines() == [], (p.returncode, p.stdout)


@case
def report_median_and_escalation(e):
    up = logged(tokens=50)
    up["attempts"].append(dict(up["attempts"][0], tier="standard", tokens=51))
    e.write_lines([logged(tokens=100), up])
    out = e.cli("report").stdout.split()
    i = out.index("nix")
    assert out[i + 5 : i + 7] == ["1", "100.5"], out


@case
def unreadable_log(e):
    e.log.mkdir(parents=True)  # a directory: exists but cannot be read as a file
    for args in (("report",), ("suggest", "nix", "standard")):
        assert e.cli(*args).returncode == 1, args


@case
def rejected_after_triage(e):
    first = e.run(state="failed")
    tri = e.run(
        kind="ask",
        role="explorer",
        tier=None,
        esc=first,
        final="plan-gap step 2 unclear",
    )
    assert e.cli("record", tri, "--outcome", "rejected").returncode == 0
    [r] = e.lines()
    assert r["outcome"] == "rejected" and r["class"] == "plan-gap", r
    assert [a["run"] for a in r["attempts"]] == [first], r


@case
def triage_without_final(e):
    first = e.run(state="failed")
    e.run(kind="ask", role="explorer", tier=None, esc=first, final=None)
    assert e.cli("record", first, "--outcome", "rejected").returncode == 0
    assert e.lines()[0]["class"] is None


@case
def admission_refusal(e):
    rid = e.run(tier=None, result=False, state="failed")
    p = e.cli("record", rid, "--outcome", "rejected")
    assert p.returncode == 1 and e.lines() == [], (p.returncode, p.stderr)


@case
def no_duplicates(e):
    rid = e.run()
    assert e.cli("record", rid, "--outcome", "accepted").returncode == 0
    assert e.cli("record", rid, "--outcome", "accepted").returncode == 0
    rid2 = e.run()
    env = {
        "PATH": os.environ["PATH"],
        "HOME": str(e.tmp),
        "AGENT_MCP_RUNS": str(e.store),
        "ROUTE_OUTCOMES_LOG": str(e.log),
    }
    cmd = [sys.executable, "-I", str(SCRIPT), "record", rid2, "--outcome", "accepted"]
    procs = [
        subprocess.Popen(
            cmd, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
        )
        for _ in range(4)
    ]
    for p in procs:
        assert p.wait() == 0
    firsts = [r["attempts"][0]["run"] for r in e.lines()]
    assert sorted(firsts) == sorted([rid, rid2]), firsts
    check_shape(e.lines())


@case
def missing_run(e):
    p = e.cli("record", str(uuid.uuid4()), "--outcome", "accepted")
    assert p.returncode == 1 and e.lines() == [], p.returncode
    p = e.cli("record", "../etc", "--outcome", "accepted")
    assert p.returncode == 1 and e.lines() == [], p.returncode


@case
def secrets_stay_out(e):
    first = e.run(
        model="SECRET-M with spaces",
        effort="SECRET-E;rm",
        state="failed",
        files=("SECRET-P/a.nix",),
    )
    e.run(
        kind="ask",
        role="explorer",
        tier=None,
        esc=first,
        final="environment SECRET-A token=abc",
    )
    assert e.cli("record", first, "--outcome", "rejected").returncode == 0
    text = e.log.read_text()
    assert "SECRET" not in text, text
    [r] = e.lines()
    assert (
        r["attempts"][0]["model"] == "unknown"
        and r["attempts"][0]["effort"] == "unknown"
    ), r
    assert r["class"] == "environment", r


@case
def missing_tokens(e):
    rid = e.run(tokens=None)
    assert e.cli("record", rid, "--outcome", "accepted").returncode == 0
    [r] = e.lines()
    assert r["tokens_complete"] is False and r["attempts"][0]["tokens"] == 0, r


@case
def kinds(e):
    for files, want in [
        (("a.sh", "b.bash"), "shell"),
        (("a.py",), "python"),
        (("a.mjs", "b.ts"), "js"),
        (("a.md",), "docs"),
        (("a.toml",), "other"),
        (("a.nix", "b.md"), "mixed"),
    ]:
        rid = e.run(files=files)
        assert e.cli("record", rid, "--outcome", "accepted").returncode == 0
        assert e.lines()[-1]["kind"] == want, (files, e.lines()[-1]["kind"])


@case
def report(e):
    e.write_lines(
        [
            logged(tokens=100),
            logged(tokens=200),
            logged(first=False, tokens=150, n=2),  # accepted, multi-attempt: 300
            logged(outcome="rejected", first=False, tokens=9999),
            logged(tokens=7777, complete=False),
            logged(kind="shell", tier="standard"),
            logged(days_ago=40, tokens=5),  # outside --days 28
        ]
    )
    p = e.cli("report", "--days", "28")
    assert p.returncode == 0, p.stderr
    rows = {
        tuple(ln.split()[:2]): ln.split()
        for ln in p.stdout.splitlines()
        if ln.startswith(("nix", "shell"))
    }
    nix = rows[("nix", "light")]
    # kind tier steps first_ok accepted median
    assert nix[2:7] == ["5", "60%", "80%", "0", "200"], nix
    assert rows[("shell", "standard")][2] == "1", rows
    assert "uncovered tiered runs: 0" in p.stdout, p.stdout
    rid = e.run()
    p = e.cli("report", "--days", "28")
    assert "uncovered tiered runs: 1" in p.stdout, p.stdout
    e.cli("record", rid, "--outcome", "accepted")
    assert "uncovered tiered runs: 0" in e.cli("report", "--days", "28").stdout


@case
def suggest(e):
    a = logged()
    e.write_lines([a])
    p = e.cli("suggest", "nix", "standard")
    assert p.stdout.split()[:3] == ["standard", "no", "history"], p.stdout
    b = logged()
    e.write_lines([b])
    p = e.cli("suggest", "nix", "standard")
    out = p.stdout.splitlines()
    assert out[0] == "light", p.stdout
    assert (
        a["attempts"][0]["run"] in p.stdout and b["attempts"][0]["run"] in p.stdout
    ), p.stdout
    assert e.cli("suggest", "nix", "heavy").stdout.split()[0] == "heavy"
    assert e.cli("suggest", "nix", "light").stdout.split()[0] == "light"
    assert e.cli("suggest", "shell", "standard").stdout.split()[0] == "standard"


@case
def suggest_capability_window(e):
    e.write_lines(
        [
            logged(),
            logged(),
            logged(outcome="rejected", first=False, cls="capability", days_ago=29),
        ]
    )
    assert e.cli("suggest", "nix", "standard").stdout.split()[0] == "light"
    e.write_lines(
        [logged(outcome="rejected", first=False, cls="capability", days_ago=27)]
    )
    assert e.cli("suggest", "nix", "standard").stdout.split()[0] == "standard"


@case
def capability_without_files(e):
    first = e.run(state="failed", files=())
    e.run(kind="ask", role="explorer", tier=None, esc=first, final="capability")
    assert e.cli("record", first, "--outcome", "rejected").returncode == 0
    assert e.lines()[0]["kind"] == "unknown", e.lines()
    e.write_lines([logged(), logged()])
    assert e.cli("suggest", "nix", "standard").stdout.split()[0] == "standard"


def main():
    failed = 0
    for fn in CASES:
        with tempfile.TemporaryDirectory() as tmp:
            try:
                fn(Env(tmp))
                print(f"ok   {fn.__name__}")
            except Exception as exc:  # noqa: BLE001 - report every case
                failed += 1
                print(f"FAIL {fn.__name__}: {type(exc).__name__}: {exc}")
    print(f"{len(CASES) - failed}/{len(CASES)} passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
