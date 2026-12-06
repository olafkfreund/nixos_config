#!/usr/bin/env python3
"""Tests for scripts/nix-query.py (#3454). Run: python3 -I scripts/test_nix_query.py

The Python side runs against a stub `run`. The Nix expressions it generates are
evaluated for real against small fake option and config trees (`nix eval --expr`),
so the Home Manager fallback rules are tested on Nix, not on a copy of them.
"""

import importlib.util
import io
import json
import re
import shutil
import subprocess
import sys
import unittest
from contextlib import redirect_stdout
from pathlib import Path

sys.dont_write_bytecode = True  # the import below must not leave scripts/__pycache__
HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("nix_query", HERE / "nix-query.py")
nq = importlib.util.module_from_spec(spec)
spec.loader.exec_module(nq)

ROOT = str(HERE.parent)
REPO = "/nix/store/aaa-source"
INPUTS = {
    "nixpkgs": {"path": "/nix/store/np-source", "inputs": {}},
    "nixarchy": {
        "path": "/nix/store/na-source",
        "inputs": {
            "hyprland": {"path": "/nix/store/hy-source", "inputs": {}},
            "voice": {"path": "/nix/store/vo-source", "inputs": {}},
        },
    },
    "nixarchy-voice": {"path": "/nix/store/vo-source", "inputs": {}},  # follows alias
}
EVAL_SHAPE = [
    "nix",
    "eval",
    "--json",
    "--no-write-lock-file",
    "--option",
    "allow-import-from-derivation",
    "false",
]


class Stub:
    """Records every argv and answers like nix would."""

    def __init__(self, evals=None, fail=None):
        self.calls, self.evals, self.fail = [], list(evals or []), fail

    def __call__(self, argv):
        self.calls.append(argv)
        if argv[:3] == ["nix", "flake", "metadata"]:
            return 0, json.dumps({"path": REPO}), ""
        if argv[:3] == ["nix", "flake", "archive"]:
            return 0, json.dumps({"path": REPO, "inputs": INPUTS}), ""
        if self.fail:
            return 1, "", self.fail
        return 0, json.dumps(self.evals.pop(0)), ""


def call(args, stub, full=True):
    """full=True runs the pre-#3463 output (--full), so the older cases stay unchanged."""
    nq.run = stub
    out = io.StringIO()
    with redirect_stdout(out):
        rc = nq.main(args + ["--full"] if full else args)
    return rc, [json.loads(line) for line in out.getvalue().splitlines() if line]


def allowed(argv):
    """True only for the three shapes the spec allows."""
    if argv[:7] == EVAL_SHAPE:
        rest = argv[7:]
        return (
            len(rest) == 3
            and rest[1] == "--apply"
            and re.fullmatch(
                re.escape(ROOT)
                + r"#nixosConfigurations\.(p620|razer|p510)\.(options|config)",
                rest[0],
            )
        )
    return argv in (
        ["nix", "flake", "metadata", "--json", "--no-write-lock-file", ROOT],
        [
            "nix",
            "flake",
            "archive",
            "--json",
            "--dry-run",
            "--no-write-lock-file",
            ROOT,
        ],
    )


class PythonSide(unittest.TestCase):
    def tearDown(self):
        for argv in getattr(self, "stub", Stub()).calls:
            self.assertTrue(allowed(argv), argv)

    def test_shortening(self):
        m = nq.path_labels(REPO, INPUTS)
        self.assertEqual(nq.short(REPO + "/modules/a.nix", m), "modules/a.nix")
        self.assertEqual(
            nq.short("/nix/store/na-source/modules/nixos.nix", m),
            "nixarchy:modules/nixos.nix",
        )
        self.assertEqual(
            nq.short("/nix/store/hy-source/nix/x.nix", m), "nixarchy/hyprland:nix/x.nix"
        )
        self.assertEqual(
            nq.short("/nix/store/vo-source/m.nix", m), "nixarchy-voice:m.nix"
        )  # top level wins
        self.assertEqual(
            nq.short("/nix/store/zz-other/m.nix", m), "/nix/store/zz-other/m.nix"
        )

    def test_where_system_and_hm_flags_pass_through(self):
        for hm in (False, True):
            self.stub = Stub(
                [
                    {
                        "hm": hm,
                        "declarations": [REPO + "/d.nix"],
                        "definitions": [
                            {"file": "/nix/store/na-source/x.nix", "value": True}
                        ],
                        "value": True,
                    }
                ]
            )
            rc, out = call(
                ["where", "programs.kitty.enable", "--host", "p620"], self.stub
            )
            self.assertEqual(rc, 0)
            self.assertEqual(out[0]["hm"], hm)
            self.assertEqual(
                out[0]["definitions"], [{"file": "nixarchy:x.nix", "value": True}]
            )
            self.assertEqual(out[0]["declarations"], ["d.nix"])
            self.assertTrue(out[0]["effective_only"])

    def test_explicit_hm_prefix_is_split(self):
        self.stub = Stub(
            [{"hm": True, "declarations": [], "definitions": [], "value": True}]
        )
        call(
            [
                "where",
                "home-manager.users.olafkfreund.programs.git.enable",
                "--host",
                "p620",
            ],
            self.stub,
        )
        expr = next(c for c in self.stub.calls if c[:2] == ["nix", "eval"])[-1]
        self.assertIn(
            "builtins.fromJSON "
            + nq.nix_str(json.dumps(["programs", "git", "enable"])),
            expr,
        )
        self.assertIn('user = "olafkfreund"', expr)
        self.assertIn("forceHm = true", expr)

    def test_value_one_eval_per_host_mixed(self):
        self.stub = Stub(
            [[{"hm": False, "value": "p620"}, {"hm": True, "value": True}]] * 3
        )
        rc, out = call(
            ["value", "networking.hostName", "programs.btop.enable", "--host", "all"],
            self.stub,
        )
        self.assertEqual(rc, 0)
        self.assertEqual([o["host"] for o in out], ["p620", "razer", "p510"])
        self.assertEqual(
            len([c for c in self.stub.calls if c[:2] == ["nix", "eval"]]), 3
        )
        self.assertEqual(
            out[0]["values"]["programs.btop.enable"], {"hm": True, "value": True}
        )

    def test_truncation(self):
        big, small = "x" * 3000, "y" * 1000
        self.stub = Stub([[{"hm": False, "value": big}, {"hm": False, "value": small}]])
        _, out = call(["value", "a.b", "c.d", "--host", "p620"], self.stub)
        t = out[0]["values"]["a.b"]["value"]
        self.assertTrue(t["truncated"])
        self.assertEqual(t["type"], "str")
        self.assertIn("narrower", t["hint"])
        self.assertLessEqual(len(t["head"]), 512)
        self.assertEqual(out[0]["values"]["c.d"]["value"], small)

    def test_nix_error_object(self):
        self.stub = Stub([{"error": "no such option in NixOS or Home Manager"}])
        rc, out = call(["where", "no.such", "--host", "p620"], self.stub)
        self.assertEqual(rc, 1)
        self.assertEqual(
            out[0],
            {
                "host": "p620",
                "attr": "no.such",
                "error": "no such option in NixOS or Home Manager",
            },
        )

    def test_bare_error_line(self):
        self.stub = Stub(
            fail="warning: dirty\nerror:\n\n       … while calling\n\n       error: opening lock file x\n"
        )
        rc, out = call(["value", "a.b", "--host", "p620"], self.stub)
        self.assertEqual(rc, 1)
        self.assertEqual(out[0]["error"], "opening lock file x")
        self.assertEqual(
            nq.first_error("error: attribute 'x' missing\n  at foo"),
            "attribute 'x' missing",
        )

    def test_unknown_host(self):
        self.stub = Stub()
        rc, out = call(["value", "a.b", "--host", "nope"], self.stub)
        self.assertEqual(rc, 1)
        self.assertEqual(out[0]["host"], "nope")
        self.assertIn("unknown host", out[0]["error"])
        self.assertEqual(self.stub.calls, [])

    def test_bad_attribute_names(self):
        for bad in ("a.b;c", "a.${x}", 'a."b"', "a..b", ""):
            self.stub = Stub()
            nq.run = self.stub
            with self.assertRaises(SystemExit) as e, redirect_stdout(io.StringIO()):
                nq.main(["value", bad, "--host", "p620"])
            self.assertEqual(e.exception.code, 2, bad)
            self.assertEqual(self.stub.calls, [], bad)

    def test_bounded_uses_emitted_json(self):
        v = list(range(450))  # 1691 bytes compact, over 2048 with spaces
        self.assertEqual(nq.bounded(v), v)

    def test_bounded_counts_utf8_bytes(self):
        t = nq.bounded("é" * 1024)  # 2050 bytes as emitted
        self.assertTrue(t["truncated"])
        self.assertLessEqual(len(t["head"].encode()), 512)
        self.assertEqual(nq.bounded("é" * 1000), "é" * 1000)  # 2002 bytes

    def test_shortest_nested_alias_wins(self):
        m = nq.path_labels(
            "/r",
            {
                "lengthy-parent": {
                    "path": "/a",
                    "inputs": {"lengthy-child": {"path": "/x"}},
                },
                "a": {
                    "path": "/b",
                    "inputs": {"b": {"path": "/c", "inputs": {"c": {"path": "/x"}}}},
                },
            },
        )
        self.assertEqual(m["/x"], "a/b/c")

    def test_error_envelope_everywhere(self):
        self.stub = Stub()
        _, out = call(["value", "a.b", "--host", "nope"], self.stub)
        self.assertEqual(set(out[0]), {"host", "attr", "error"})
        self.stub = Stub(
            [
                [
                    {"hm": False, "value": 1},
                    {"error": "no such attribute in NixOS or Home Manager"},
                ]
            ]
        )
        rc, out = call(["value", "a.b", "c.d", "--host", "p620"], self.stub)
        self.assertEqual(rc, 1)
        self.assertEqual(
            (out[0]["attr"], out[0]["error"]), ("c.d", "1 of 2 attributes failed")
        )
        self.assertEqual(out[0]["values"]["a.b"], {"hm": False, "value": 1})


class Compact(unittest.TestCase):
    """#3463: the default compact output."""

    def setUp(self):
        self.stubs = []

    def tearDown(self):
        for stub in self.stubs:  # every invocation, not just the last
            for argv in stub.calls:
                self.assertTrue(allowed(argv), argv)

    def run_(self, args, evals=None, fail=None):
        self.stubs.append(Stub(evals, fail))
        return call(args, self.stubs[-1], full=False)

    def test_where_compares_before_truncation(self):
        a, b = "x" * 3000 + "a", "x" * 3000 + "b"
        r = {
            "hm": False,
            "value": a,
            "declarations": [],
            "definitions": [
                {"file": REPO + "/a.nix", "value": a},
                {"file": REPO + "/b.nix", "value": b},
            ],
        }
        _, out = self.run_(["where", "a.b", "--host", "p620"], [r])
        self.assertEqual(out[0]["defs"], ["a.nix", ["b.nix", nq.bounded(b)]])

    def test_where_defs_equal_and_differing(self):
        r = {
            "hm": False,
            "value": [1, 2],
            "declarations": [REPO + "/d.nix"],
            "definitions": [
                {"file": REPO + "/a.nix", "value": [1, 2]},
                {"file": "/nix/store/na-source/b.nix", "value": [2]},
            ],
        }
        rc, out = self.run_(["where", "a.b", "--host", "p620"], [r])
        self.assertEqual(
            (rc, out), (0, [{"v": [1, 2], "defs": ["a.nix", ["nixarchy:b.nix", [2]]]}])
        )

    def test_where_true_and_1_differ(self):
        r = {
            "hm": True,
            "value": True,
            "declarations": [],
            "definitions": [{"file": REPO + "/a.nix", "value": 1}],
        }
        _, out = self.run_(["where", "a.b", "--host", "p620"], [r])
        self.assertEqual(out, [{"v": True, "hm": 1, "defs": [["a.nix", 1]]}])

    def test_host_key_for_several_hosts_in_order(self):
        w = {"hm": False, "value": 1, "declarations": [], "definitions": []}
        v = [{"hm": False, "value": 1}]
        for hosts in (["--host", "all"], ["--host", "razer", "--host", "p620"]):
            names = ["p620", "razer", "p510"] if "all" in hosts else ["razer", "p620"]
            _, out = self.run_(["where", "a.b"] + hosts, [w] * len(names))
            self.assertEqual([list(o)[0] for o in out], ["@host"] * len(names))
            self.assertEqual([o["@host"] for o in out], names)
            _, out = self.run_(["value", "a.b"] + hosts, [v] * len(names))
            self.assertEqual(out, [{"@host": n, "a.b": 1} for n in names])
            self.assertEqual([list(o)[0] for o in out], ["@host"] * len(names))
        _, out = self.run_(["value", "a.b", "--host", "p620"], [v])
        self.assertEqual(out, [{"a.b": 1}])

    def test_value_hm_list(self):
        _, out = self.run_(
            ["value", "a.b", "c.d", "--host", "p620"],
            [[{"hm": False, "value": "x"}, {"hm": True, "value": True}]],
        )
        self.assertEqual(out, [{"a.b": "x", "c.d": True, "hm": ["c.d"]}])

    def test_markers_and_truncation_unchanged(self):
        big = list(range(1000))
        _, out = self.run_(
            ["value", "a.b", "c.d", "--host", "p620"],
            [[{"hm": False, "value": "«nq: function»"}, {"hm": False, "value": big}]],
        )
        self.assertEqual(out[0]["a.b"], "«nq: function»")
        self.assertEqual(out[0]["c.d"], nq.bounded(big))
        self.assertTrue(out[0]["c.d"]["truncated"])

    def test_errors_keep_full_envelope(self):
        _, out = self.run_(["where", "a.b", "--host", "nope"])
        self.assertEqual(set(out[0]), {"host", "attr", "error"})
        rc, out = self.run_(
            ["value", "a.b", "c.d", "--host", "p620"],
            [
                [
                    {"hm": False, "value": 1},
                    {"error": "no such attribute in NixOS or Home Manager"},
                ]
            ],
        )
        self.assertEqual(rc, 1)
        self.assertEqual(out[0]["values"]["a.b"], {"hm": False, "value": 1})
        self.assertEqual(out[0]["error"], "1 of 2 attributes failed")

    def test_reserved_names(self):
        for name in ("hm", "error"):
            self.stub = Stub()
            self.stubs.append(self.stub)
            with self.assertRaises(SystemExit) as e, redirect_stdout(io.StringIO()):
                import contextlib

                with contextlib.redirect_stderr(io.StringIO()):
                    call(["value", name, "--host", "p620"], self.stub, full=False)
            self.assertEqual((e.exception.code, self.stub.calls), (2, []))
            rc, _ = call(
                ["value", name, "--host", "p620"], Stub([[{"hm": False, "value": 1}]])
            )
            self.assertEqual(rc, 0)


def opt(file, value):
    return f'{{ _type = "option"; declarations = [ "{file}.decl" ]; value = {value}; definitionsWithLocations = [ {{ file = "{file}"; value = {value}; }} ]; }}'


OPTIONS = (
    "{ services.openssh.enable = " + opt("/sys/openssh.nix", "true") + ";"
    " services.bad = " + opt("/sys/bad.nix", 'throw "boom"') + ";"
    " programs.git.enable = " + opt("/sys/git.nix", "false") + ";"
    ' home-manager.users = { _type = "option"; valueMeta.attrs.olafkfreund.configuration.options = {'
    "   programs.git.enable = " + opt("/hm/git.nix", "true") + ";"
    "   programs.kitty.enable = " + opt("/hm/kitty.nix", "true") + "; }; }; }"
)
CONFIG = (
    '{ networking.hostName = "p620"; programs.git.enable = false; bad = throw "boom";'
    " home-manager.users.olafkfreund.programs = { git.enable = true; btop.enable = true; }; }"
)


@unittest.skipUnless(shutil.which("nix"), "nix not installed")
class NixSide(unittest.TestCase):
    def ev(self, expr, tree):
        p = subprocess.run(
            ["nix", "eval", "--json", "--expr", f"({expr}) {tree}"],
            capture_output=True,
            text=True,
        )
        return (
            json.loads(p.stdout)
            if p.returncode == 0
            else {"nix_failed": nq.first_error(p.stderr)}
        )

    def where(self, attr):
        segs, user, force = nq.split_attr(attr, "olafkfreund")
        return self.ev(nq.where_expr(segs, user, force), OPTIONS)

    def test_system_option(self):
        r = self.where("services.openssh.enable")
        self.assertEqual((r["hm"], r["value"]), (False, True))
        self.assertEqual(
            r["definitions"], [{"file": "/sys/openssh.nix", "value": True}]
        )

    def test_absent_falls_back_to_hm(self):
        r = self.where("programs.kitty.enable")
        self.assertEqual(
            (r["hm"], r["value"], r["definitions"][0]["file"]),
            (True, True, "/hm/kitty.nix"),
        )

    def test_collision_system_wins(self):
        r = self.where("programs.git.enable")
        self.assertEqual(
            (r["hm"], r["definitions"][0]["file"]), (False, "/sys/git.nix")
        )

    def test_explicit_prefix(self):
        r = self.where("home-manager.users.olafkfreund.programs.git.enable")
        self.assertEqual(
            (r["hm"], r["value"], r["definitions"][0]["file"]),
            (True, True, "/hm/git.nix"),
        )

    def test_failing_system_option_is_not_a_fallback(self):
        self.assertIn("nix_failed", self.where("services.bad"))

    def test_unknown_user_and_missing(self):
        self.assertIn(
            "unknown Home Manager user",
            self.where("home-manager.users.nobody.programs.git.enable")["error"],
        )
        self.assertIn("no such option", self.where("programs.nothing.enable")["error"])
        self.assertIn("not an option", self.where("services.openssh")["error"])

    def test_value_mixed(self):
        items = [
            nq.split_attr(a, "olafkfreund")
            for a in (
                "networking.hostName",
                "programs.git.enable",
                "programs.btop.enable",
                "home-manager.users.olafkfreund.programs.git.enable",
                "programs.none",
            )
        ]
        r = self.ev(nq.value_expr(items), CONFIG)
        self.assertEqual(r[0], {"hm": False, "value": "p620"})
        self.assertEqual(r[1], {"hm": False, "value": False})
        self.assertEqual(r[2], {"hm": True, "value": True})
        self.assertEqual(r[3], {"hm": True, "value": True})
        self.assertIn("no such attribute", r[4]["error"])

    def test_value_failure_keeps_nix_diagnostic(self):
        r = self.ev(nq.value_expr([nq.split_attr("bad", "olafkfreund")]), CONFIG)
        self.assertIn("boom", r["nix_failed"])

    def test_unknown_user_even_for_system_attr(self):
        r = self.ev(
            nq.value_expr([nq.split_attr("networking.hostName", "nobody")]), CONFIG
        )
        self.assertIn("unknown Home Manager user", r[0]["error"])
        segs, _, force = nq.split_attr("services.openssh.enable", "nobody")
        self.assertIn(
            "unknown Home Manager user",
            self.ev(nq.where_expr(segs, "nobody", force), OPTIONS)["error"],
        )

    def test_small_deep_value_kept_and_markers_explicit(self):
        r = self.ev(
            nq.value_expr([nq.split_attr("deep", "olafkfreund")]),
            "{ deep.a.b.c.d.e.f.g = 42; f = x: x; home-manager.users.olafkfreund = { }; }",
        )
        self.assertEqual(
            r[0]["value"], {"a": {"b": {"c": {"d": {"e": {"f": {"g": 42}}}}}}}
        )
        r = self.ev(
            nq.value_expr([nq.split_attr("f", "olafkfreund")]),
            "{ f = x: x; home-manager.users.olafkfreund = { }; }",
        )
        self.assertEqual(r[0]["value"], "«nq: function»")


if __name__ == "__main__":
    unittest.main(verbosity=1)
