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

    def test_live_origin_and_reused_pane(self):
        host = socket.gethostname()
        with (
            tempfile.TemporaryDirectory() as tmp,
            socket.socket(socket.AF_UNIX) as sock,
        ):
            path = tmp + "/sock"
            sock.bind(path)
            st = os.stat(path)
            origin = dict(
                uid=os.getuid(),
                host=host,
                session="test",
                socket=f"{st.st_dev}:{st.st_ino}",
                pane="wA8:pEE",
                terminal="term_abc",
                agent="codex",
                parent="parent-1",
            )
            live = dict(
                pane_id="wA8:pEE",
                terminal_id="term_abc",
                agent="codex",
                agent_session=dict(agent="codex", value="parent-1"),
            )
            with patch.dict(
                os.environ, HERDR_ENV="1", HERDR_SESSION="test", HERDR_SOCKET_PATH=path
            ):
                group = viewer["live_group"]
                self.assertEqual(
                    group(origin, lambda _: live), f"{host}/test/wA8:pEE codex"
                )
                for field in origin:
                    self.assertEqual(
                        group(origin | {field: "wrong"}, lambda _: live), host, field
                    )
                self.assertEqual(group(None, lambda _: live), host)
                self.assertEqual(
                    group(origin, Mock(side_effect=FileNotFoundError)), host
                )
                live["agent_session"]["value"] = "replacement"
                self.assertEqual(group(origin, lambda _: live), host)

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
