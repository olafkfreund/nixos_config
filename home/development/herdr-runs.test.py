import json
import os
from pathlib import Path
import runpy
import socket
import subprocess
import tempfile
import tomllib
import unittest
from unittest.mock import Mock, patch

viewer = runpy.run_path(str(Path(__file__).with_name("herdr-runs.py")))


class ViewerTests(unittest.TestCase):
    def test_managed_binding_is_valid(self):
        root = Path(__file__).resolve().parents[2]
        expr = """
          let pkgs = import <nixpkgs> {}; lib = pkgs.lib;
              home = import ./home/development/herdr.nix {
                inherit lib;
                pkgs = pkgs // { agent-mcp = pkgs.hello; herdr = pkgs.hello; };
                config.features.development = { enable = true; agentMcp = true; };
                config.programs.herdrSkill.enable = false;
              };
          in home.config.xdg.configFile."herdr/config.toml".text
        """
        rendered = json.loads(
            subprocess.check_output(
                ["nix-instantiate", "--eval", "--strict", "--json", "-E", expr],
                cwd=root,
                text=True,
            )
        )
        commands = tomllib.loads(rendered)["keys"]["command"]
        (binding,) = (entry for entry in commands if entry["key"] == "prefix+alt+r")
        self.assertEqual(binding["type"], "pane")
        self.assertTrue(binding["command"].endswith("/bin/herdr-runs"))
        with tempfile.TemporaryDirectory() as directory:
            config = Path(directory) / "config.toml"
            config.write_text(rendered)
            subprocess.run(
                ["herdr", "config", "check"],
                check=True,
                capture_output=True,
                text=True,
                env=os.environ | {"HERDR_CONFIG_PATH": str(config)},
            )

    def test_every_run_is_listed_under_the_host(self):
        class NoOrigin(dict):
            """Older agent-mcp versions stored the calling pane; the view ignores it."""

            def __getitem__(self, key):
                assert key != "origin"
                return super().__getitem__(key)

            def get(self, key, default=None):
                assert key != "origin"
                return super().get(key, default)

        base = dict(backend="codex", kind="ask", elapsed_s=1)
        rows = [
            NoOrigin(base | dict(run_id="new", state="reviewing", origin={})),
            base | dict(run_id="old", state="succeeded", role="worker"),
        ]
        title, lines = viewer["listing"](rows)
        host = socket.gethostname()
        self.assertEqual(title, f"{host}   1 active   2 runs")
        self.assertEqual(
            lines,
            [
                ("new", f"{host}  codex ask —  1s  reviewing  new"),
                ("old", f"{host}  codex ask worker  1s  succeeded  old"),
            ],
        )

    def test_timeline_over_two_pages_is_complete(self):
        types = [f"type_{i}" for i in range(101)]
        row = dict(run_id="one", backend="codex", kind="ask", elapsed_s=1)
        row["state"] = "succeeded"

        def query(*args):
            if len(args) == 3:
                return [row]
            after = int(args[-1])
            page = types[after : after + 100]
            events = [dict(t=1000, type=name) for name in page]
            return [row | dict(events=events, after_event=after + len(page))]

        screen = Mock()
        screen.getmaxyx.return_value = (200, 150)
        # Open the run, let the view fetch both pages, leave.
        screen.getch.side_effect = [10, -1, -1, ord("q")]
        with patch.dict(viewer["view"].__globals__, query=query):
            viewer["view"](screen)
        drawn = [str(call.args[2]) for call in screen.addnstr.call_args_list]
        last = drawn[max(i for i, text in enumerate(drawn) if text.startswith("one")) :]
        shown = [text.split()[-1] for text in last if " type_" in text]
        self.assertEqual(shown, types)

    def test_reopen_and_cursor_refresh(self):
        row = dict(
            run_id="one",
            backend="codex",
            kind="review",
            role="worker",
            elapsed_s=1,
            cwd="PRIVATE",
            state="running",
        )
        states = ["queued", "running", "cancelling", "succeeded", "cancelled"]
        rows = [
            row | dict(run_id=str(i), state=state) for i, state in enumerate(states)
        ]
        title, lines = viewer["listing"](rows)
        self.assertIn("3 active   5 runs", title)
        self.assertEqual(len(lines), 5)
        screen = Mock()
        screen.getmaxyx.return_value = (20, 150)
        screen.getch.side_effect = [10, ord("r"), ord("b"), ord("q")]
        replies = [
            rows,
            [
                row
                | dict(
                    events=[dict(t=1000, type="tool_call", input="PRIVATE")],
                    after_event=1,
                )
            ],
            [row | dict(state="cancelled", events=[], after_event=1)],
            [],
        ]
        query = Mock(side_effect=replies)
        with patch.dict(viewer["view"].__globals__, query=query):
            viewer["view"](screen)
        self.assertEqual(
            [call.args[3:] for call in query.call_args_list],
            [(), ("0", "--after-event", "0"), ("0", "--after-event", "1"), ()],
        )
        rendered = str(screen.addnstr.call_args_list)
        self.assertIn("tool_call", rendered)
        self.assertIn("cancelled", rendered)
        self.assertNotIn("PRIVATE", rendered)


if __name__ == "__main__":
    unittest.main()
