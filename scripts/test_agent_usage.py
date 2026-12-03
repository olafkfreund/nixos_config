"""Tests for agent-usage.py (#3376). Run: python3 -I scripts/test_agent_usage.py"""

import importlib.util
import json
import os
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from datetime import date, datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "agent-usage.py")
sys.dont_write_bytecode = True  # no __pycache__ beside the scripts
_spec = importlib.util.spec_from_file_location("agent_usage", SCRIPT)
au = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(au)

TODAY = date.today().isoformat()
BIG = "00000000-0000-4000-8000-000000000b16"
SMALL = "00000000-0000-4000-8000-0000000005aa"
NOW = datetime.now(timezone.utc).isoformat()
# The fake bus records the posted text and, when asked, fails with it in the message.
FAKE_BUS = """
import os
def post(room=None, text=""):
    with open(os.environ["FAKE_POSTS"], "a") as f:
        f.write(text + "\\n")
    with open(os.environ["FAKE_POSTS"] + ".meta", "a") as f:
        f.write(f"{room} {os.environ.get('AGENT_BUS_NAME')}\\n")
    if os.environ.get("FAKE_FAIL"):
        raise RuntimeError("resultcanary " + text)
"""


def use(i, name, **inp):
    return {
        "timestamp": NOW,
        "cwd": "/cwdcanary",
        "message": {
            "content": [{"type": "tool_use", "id": i, "name": name, "input": inp}]
        },
    }


def res(i, text="", err=False):
    return {
        "timestamp": NOW,
        "message": {
            "content": [
                {
                    "type": "tool_result",
                    "tool_use_id": i,
                    "content": text,
                    "is_error": err,
                }
            ]
        },
    }


def bash(i, cmd, text="ok", err=False):
    return [use(i, "Bash", command=cmd), res(i, text, err)]


class Env:
    def __init__(self, test):
        self.d = tempfile.mkdtemp()
        test.addCleanup(lambda: __import__("shutil").rmtree(self.d, ignore_errors=True))
        self.state = os.path.join(self.d, "state")
        self.runs = os.path.join(self.d, "runs")
        os.makedirs(os.path.join(self.d, "proj"))
        os.makedirs(os.path.join(self.d, "bus"))
        with open(os.path.join(self.d, "bus", "agent_bus_mcp.py"), "w") as f:
            f.write(FAKE_BUS)
        with open(os.path.join(self.d, "Justfile"), "w") as f:
            f.write("realrecipe:\n\techo hi\n")
        self.posts = os.path.join(self.d, "posts")

    def session(self, name, entries, age_days=0):
        p = os.path.join(self.d, "proj", name + ".jsonl")
        with open(p, "w") as f:
            f.writelines(json.dumps(e) + "\n" for e in entries)
        t = time.time() - age_days * 86400
        os.utime(p, (t, t))

    def meta(self, name, **fields):
        directory = os.path.join(self.runs, name)
        os.makedirs(directory)
        record = {
            "created_at": int(time.time() * 1000),
            "request": {"backend": "codex", "kind": "implement"},
            **fields,
        }
        with open(os.path.join(directory, "meta.json"), "w") as f:
            json.dump(record, f)

    def run(self, *args, fail=False):
        env = {"FAKE_POSTS": self.posts, **({"FAKE_FAIL": "1"} if fail else {})}
        return subprocess.run(
            [
                sys.executable,
                "-I",
                SCRIPT,
                "--glob",
                os.path.join(self.d, "proj", "*.jsonl"),
                "--runs",
                self.runs,
                "--state",
                self.state,
                "--justfile",
                os.path.join(self.d, "Justfile"),
                "--bus-module",
                os.path.join(self.d, "bus"),
                *args,
            ],
            capture_output=True,
            text=True,
            env=env,
        )

    def data(self):
        with open(os.path.join(self.state, TODAY + ".json")) as f:
            return json.load(f)

    def report(self):
        with open(os.path.join(self.state, f"report-{TODAY}.md")) as f:
            return f.read()

    def posted(self):
        if not os.path.exists(self.posts):
            return ""
        with open(self.posts) as f:
            return f.read()


class T(unittest.TestCase):
    def test_a_canary(self):
        e = Env(self)
        e.session(
            "cwdcanary",
            [
                *bash("1", "privatecmdcanary argcanary", "resultcanary"),
                *bash("2", "just recipecanary argcanary"),
                *bash("3", "git subcanary argcanary"),
                *bash("4", "cat /pathcanary/file"),
                use("5", "Read", file_path="/pathcanary/file"),
                res("5", "resultcanary", True),
            ],
        )
        outs = []
        for fail in (False, True):
            r = e.run(fail=fail)
            self.assertEqual(r.returncode, 0, r.stderr)
            outs += [r.stdout, r.stderr]
        r = e.run("--stdout")
        outs += [r.stdout, r.stderr, e.report(), json.dumps(e.data()), e.posted()]
        for text in outs:
            for c in (
                "privatecmdcanary",
                "recipecanary",
                "subcanary",
                "argcanary",
                "pathcanary",
                "resultcanary",
                "cwdcanary",
            ):
                self.assertNotIn(c, text)
        self.assertIn("Bash:other", e.data()["tools"])
        self.assertIn("Bash:just", e.data()["tools"])
        self.assertIn(
            "post failed",
            subprocess.run(
                [
                    sys.executable,
                    "-I",
                    SCRIPT,
                    "--glob",
                    os.path.join(e.d, "proj", "*.jsonl"),
                    "--runs",
                    e.runs,
                    "--state",
                    e.state,
                    "--bus-module",
                    os.path.join(e.d, "bus"),
                ],
                capture_output=True,
                text=True,
                env={"FAKE_POSTS": e.posts, "FAKE_FAIL": "1"},
            ).stderr,
        )

    def test_b_errors(self):
        e = Env(self)
        hook = "PreToolUse:Bash hook error: "
        texts = [
            hook + "this would disrupt a host",
            hook + "deploy guard: activate a new generation on p510",
            "<tool_use_error>" + hook + "shared-checkout guard: x</tool_use_error>",
            hook + "graphify query first",
            hook + "something new",
            "Permission to use Bash has been denied",
            "Exit code 2\nboom",
        ]
        entries = []
        for n, t in enumerate(texts):
            entries += bash(str(n), "echo x", t, True)
            entries += bash("ok" + str(n), "ls")  # intervening call so no retry noise
        e.session("s", entries)
        self.assertEqual(e.run().returncode, 0)
        want = {
            f"Bash:echo: {k}"
            for k in (
                "hook bus guard",
                "hook p510 guard",
                "hook worktree guard",
                "hook graphify gate",
                "other hook",
                "permission denial",
                "exit 2",
            )
        }
        self.assertEqual(set(e.data()["errors"]), want)

    def retries(self, entries_by_session):
        e = Env(self)
        for n, ent in entries_by_session.items():
            e.session(n, ent)
        e.run()
        return e.data()["retries"]

    def test_c_retries_rereads(self):
        err = bash("a", "echo x", "Exit code 1", True)
        self.assertEqual(
            self.retries({"s": err + bash("b", "echo y")}), {"Bash:echo": [1, 1]}
        )
        self.assertEqual(
            self.retries(
                {
                    "s": err
                    + [use("c", "Read", file_path="/p"), res("c")]
                    + bash("b", "echo y")
                }
            ),
            {},
        )
        self.assertEqual(self.retries({"s": err, "t": bash("b", "echo y")}), {})
        self.assertEqual(self.retries({"s": err + bash("b", "ls")}), {})
        reads = lambda p, n, k: [  # noqa: E731
            x
            for i in range(n)
            for x in (
                [use(f"{k}r{i}", "Read", file_path=p), res(f"{k}r{i}")]
                + bash(f"{k}b{i}", "cat " + p)
            )
        ]
        e = Env(self)
        e.session("s", reads("/p", 3, "x"))
        e.run()
        self.assertEqual(e.data()["rereads"], {"Read": [1, 1], "Bash": [1, 1]})
        e = Env(self)
        e.session("s", reads("/p", 2, "x"))
        e.run()
        self.assertEqual(e.data()["rereads"], {})
        e = Env(self)
        e.session("s", reads("/p", 2, "x"))
        e.session("t", reads("/p", 1, "y"))
        e.run()
        self.assertEqual(e.data()["rereads"], {})

    def test_c2_mtime_cutoff(self):
        e = Env(self)
        e.session("new", bash("1", "echo x"), age_days=6)
        e.session("old", bash("1", "echo x") + bash("2", "echo x"), age_days=8)
        e.run("--days", "7")
        self.assertEqual(e.data()["tools"]["Bash:echo"][1], 1)

    def test_d_totals_ranking_change(self):
        e = Env(self)
        e.session(
            "s",
            [
                x
                for n in range(1, 7)
                for x in (use(str(n), f"T{n}"), res(str(n), "x" * 40 * n))
            ],
        )
        os.makedirs(e.state)
        with open(os.path.join(e.state, "2000-01-01.json"), "w") as f:
            json.dump({"tools": {"T6": [200, 1]}}, f)
        r = e.run("--stdout")
        self.assertEqual(r.returncode, 0)
        sec = r.stdout.split("## Output tokens by tool")[1].split("##")[0]
        self.assertEqual(
            [line.split(":")[0] for line in sec.strip().splitlines()],
            [f"- T{n}" for n in (6, 5, 4, 3, 2)],
        )
        self.assertIn("- T6: 60 (29%, -140)", sec)
        self.assertIn("- T5: 50 (24%, new)", sec)
        self.assertNotIn("T1", sec)
        e.run()
        self.assertEqual(sum(v[0] for v in e.data()["tools"].values()), 210)

    def test_e_flags(self):
        cur = {"errors": {"a": [10, 10], "b": [90, 90]}}
        prev = {"errors": {"a": [1, 1], "b": [1, 1]}}
        self.assertEqual(au.flagged(cur["errors"], prev, "errors"), {"a", "b"})
        cur = {"errors": {"a": [10, 10], "b": [90, 90]}}  # a at 10% exactly of 100
        self.assertEqual(
            au.flagged({"a": [10, 0], "b": [90, 0]}, prev, "errors"), {"a", "b"}
        )
        self.assertEqual(
            au.flagged(
                {"a": [9, 9], "b": [200, 200]}, {"errors": {"a": [1, 1]}}, "errors"
            ),
            set(),
        )
        self.assertEqual(
            au.flagged(
                {"a": [10, 10], "b": [30, 3]}, {"errors": {"b": [1, 1]}}, "errors"
            ),
            {"b"},
        )
        self.assertEqual(
            au.flagged({"a": [90, 90]}, {}, "errors"), set()
        )  # new: not flagged

    def test_f_runs_sessions(self):
        e = Env(self)
        now_ms = int(time.time() * 1000)

        def meta(n, state, created, start=0, end=0, tok=None):
            os.makedirs(os.path.join(e.runs, n))
            m = {
                "state": state,
                "created_at": created,
                "started_at": start,
                "finished_at": end,
                "request": {"backend": "codex", "kind": "implement"},
            }
            if tok:
                m["result"] = {"usage": {"total_tokens": tok}}
            with open(os.path.join(e.runs, n, "meta.json"), "w") as f:
                json.dump(m, f)

        meta("1", "failed", now_ms, 0, 120000, 100)
        meta("2", "timed_out", now_ms, 0, 60000)
        meta("3", "succeeded", now_ms, tok=50)
        meta("4", "cancelled", now_ms)
        meta("5", "failed", now_ms - 30 * 86400000, 0, 600000)
        usage = lambda s, i, a, b: {  # noqa: E731
            "timestamp": NOW,
            "sessionId": s,
            "message": {"id": i, "usage": {"input_tokens": a, "output_tokens": b}},
        }
        e.session(
            "big",
            [
                usage(BIG, "m1", 10, 5),
                usage(BIG, "m1", 10, 5),
                usage(BIG, "m2", 100, 1),
            ],
        )
        e.session("small", [usage(SMALL, "m3", 1, 1)])
        self.assertEqual(e.run().returncode, 0)
        d = e.data()
        self.assertEqual(
            d["runs"]["codex/implement"],
            {
                "runs": 4,
                "failed": 1,
                "timed_out": 1,
                "cancelled": 1,
                "minutes": 3.0,
                "tokens": 150,
            },
        )
        self.assertEqual(d["sessions"], {BIG: [116, 0], SMALL: [2, 0]})

    def test_g_no_tool_calls(self):
        e = Env(self)
        e.session(
            "s",
            [
                {
                    "timestamp": NOW,
                    "message": {"content": [{"type": "text", "text": "hi"}]},
                }
            ],
        )
        r = e.run("--stdout")
        self.assertIn("No tool calls in the window", r.stdout)

    def test_h_notice_and_files(self):
        e = Env(self)
        e.session("s", bash("1", "echo x"))
        for flag in ("--stdout", "--no-post"):
            self.assertEqual(e.run(flag).returncode, 0)
            self.assertEqual(e.posted(), "")
            self.assertEqual(os.path.exists(e.state), flag == "--no-post")
        self.assertEqual(e.run().returncode, 0)
        self.assertEqual(e.posted(), f"agent-usage: report-{TODAY}.md, 0 flagged\n")
        self.assertEqual(stat.S_IMODE(os.stat(e.state).st_mode), 0o700)
        for n in os.listdir(e.state):
            self.assertEqual(
                stat.S_IMODE(os.stat(os.path.join(e.state, n)).st_mode), 0o600
            )

    def test_i_routing(self):
        e = Env(self)
        for name, status, tokens, minutes in (
            ("first", "succeeded", 10, 1),
            ("second", "succeeded", 20, 2),
            ("third", "succeeded", 90, 9),
            ("fourth", "failed", 10000, 100),
        ):
            e.meta(
                name,
                tier="heavy",
                verdict={"status": status},
                started_at=60000,
                finished_at=(minutes + 1) * 60000,
                result={"usage": {"total_tokens": tokens}},
            )
        e.meta("ask", state="succeeded", request={"backend": "codex", "kind": "ask"})
        e.meta(
            "disagreement",
            tier="light",
            state="failed",
            verdict={"status": "succeeded"},
            started_at="0",
            finished_at=60000,
            result={"usage": {"total_tokens": 12}},
        )
        e.meta(
            "malformed-tier",
            tier="/pathcanary",
            verdict={"status": "succeeded"},
            started_at=60000,
            finished_at=210000,
        )
        e.meta("old", tier="old", created_at=0, verdict={"status": "succeeded"})
        r = e.run("--no-post")
        self.assertEqual(r.returncode, 0, r.stderr)
        report = e.report()
        self.assertIn("## Routing\n", report)
        preceding, routing = report.split("## Routing\n", 1)
        self.assertIn("## Delegated runs", preceding)
        self.assertEqual(
            routing.strip().splitlines(),
            [
                "- heavy/codex/implement: runs 4, succeeded 3 (75%), median tokens 20.0 (new), median minutes 2.00",
                "- light/codex/implement: runs 1, succeeded 1 (100%), median tokens 12.0 (new), median minutes n/a",
                "- none/codex/ask: runs 1, succeeded 0 (0%), median tokens n/a (new), median minutes n/a",
                "- other/codex/implement: runs 1, succeeded 1 (100%), median tokens n/a (new), median minutes 2.50",
                "",
                "Escalations, acceptance and rework are not in the run records; judge them from the PRs.",
            ],
        )
        self.assertEqual(
            e.data()["routing"],
            {
                "heavy/codex/implement": {
                    "runs": 4,
                    "succeeded": 3,
                    "tokens": 20,
                    "minutes": 2,
                },
                "light/codex/implement": {
                    "runs": 1,
                    "succeeded": 1,
                    "tokens": 12,
                    "minutes": None,
                },
                "none/codex/ask": {
                    "runs": 1,
                    "succeeded": 0,
                    "tokens": None,
                    "minutes": None,
                },
                "other/codex/implement": {
                    "runs": 1,
                    "succeeded": 1,
                    "tokens": None,
                    "minutes": 2.5,
                },
            },
        )

    def test_j_routing_change(self):
        e = Env(self)
        e.meta(
            "implementation",
            tier="heavy",
            verdict={"status": "succeeded"},
            started_at=0,
            finished_at=180000,
            result={"usage": {"total_tokens": 25}},
        )
        e.meta("ask", request={"backend": "codex", "kind": "ask"})
        os.makedirs(e.state)
        old = {"runs": 1, "succeeded": 1, "tokens": 20, "minutes": 2}
        with open(os.path.join(e.state, "2000-01-01.json"), "w") as f:
            json.dump(
                {
                    "routing": {
                        "heavy/codex/implement": old,
                        "none/codex/ask": {
                            "runs": 1,
                            "succeeded": 0,
                            "tokens": None,
                            "minutes": None,
                        },
                    }
                },
                f,
            )
        r = e.run("--no-post")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("median tokens 25.0 (+5.0), median minutes 3.00", e.report())
        self.assertIn("median tokens n/a (n/a), median minutes n/a", e.report())

        with open(os.path.join(e.state, "2000-01-02.json"), "w") as f:
            json.dump({}, f)
        r = e.run("--no-post")
        self.assertEqual(r.returncode, 0, r.stderr)
        routing = e.report().split("## Routing\n", 1)[1]
        rows = [line for line in routing.splitlines() if line.startswith("- ")]
        self.assertEqual(len(rows), 2)
        self.assertTrue(all("(new)" in row for row in rows), rows)


class FamilyTest(unittest.TestCase):
    def test_env_prefix_is_skipped(self):
        self.assertEqual(au.family("A=1 B=envcanary git status", au.SUB), "git status")
        self.assertEqual(au.family("A=1 privatecmdcanary x", au.SUB), "other")
        self.assertNotIn("envcanary", au.family("A=envcanary ls", au.SUB))
        self.assertEqual(au.family("cd /x/cdcanary && A=1 git log", au.SUB), "git log")
        self.assertEqual(au.family("cd /x", au.SUB), "cd")


class ReviewRound4Test(unittest.TestCase):
    """Codex diff review round 4 (#3376)."""

    def test_stderr_redirect_keeps_operands(self):
        for c in ("cat data 2>/dev/null", "cat data 2> /dev/null", "cat data 2>&1"):
            self.assertEqual(au.read_operands(c, ""), ["data"], c)

    def test_default_justfile_is_the_repo_one(self):
        e = Env(self)
        with open(os.path.join(e.d, "Justfile"), "w") as f:
            f.write("privaterecipe:\n\techo hi\n")
        e.session("s", bash("1", "just privaterecipe"))
        r = subprocess.run(
            [
                sys.executable,
                "-I",
                SCRIPT,
                "--stdout",
                "--no-post",
                "--glob",
                os.path.join(e.d, "proj", "*.jsonl"),
                "--runs",
                e.runs,
                "--state",
                e.state,
            ],
            cwd=e.d,
            capture_output=True,
            text=True,
        )
        self.assertEqual(r.returncode, 0)
        self.assertIn("Bash:just", r.stdout)
        self.assertNotIn("privaterecipe", r.stdout)


class ReviewRound3Test(unittest.TestCase):
    """Codex diff review round 3 (#3376)."""

    scan = lambda self, entries: ReviewFixesTest.scan(self, entries)  # noqa: E731

    def test_session_key_is_the_record_id_not_the_file_name(self):
        e = Env(self)
        sid = "0123abcd-0000-4000-8000-00000000beef"
        turn = {
            "timestamp": NOW,
            "sessionId": sid,
            "message": {"id": "m", "usage": {"input_tokens": 5}},
        }
        e.session("filecanary", [turn])
        e.session(
            "bare",
            [{"timestamp": NOW, "message": {"id": "n", "usage": {"input_tokens": 3}}}],
        )
        out = e.run("--stdout", "--no-post").stdout
        self.assertIn(sid, out)
        self.assertIn("unknown", out)
        self.assertNotIn("filecanary", out)
        self.assertNotIn("bare", out)

    def test_numeric_error_content_is_skipped(self):
        entries = [use("1", "Bash", command="ls"), res("1", 3, True)]
        entries += bash("2", "ls")
        self.assertEqual(self.scan(entries)["tools"]["Bash:ls"][1], 2)

    def test_operands_stop_at_newline_and_comment(self):
        self.assertEqual(au.read_operands("cat a\necho done", ""), ["a"])
        self.assertEqual(au.read_operands("cat a # comment", ""), ["a"])

    def test_denied_reads_are_not_rereads(self):
        deny = "PreToolUse:Read hook error: run graphify query first"
        entries = []
        for n in range(3):
            entries += [use(str(n), "Read", file_path="x"), res(str(n), deny, True)]
            entries += bash("ok" + str(n), "ls")
        S = self.scan(entries)
        self.assertEqual(dict(S["rereads"]), {})
        self.assertEqual(S["errors"]["Read: hook graphify gate"][0], 3)

    def test_prefix_match_is_anchored(self):
        start = time.time()
        au.family("echo " + "a" * 20000, au.SUB)
        self.assertLess(time.time() - start, 0.05)
        self.assertEqual(au.family("echo A=1 git status", au.SUB), "echo")

    def test_notice_sender_and_room_are_pinned(self):
        e = Env(self)
        e.session("s", bash("1", "ls"))
        r = subprocess.run(
            [
                sys.executable,
                "-I",
                SCRIPT,
                "--glob",
                os.path.join(e.d, "proj", "*.jsonl"),
                "--runs",
                e.runs,
                "--state",
                e.state,
                "--justfile",
                os.path.join(e.d, "Justfile"),
                "--bus-module",
                os.path.join(e.d, "bus"),
            ],
            env={
                "FAKE_POSTS": e.posts,
                "AGENT_BUS_NAME": "someone-else",
                "AGENT_BUS_ROOM": "#elsewhere",
            },
            capture_output=True,
            text=True,
        )
        self.assertEqual(r.returncode, 0)
        with open(e.posts + ".meta") as f:
            self.assertEqual(f.read().strip(), "#agents agent-usage")


class ReviewRound2Test(unittest.TestCase):
    """Codex diff review round 2 (#3376)."""

    scan = lambda self, entries: ReviewFixesTest.scan(self, entries)  # noqa: E731

    def test_same_graphify_text_split_by_tool(self):
        deny = "PreToolUse:Read hook error: run graphify query first"
        entries = [use("1", "Read", file_path="x"), res("1", deny, True)]
        entries += bash("2", "ls")
        entries += bash("3", "cat x", deny.replace("Read", "Bash"), True)
        errors = set(self.scan(entries)["errors"])
        self.assertEqual(
            errors, {"Read: hook graphify gate", "Bash:cat: hook graphify gate"}
        )

    def test_malformed_linked_result_then_valid_counts(self):
        entries = [use("1", "Read", file_path="x"), res("1", [{"text": 3}])]
        entries += [use("2", "Read", file_path="y"), res("2", "12345678")]
        tools = self.scan(entries)["tools"]
        self.assertEqual(tools["Read"], [2.0, 2])

    def test_tied_runs_rank_once(self):
        run = {"runs": 1, "failed": 10, "minutes": 5}
        cur = {k: {} for k, _ in au.SIGNALS}
        cur["runs"] = {f"b{i}/k": dict(run, runs=i) for i in range(6)}
        prev = {"runs": cur["runs"]}
        n = au.all_flags(cur, prev)
        report = au.render(cur, prev, TODAY, 0, 0, n)
        self.assertEqual(n, 5)
        self.assertEqual(report.count("FLAGGED"), 5)

    def test_cd_prefix_and_stdin_rereads(self):
        entries = []
        for n in range(3):
            entries += bash(str(n), "cd src && cat example")
        self.assertEqual(self.scan(entries)["rereads"]["Bash"][0], 1)
        entries = []
        for n, d in enumerate("abc"):
            entries += bash(str(n), f"cd {d} && cat example")
        self.assertEqual(dict(self.scan(entries)["rereads"]), {})
        entries = []
        for n in range(3):
            entries += bash(str(n), "cat -")
        self.assertEqual(dict(self.scan(entries)["rereads"]), {})


class ReviewFixesTest(unittest.TestCase):
    """Codex diff review round 1 (#3376)."""

    def scan(self, entries):
        e = Env(self)
        e.session("s", entries)
        S = {k: au.defaultdict(lambda: [0, 0]) for k, _ in au.SIGNALS}
        au.scan(os.path.join(e.d, "proj", "s.jsonl"), 0, au.SUB, S)
        return S

    def test_zero_token_signal_renders_and_flags_by_events(self):
        cur = {k: {} for k, _ in au.SIGNALS}
        cur["tools"] = {"Bash:ls": [0, 12]}
        cur["runs"] = {}
        prev = {"tools": {"Bash:ls": [0, 11]}}
        report = au.render(cur, prev, TODAY, 1, 12, au.all_flags(cur, prev))
        self.assertIn("- Bash:ls: 0 (0%, +0) FLAGGED", report)

    def test_delegated_runs_change_and_flag(self):
        run = {"runs": 20, "failed": 10, "minutes": 30}
        cur = {k: {} for k, _ in au.SIGNALS}
        cur["runs"] = {"codex/implement": run}
        prev = {"runs": {"codex/implement": dict(run, minutes=20)}}
        self.assertEqual(au.all_flags(cur, prev), 1)
        report = au.render(cur, prev, TODAY, 0, 0, 1)
        self.assertIn("30 min lost (+10)", report)
        self.assertIn("FLAGGED", report)

    def test_reader_operands_not_last_word(self):
        entries = []
        for n, f in enumerate("abc"):
            entries += bash(str(n), f"cat {f} | head -n 1")
        self.assertEqual(dict(self.scan(entries)["rereads"]), {})
        entries = []
        for n in range(3):
            entries += bash(str(n), "cat a b")
        self.assertEqual(self.scan(entries)["rereads"]["Bash"][0], 2)

    def test_cache_tokens_rank_sessions(self):
        e = Env(self)

        def turn(s, i, **usage):
            return {
                "timestamp": NOW,
                "sessionId": s,
                "message": {"id": i, "usage": usage},
            }

        e.session("small", [turn(SMALL, "m1", input_tokens=10, output_tokens=10)])
        e.session(
            "cached", [turn(BIG, "m2", input_tokens=1, cache_read_input_tokens=1000)]
        )
        out = e.run("--stdout", "--no-post").stdout
        sessions = out.split("## Top sessions by tokens")[1]
        self.assertLess(sessions.index(BIG), sessions.index(SMALL))

    def test_parallel_errors_keep_both_families(self):
        entries = [
            use("1", "Bash", command="git status"),
            use("2", "Read", file_path="x"),
            res("1", "Exit code 1", True),
            res("2", "boom", True),
        ] + bash("3", "git status")
        self.assertEqual(self.scan(entries)["retries"]["Bash:git status"][0], 1)

    def test_malformed_fields_are_skipped(self):
        bad = [
            {"timestamp": NOW, "message": {"id": ["x"], "usage": {"input_tokens": 5}}},
            {
                "timestamp": NOW,
                "message": {
                    "content": [
                        {"type": "tool_use", "id": ["y"], "name": "Read", "input": {}}
                    ]
                },
            },
            {
                "timestamp": NOW,
                "message": {
                    "content": [
                        {"type": "tool_result", "tool_use_id": {"z": 1}, "content": "x"}
                    ]
                },
            },
            {
                "timestamp": NOW,
                "message": {
                    "content": [
                        {
                            "type": "tool_result",
                            "tool_use_id": "q",
                            "is_error": True,
                            "content": [{"text": 3}],
                        }
                    ]
                },
            },
        ]
        self.scan(bad)  # must not raise

    def test_unreadable_transcript_is_counted_without_its_path(self):
        e = Env(self)
        e.session("ok", bash("1", "ls"))
        os.symlink("/nonexistent/pathcanary", os.path.join(e.d, "proj", "gone.jsonl"))
        r = e.run("--stdout", "--no-post")
        self.assertEqual(r.returncode, 0)
        self.assertIn("1 transcripts unreadable", r.stderr)
        self.assertNotIn("pathcanary", r.stderr + r.stdout)
        self.assertNotIn(e.d, r.stderr)

    def test_bus_request_logging_stays_off_stderr(self):
        e = Env(self)
        with open(os.path.join(e.d, "bus", "agent_bus_mcp.py"), "w") as f:
            f.write(
                "import logging\n"
                "logging.basicConfig(level=logging.INFO)\n"
                "def post(room=None, text=''):\n"
                "    logging.getLogger('httpx').info('PUT /rooms/urlcanary/send')\n"
            )
        e.session("s", bash("1", "ls"))
        r = e.run()
        self.assertEqual(r.returncode, 0)
        self.assertNotIn("urlcanary", r.stderr)


if __name__ == "__main__":
    unittest.main()
