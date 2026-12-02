"""Codex 0.173 hook fixtures and rendered Herdr Radar configuration."""

from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import re
import sqlite3
import subprocess
import sys
import tempfile
import time
import tomllib
import unittest
from uuid import uuid4

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
HOOK = HERE / "codex-herdr-subagents.py"


class Hooks(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.root, self.child, self.turn = (str(uuid4()) for _ in range(3))
        self.env = dict(
            os.environ,
            HERDR_ENV="1",
            HERDR_SOCKET_PATH="/fixture.sock",
            HERDR_PANE_ID="w1:p1",
            CODEX_SQLITE_HOME=tmp.name,
            XDG_RUNTIME_DIR=tmp.name,
            PATH=tmp.name + os.pathsep + os.environ["PATH"],
        )
        self.db = sqlite3.connect(self.tmp / "state_5.sqlite")
        self.addCleanup(self.db.close)
        self.db.execute("CREATE TABLE threads (id, source, rollout_path)")
        self.db.executemany(
            "INSERT INTO threads (id, source) VALUES (?,?)",
            [(self.root, "cli"), (self.child, "subagent")],
        )
        self.db.commit()
        (self.tmp / "terminal").write_text("term_fixture")
        cli = self.tmp / "herdr"
        cli.write_text("""#!/bin/sh
cd "$XDG_RUNTIME_DIR"
case "$2" in
get) printf '{"result":{"pane":{"terminal_id":"%s","pane_id":"w1:p1","agent":"codex","agent_session":"%s"}}}' "$(cat terminal)" "$CHILD";;
report-metadata) echo "$*" >> published;;
esac
""")
        cli.chmod(0o700)
        self.env["CHILD"] = self.child
        self.addCleanup(self.end_session)

    def end_session(self):
        self.event("SessionEnd")

    def event(self, kind, root=None, child=None, turn=None, **fields):
        root = root or self.root
        data = dict(
            hook_event_name=kind,
            session_id=root,
            transcript_path=f"/fixture/rollout-date-{root}.jsonl",
        )
        if kind.startswith("Subagent"):
            data.update(agent_id=child or self.child, turn_id=turn or self.turn)
        result = subprocess.run(
            [sys.executable, "-I", HOOK],
            input=json.dumps(data | fields),
            capture_output=True,
            text=True,
            env=self.env,
            check=True,
        )
        self.assertEqual((result.stdout, result.stderr), ("", ""))

    def token(self):
        line = (self.tmp / "published").read_text().splitlines()[-1]
        return (
            re.search(r"--(?:clear-token agents|token agents=\d+)", line)
            .group()
            .split()
        )

    def test_concurrent_reordered_and_duplicate(self):
        self.event("SessionStart")
        children = [str(uuid4()) for _ in range(8)]
        with ThreadPoolExecutor(8) as pool:
            list(pool.map(lambda c: self.event("SubagentStart", child=c), children * 2))
        self.assertEqual(self.token(), ["--token", "agents=8"])
        self.event("SubagentStop")
        self.event("SubagentStart")
        self.assertEqual(self.token(), ["--token", "agents=8"])
        for child in children:
            self.event("SubagentStop", child=child)
        self.assertEqual(self.token(), ["--clear-token", "agents"])

    def test_parent_and_reuse(self):
        self.event("SessionStart")
        self.event("SubagentStart")
        for kind in ["SessionStart", "SessionEnd"]:
            self.event(kind, root=self.child)
            self.event(
                kind, transcript_path=f"/fixture/rollout-date-{self.child}.jsonl"
            )
        self.event("Stop")
        self.event("SessionStart", source="resume")
        self.assertEqual(self.token(), ["--token", "agents=1"])
        replacement = str(uuid4())
        self.db.execute(
            "INSERT INTO threads (id, source) VALUES (?, 'exec')", (replacement,)
        )
        self.db.commit()
        self.event("SessionStart", root=replacement)
        self.event("SubagentStart", root=replacement)
        self.event("SessionStart")
        self.event("SessionEnd")
        self.assertEqual(self.token(), ["--token", "agents=1"])
        self.event("SessionEnd", root=replacement)
        self.assertEqual(self.token(), ["--clear-token", "agents"])
        before = (self.tmp / "published").read_text()
        (self.tmp / "terminal").write_text("term_new")
        self.event("SubagentStart", root=replacement)
        self.assertEqual((self.tmp / "published").read_text(), before)

    def test_vscode_parent_tracks_subagents(self):
        self.db.execute(
            "UPDATE threads SET source = 'vscode' WHERE id = ?", (self.root,)
        )
        self.db.commit()
        self.event("SessionStart")
        self.event("SubagentStart")
        self.assertEqual(self.token(), ["--token", "agents=1"])
        self.event("SessionEnd")
        self.assertEqual(self.token(), ["--clear-token", "agents"])

    def test_observable_followup_and_cancel(self):
        self.event("SessionStart")
        self.event("SubagentStart")
        self.event("SubagentStop")
        # The real completed follow-up had a stop with a fresh turn ID and no start.
        self.event("SubagentStop", turn=str(uuid4()))
        self.assertEqual(self.token(), ["--clear-token", "agents"])
        # A fresh (child, turn) start, when available, survives a replayed old stop.
        new_turn = str(uuid4())
        self.event("SubagentStart", turn=new_turn)
        self.event("SubagentStop")
        self.assertEqual(self.token(), ["--token", "agents=1"])
        # Interrupted work emitted no stop. The next verified root end reconciles it.
        self.event("SessionEnd")
        self.assertEqual(self.token(), ["--clear-token", "agents"])

    def test_rollout_reconciles_followup_and_interruption_without_hooks(self):
        self.db.execute(
            "CREATE TABLE thread_spawn_edges (parent_thread_id, child_thread_id, status)"
        )
        rollout = self.tmp / "child.jsonl"
        rollout.touch()
        self.db.execute(
            "UPDATE threads SET rollout_path = ? WHERE id = ?",
            (str(rollout), self.child),
        )
        self.db.execute(
            "INSERT INTO thread_spawn_edges VALUES (?, ?, 'open')",
            (self.root, self.child),
        )
        self.db.commit()
        self.event("SessionStart")

        def append(kind):
            with rollout.open("a") as stream:
                print(
                    json.dumps({"type": "event_msg", "payload": {"type": kind}}),
                    file=stream,
                )

        def wait_for(token):
            for _ in range(50):
                if self.token() == token:
                    return
                time.sleep(0.1)
            self.assertEqual(self.token(), token)

        append("task_started")
        wait_for(["--token", "agents=1"])
        append("task_complete")
        wait_for(["--clear-token", "agents"])
        append("task_started")
        wait_for(["--token", "agents=1"])
        append("turn_aborted")
        wait_for(["--clear-token", "agents"])
        append("task_started")
        wait_for(["--token", "agents=1"])
        self.db.execute("UPDATE thread_spawn_edges SET status = 'closed'")
        self.db.commit()
        wait_for(["--clear-token", "agents"])


class RenderedConfig(unittest.TestCase):
    def test_sidebar_and_managed_hooks(self):
        expr = """
          let pkgs = import <nixpkgs> {}; lib = pkgs.lib;
              home = import ./home/development/herdr.nix {
                inherit pkgs lib;
                config.features.development.enable = false;
              };
              system = import ./modules/programs/claude-code-managed.nix {
                inherit pkgs lib;
                config.modules.programs.claude-code-managed = {
                  enable = true;
                  subagentMetadata.codex = true;
                  busAnnounceGuard.enable = false;
                  sharedCheckoutGuard.enable = false;
                  deployGuard.enable = false;
                };
              };
          in { sidebar = home.config.xdg.configFile."herdr/config.toml".text;
               hooks = system.config.content.environment.etc."codex/requirements.toml".text; }
        """
        result = subprocess.check_output(
            ["nix-instantiate", "--eval", "--strict", "--json", "-E", expr],
            cwd=ROOT,
            text=True,
        )
        rendered = json.loads(result)
        agents = tomllib.loads(rendered["sidebar"])["ui"]["sidebar"]["agents"]
        for agent in ("claude", "codex"):
            self.assertIn("$agents", agents["rows_by_agent"][agent][2])
        self.assertEqual(agents["rows_by_agent"]["codex"][2][:-1], agents["rows"][2])
        hooks = tomllib.loads(rendered["hooks"])["hooks"]
        for kind in ["SessionStart", "SessionEnd", "SubagentStart", "SubagentStop"]:
            self.assertEqual(
                hooks[kind][0]["hooks"][0]["command"],
                "/etc/codex/hooks/herdr-subagents",
            )


if __name__ == "__main__":
    unittest.main()
