#!/usr/bin/env python3
"""Weekly agent usage review (#3376). Stdlib only; no model is called.

Reads Claude Code transcripts and agent-mcp runs and prints counts keyed by
tool name, Bash family, hook class, backend, kind, state or session id. Never
arguments, paths or result text. Run with `python3 -I scripts/agent-usage.py`.
"""

import argparse
import glob
import importlib.util
import json
import os
import re
import sys
import time
from collections import Counter, defaultdict
from datetime import date
from math import isfinite
from statistics import median

# The helper's file name has a hyphen, so import it by path.
sys.dont_write_bytecode = True  # no __pycache__ beside the scripts
_spec = importlib.util.spec_from_file_location(
    "measure_bash_output",
    os.path.join(os.path.dirname(os.path.abspath(__file__)), "measure-bash-output.py"),
)
_m = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_m)
key, size, stamp = _m.key, _m.size, _m.stamp

# A label is printed only if it is in these sets, so a command or subcommand
# an agent typed can never reach the report.
FIRST = set(
    "git nix gh just nh cat sed head tail grep rg ls find systemctl journalctl curl ssh scp rsync "
    "python3 python jq echo cd sudo docker kubectl nixos-rebuild nixfmt statix deadnix "
    "markdownlint-cli2 mkdir rm cp mv touch chmod tee wc sort uniq xargs awk diff test bash sh "
    "timeout graphify herdr hc codex claude npm cargo make pre-commit agenix readlink stat file "
    "which env printf date sleep tar unzip for while until export set herdr-team herdr-run "
    "agent-run node npx go pgrep pkill ps kill cut hyprctl podman flock command nixarchy "
    "shellcheck omarchy-shell coredumpctl gog time ruff umask".split()
)
SUB = {
    "git": "add branch checkout clone commit diff fetch log merge pull push rebase reset restore "
    "show stash status switch worktree remote tag cherry-pick rev-parse ls-files grep config",
    "nix": "build eval flake develop shell run fmt store path-info log repl hash copy search derivation",
    "gh": "pr issue run api repo workflow release auth",
    "nh": "os home clean search",
}
SUB = {k: set(v.split()) for k, v in SUB.items()}
NAME = re.compile(r"[A-Za-z][A-Za-z0-9_:.-]{0,60}")
# Phrases our hooks print, first match wins.
HOOKS = [
    ("disrupt a host", "bus guard"),
    ("activate a new generation on p510", "p510 guard"),
    ("shared-checkout guard", "worktree guard"),
    # The Read/Glob guard and the Bash read gate print the same graphify text;
    # the error key's tool label (Read vs Bash:cat) tells them apart.
    ("graphify", "graphify gate"),
]
READERS = {"cat", "sed", "head", "tail"}
SESSION = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
TOKEN_KEYS = (
    "input_tokens",
    "output_tokens",
    "cache_creation_input_tokens",
    "cache_read_input_tokens",
)
# Options that take a value, per reader, so the value is not read as a file.
VALUE_OPTS = {
    "head": {"-n", "-c", "--lines", "--bytes"},
    "tail": {"-n", "-c", "--lines", "--bytes"},
    "sed": {"-e", "-f", "--expression", "--file"},
    "cat": set(),
}
SHELL_META = set("$`*?[]{}~<>|;&()")


def read_operands(cmd, cwd):
    """Files a plain cat/sed/head/tail reads, or [] for anything else."""
    import shlex

    try:
        segs = re.split(r"&&", cmd.split("\n", 1)[0])
        while len(segs) > 1 and re.fullmatch(r"\s*cd\s+\S+\s*", segs[0]):
            d = shlex.split(segs.pop(0))[1]
            if SHELL_META & set(d):
                return []
            cwd = os.path.join(cwd, d) if cwd else d
        words = shlex.split(
            re.split(r"\|\||[|;]", "&&".join(segs), maxsplit=1)[0].split("&&")[0],
            comments=True,
        )
    except (ValueError, IndexError):
        return []
    tool = os.path.basename(words[0]) if words else ""
    if tool not in VALUE_OPTS:
        return []
    ops, skip = [], False
    script = tool == "sed"  # sed's first operand is its script, unless -e/-f gave one
    for w in words[1:]:
        if skip:
            skip = False
            continue
        if w.startswith("-") and w != "-":
            skip = w in VALUE_OPTS[tool]
            if tool == "sed" and w in VALUE_OPTS["sed"]:
                script = False
            continue
        if script:
            script = False
            continue
        if w == "-":  # standard input, not a file
            continue
        if re.fullmatch(r"2>>?(&1|/dev/null)?", w):  # stderr redirect, not an operand
            skip = w in ("2>", "2>>")
            continue
        if SHELL_META & set(w):
            return []
        ops.append(os.path.normpath(os.path.join(cwd, w)) if cwd else w)
    return ops


SIGNALS = [
    ("tools", "Output tokens by tool"),
    ("errors", "Errors"),
    ("retries", "Retries"),
    ("rereads", "Re-reads"),
    ("sessions", "Top sessions by tokens"),
]


def recipes(justfile):
    try:
        with open(justfile, encoding="utf-8", errors="ignore") as fh:
            text = fh.read()
    except OSError:
        return set()
    return set(re.findall(r"^([a-z][a-z0-9_-]*)(?![\w-])(?!\s*:?=)[^\n]*:", text, re.M))


ASSIGN = re.compile(r"\s*(?:(?:[A-Za-z_][A-Za-z0-9_]*=\S*|cd\s+\S+\s*(?:&&|;))\s*)+")


def family(cmd, subs):
    # VAR=value and `cd dir &&` prefixes would otherwise hide the command itself.
    m = ASSIGN.match(cmd)
    words = key(cmd[m.end() :] if m else cmd).split()
    if words[0] not in FIRST:
        return "other"
    if len(words) == 2 and words[1] in subs.get(words[0], ()):
        return " ".join(words)
    return words[0]


def classify(text):
    # The harness wraps refusals in <tool_use_error>; real hook denials carry it.
    text = text.strip().removeprefix("<tool_use_error>").strip()
    if text.startswith("PreToolUse:") and "hook error" in text[:80]:
        return next(("hook " + c for p, c in HOOKS if p in text), "other hook")
    if "Permission" in text[:100]:
        return "permission denial"
    m = re.match(r"Exit code (\d{1,3})\b", text)
    return f"exit {m.group(1)}" if m else "other"


def scan(path, cutoff, subs, S):
    sid = None  # the record's own id; a file name can be anything
    calls, errs, reads, usage, pending = {}, set(), Counter(), {}, {}
    with open(path, encoding="utf-8", errors="ignore") as fh:
        for line in fh:
            try:
                e = json.loads(line)
            except ValueError:
                continue
            if not isinstance(e, dict) or stamp(e) < cutoff:
                continue
            if sid is None and SESSION.fullmatch(str(e.get("sessionId", ""))):
                sid = e["sessionId"]
            msg = e.get("message")
            if not isinstance(msg, dict):
                continue
            u = msg.get("usage")
            if isinstance(u, dict):
                mid = msg.get("id")
                usage[mid if isinstance(mid, str) else len(usage)] = sum(
                    u[k] for k in TOKEN_KEYS if isinstance(u.get(k), int)
                )
            content = msg.get("content")
            if not isinstance(content, list):
                continue
            for b in content:
                if not isinstance(b, dict):
                    continue
                if b.get("type") == "tool_use":
                    name = b.get("name")
                    inp = b.get("input") if isinstance(b.get("input"), dict) else {}
                    if not isinstance(name, str) or not NAME.fullmatch(name):
                        name = "other"
                    paths = []
                    if name == "Bash" and isinstance(inp.get("command"), str):
                        cmd = inp["command"]
                        label = "Bash:" + family(cmd, subs)
                        cwd = e.get("cwd") if isinstance(e.get("cwd"), str) else ""
                        paths = [("Bash", f) for f in read_operands(cmd, cwd)]
                    else:
                        label = name
                        if name == "Read" and isinstance(inp.get("file_path"), str):
                            paths = [("Read", inp["file_path"])]
                    if isinstance(b.get("id"), str):
                        calls[b["id"]] = label
                        pending[b["id"]] = paths
                    S["tools"][label][1] += 1
                    if label in errs:
                        S["retries"][label][0] += 1
                    errs = set()
                elif (
                    b.get("type") == "tool_result"
                    and isinstance(b.get("tool_use_id"), str)
                    and b["tool_use_id"] in calls
                ):
                    label = calls[b["tool_use_id"]]
                    try:
                        S["tools"][label][0] += size(b.get("content")) / 4
                    except (TypeError, ValueError):
                        continue  # a malformed result must not cost the whole report
                    content = b.get("content")
                    if b.get("is_error") is not True:
                        for path_ in pending.pop(b["tool_use_id"], []):
                            reads[path_] += 1
                    else:
                        if isinstance(content, str):
                            text = content
                        elif isinstance(content, list):
                            text = " ".join(
                                x["text"]
                                for x in content
                                if isinstance(x, dict)
                                and isinstance(x.get("text"), str)
                            )
                        else:
                            text = ""
                        S["errors"][f"{label}: {classify(text)}"][0] += 1
                        errs.add(label)
    for (tool, _), n in reads.items():
        if n >= 3:
            S["rereads"][tool][0] += 1
    if usage:
        S["sessions"][sid or "unknown"][0] += sum(usage.values())


def numeric(value):
    return type(value) is int or (type(value) is float and isfinite(value))


def scan_runs(runs, cutoff):
    R = defaultdict(lambda: defaultdict(float))
    routing = defaultdict(
        lambda: {"runs": 0, "succeeded": 0, "tokens": [], "minutes": []}
    )
    for f in glob.glob(os.path.join(os.path.expanduser(runs), "*", "meta.json")):
        try:
            with open(f, encoding="utf-8") as fh:
                m = json.load(fh)
            if m["created_at"] / 1000 < cutoff:
                continue
        except (OSError, ValueError, KeyError, TypeError):
            continue
        req = m.get("request") if isinstance(m.get("request"), dict) else {}
        part = [
            x if isinstance(x, str) and NAME.fullmatch(x) else "other"
            for x in (req.get("backend"), req.get("kind"))
        ]
        r = R["/".join(part)]
        r["runs"] += 1
        state = m.get("state")
        if state in ("failed", "timed_out", "cancelled"):
            r[state] += 1
        if state in ("failed", "timed_out"):
            try:
                r["minutes"] += (m["finished_at"] - m["started_at"]) / 60000
            except (KeyError, TypeError):
                pass
        res = m.get("result") if isinstance(m.get("result"), dict) else {}
        usage = res.get("usage") if isinstance(res.get("usage"), dict) else {}
        tokens = usage.get("total_tokens")
        if isinstance(tokens, (int, float)):
            r["tokens"] += tokens

        tier = m.get("tier", "none")
        if not isinstance(tier, str) or not NAME.fullmatch(tier):
            tier = "other"
        route = routing["/".join([tier, *part])]
        route["runs"] += 1
        verdict = m.get("verdict")
        if not isinstance(verdict, dict) or verdict.get("status") != "succeeded":
            continue
        route["succeeded"] += 1
        if numeric(tokens):
            route["tokens"].append(tokens)
        start, finish = m.get("started_at"), m.get("finished_at")
        if numeric(start) and numeric(finish):
            route["minutes"].append((finish - start) / 60000)
    for route in routing.values():
        for metric in ("tokens", "minutes"):
            samples = route[metric]
            route[metric] = median(samples) if samples else None
    return {k: dict(v) for k, v in R.items()}, dict(routing)


def top(sig):
    return sorted(sig.items(), key=lambda kv: (-kv[1][0], kv[0]))[:5]


def flagged(cur, prev, sigkey):
    total = sum(v[0] for v in cur.values())
    prev_top = {k for k, _ in top(prev.get(sigkey, {}))}
    return {
        k
        for k, (v, ev) in top(cur)
        if k in prev_top and ((total > 0 and v * 10 >= total) or ev >= 10)
    }


def runs_sig(runs):
    """Delegated runs as a signal: minutes lost, and failed or timed-out runs."""
    return {
        k: [r.get("minutes", 0), r.get("failed", 0) + r.get("timed_out", 0)]
        for k, r in runs.items()
    }


def all_flags(cur, prev):
    n = sum(len(flagged(cur[k], prev, k)) for k, _ in SIGNALS)
    return n + len(
        flagged(runs_sig(cur["runs"]), {"runs": runs_sig(prev.get("runs", {}))}, "runs")
    )


def render(cur, prev, day, files, calls, nflag):
    out = [f"# Agent usage review {day}", ""]
    out.append(f"{files} transcripts, {calls} tool calls, {nflag} flagged.")
    if files and not calls:
        out.append("No tool calls in the window.")
    for sk, title in SIGNALS:
        sig = cur[sk]
        total = sum(v[0] for v in sig.values())
        fl = flagged(sig, prev, sk)
        out += ["", f"## {title}", ""]
        for k, (v, _) in top(sig):
            old = prev.get(sk, {}).get(k)
            chg = "new" if old is None else f"{v - old[0]:+.0f}"
            out.append(
                f"- {k}: {v:.0f} ({v / total if total else 0:.0%}, {chg}){' FLAGGED' if k in fl else ''}"
            )
        if not sig:
            out.append("- none")
    out += ["", "## Delegated runs", ""]
    sig, old = runs_sig(cur["runs"]), runs_sig(prev.get("runs", {}))
    fl = flagged(sig, {"runs": old}, "runs")
    # Same ranking as flagged() and the notice count.
    runs = [(k, cur["runs"][k]) for k, _ in top(sig)]
    for k, r in runs:
        chg = "new" if k not in old else f"{sig[k][0] - old[k][0]:+.0f}"
        out.append(
            f"- {k}: runs {r['runs']:.0f}, failed {r.get('failed', 0):.0f}, timed out {r.get('timed_out', 0):.0f}, "
            f"cancelled {r.get('cancelled', 0):.0f}, {r.get('minutes', 0):.0f} min lost ({chg}), "
            f"{r.get('tokens', 0):.0f} tokens{' FLAGGED' if k in fl else ''}"
        )
    if not runs:
        out.append("- none")
    out += ["", "## Routing", ""]
    routing = cur.get("routing", {})
    old_routing = prev.get("routing", {})
    for k, r in sorted(routing.items(), key=lambda kv: (-kv[1]["runs"], kv[0])):
        tokens, minutes = r["tokens"], r["minutes"]
        old = old_routing.get(k)
        if old is None:
            change = "new"
        elif tokens is None or old["tokens"] is None:
            change = "n/a"
        else:
            change = f"{tokens - old['tokens']:+.1f}"
        token_text = "n/a" if tokens is None else f"{tokens:.1f}"
        minute_text = "n/a" if minutes is None else f"{minutes:.2f}"
        out.append(
            f"- {k}: runs {r['runs']}, succeeded {r['succeeded']} ({r['succeeded'] / r['runs']:.0%}), "
            f"median tokens {token_text} ({change}), median minutes {minute_text}"
        )
    if not routing:
        out.append("- none")
    out += [
        "",
        "Escalations, acceptance and rework are not in the run records; judge them from the PRs.",
    ]
    return "\n".join(out) + "\n"


def write(path, text, d):
    os.makedirs(d, mode=0o700, exist_ok=True)
    os.chmod(d, 0o700)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    os.fchmod(fd, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write(text)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--days", type=int, default=7)
    ap.add_argument("--glob", default="~/.claude/projects/*/*.jsonl")
    ap.add_argument("--runs", default="~/.local/state/agent-mcp/runs")
    ap.add_argument("--state", default="~/.local/state/agent-usage")
    # The repo's own Justfile, wherever the script is run from.
    ap.add_argument(
        "--justfile",
        default=os.path.join(
            os.path.dirname(os.path.abspath(__file__)), "..", "Justfile"
        ),
    )
    ap.add_argument("--bus-module")
    ap.add_argument("--stdout", action="store_true")
    ap.add_argument("--no-post", action="store_true")
    a = ap.parse_args()

    now = time.time()
    cutoff = now - a.days * 86400
    subs = dict(SUB, just=recipes(a.justfile))
    S = {k: defaultdict(lambda: [0, 0]) for k, _ in SIGNALS}
    files = unreadable = 0
    for p in glob.glob(os.path.expanduser(a.glob)):
        try:
            if os.path.getmtime(p) >= cutoff:
                files += 1
                scan(p, cutoff, subs, S)
        except OSError:  # never print the path: it names a project
            unreadable += 1
    if unreadable:
        print(f"agent-usage: {unreadable} transcripts unreadable", file=sys.stderr)
    # Count signals report events equal to their value.
    for k in ("errors", "retries", "rereads"):
        for v in S[k].values():
            v[1] = v[0]
    S["tools"] = {k: list(v) for k, v in S["tools"].items()}
    cur = {k: {n: list(v) for n, v in S[k].items()} for k in S}
    cur["runs"], cur["routing"] = scan_runs(a.runs, cutoff)
    calls = sum(v[1] for v in cur["tools"].values())

    day = date.today().isoformat()
    state = os.path.expanduser(a.state)
    snaps = sorted(
        f
        for f in glob.glob(os.path.join(state, "????-??-??.json"))
        if os.path.basename(f) < day + ".json"
    )
    prev = {}
    if snaps:
        try:
            with open(snaps[-1], encoding="utf-8") as fh:
                prev = json.load(fh)
        except (OSError, ValueError):
            pass
    nflag = all_flags(cur, prev)
    report = render(cur, prev, day, files, calls, nflag)
    if a.stdout:
        print(report, end="")
        return 0
    try:
        write(os.path.join(state, f"report-{day}.md"), report, state)
        write(
            os.path.join(state, f"{day}.json"),
            json.dumps(cur, indent=1, sort_keys=True),
            state,
        )
    except OSError as e:
        print(
            f"agent-usage: cannot write the report ({type(e).__name__})",
            file=sys.stderr,
        )
        return 1
    if not a.no_post:
        try:
            os.environ["AGENT_BUS_NAME"] = (
                "agent-usage"  # never another agent's identity
            )
            if a.bus_module:
                sys.path.insert(0, a.bus_module)
            import logging

            from agent_bus_mcp import post

            # The bus module logs every request URL at INFO; keep it off stderr.
            logging.getLogger("httpx").setLevel(logging.WARNING)

            post(room="#agents", text=f"agent-usage: report-{day}.md, {nflag} flagged")
        except (
            Exception
        ) as e:  # the exception text may carry the notice, so print only its type
            print(f"agent-usage: post failed ({type(e).__name__})", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
