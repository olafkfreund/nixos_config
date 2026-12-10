---
status: approved
issue: 3564
author: olafkfreund
---

# Intent: herdr-run streams stdout, so agent-mcp runs show as subagents in the Herdr app

## Problem

The owner wants each delegated agent-mcp run (handoff, second-opinion, scouts) to show as a subagent under the
calling session in the Herdr app (#3559, #3564).

agent-mcp's side is ready on its branch for agent-mcp#98:

- Herdr mode starts in an app terminal (`HC_TERMINAL_ID`).
- The wrapper gets the terminal ID.
- The wrapper probe now checks that the command ends when the wrapper is killed, in place of the process-group
  check that `herdr-run` could never pass.

The live check from an app terminal still fails, for every backend: agent-mcp's probe records `herdr: false`, so
runs stay headless.

The cause is in `home/development/herdr-run.sh`. The helper writes the command's stdout to a file and prints it only
after the command exits (`cat "$dir/out"` near the end of the script). Stdin is live, through a FIFO.

agent-mcp's backends speak live protocols over stdio:

- Codex: app-server JSON-RPC;
- agy: ACP;
- Claude: stream-json.

A run that only hears back at exit can't work, so the probe rightly refuses it. The TUI path shares the same
helper, so Herdr mode has never worked from the TUI either.

## Proposed outcome

- **O1.** **Live stdout.** A command run through `herdr-run` (TUI or hc path) has its stdout reach the caller while it
  runs, line by line and unchanged, and in full when it ends.
- **O2.** **No other change.** Exit code, stderr, cancellation, the watchdog and the headless fallback behave as today.
- **O3.** **Herdr mode on.** agent-mcp's `doctor --probe` passes for codex, agy and claude from an app terminal, and
  `herdr.enabled = true` (`home/development/agent-mcp.nix:55`) on p620 and razer.
- **O4.** **Visible runs.** A delegated run from a Claude session in the Herdr app shows as a subagent under that
  session's row while it works, and leaves when it ends. It returns the same result as a headless run (#3559's O1 and
  O2).

## Affected users and systems

- `home/development/herdr-run.sh` and `home/development/herdr-run-test.sh`.
- `home/development/agent-mcp.nix`: the agent-mcp bump to the #98 merge, and `herdr.enabled`.
- `docs/applications/herdr.md` and `docs/tooling/agent-mcp.md`.
- p620 and razer, where the owner runs the app. p510 gets the same home configuration under the standing approval
  for agent-mcp bumps.
- Every caller of `herdr-run` (second-opinion fallback reviews, `herdr-team`), whose output now arrives while the
  command runs, not only at its end.

## Constraints

- **Stdout content.** It stays byte for byte what the command wrote: nothing dropped, repeated or decorated, and no
  line lost at the end.
- **Cleanup.**
  - Cancellation (TERM, INT, HUP) and the watchdog keep ending the command within today's limits.
  - No relay process outlives the run.
- **Headless.** Outside the TUI and the app, `herdr-run` keeps `exec`-ing the command directly.
- **Rollout order.** The agent-mcp bump lands first, in the same PR or before it. Enabling `herdr.enabled` waits for
  agent-mcp#98 to merge.
- **Hosts.** Shared hosts are announced on the agent bus. Nothing is built or deployed on p510 beyond the standing
  agent-mcp approval.

## Open questions

1. **Should stderr stream live too?** Recommendation: no. agent-mcp keeps only a bounded tail of stderr and reads
   no protocol on it, and keeping it at the end avoids interleaving it with stdout in the pane.
2. **One PR or two?** Option A: one PR with the `herdr-run` fix, the agent-mcp bump and `herdr.enabled = true`.
   Option B: two PRs. Recommendation: one PR, merged after agent-mcp#98, so the hosts never run a half-enabled
   setup.
