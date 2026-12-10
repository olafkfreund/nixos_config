---
status: approved
issue: 3564
intent: intent/2026-12-10-3564-herdr-run-stream.md
---

# Spec: herdr-run streams stdout, so agent-mcp runs show as subagents in the Herdr app

## Design

Both open questions take the recommended answer: stderr stays at the end, and everything ships in one PR merged after
agent-mcp#98.

### 1. Live stdout relay in `home/development/herdr-run.sh`

Today the helper waits for `$dir/status`, then prints `$dir/out` in one go (line 342). The runner writes the
command's stdout to `out`, and creates the file (`: > out`, line 200) after it writes `runner.pid` (line 138).

The helper changes as follows:

- **Start the relay.** Once the pane or hc terminal has the runner (just before the wait loop at line 324, on both
  the TUI and hc paths), wait for `$dir/runner.pid` and `$dir/out`. Use the same bounded `sleep_for` steps as the
  claim wait. If they never appear, the existing lost-run handling applies. Then start
  `tail -c +1 -s 0.2 -f --pid="$runner_pid" "$dir/out" &` as a background job and keep its pid.
  - `-c +1` sends every byte from the start, unchanged.
  - `--pid` makes tail exit by itself once the runner has exited, after a last read to the end of the file. So
    nothing at the end is lost, and no relay outlives the run.
- **Normal end.** After `$dir/status` appears, `wait` for the relay, then print `err` to stderr as today, report
  idle, close the pane and exit with the command's code. The final `cat "$dir/out"` goes away.
- **Lost run** (`lost()`, line 94). If the relay started, stop it and don't print `out` again, because it was already
  streamed. Otherwise print `out` as today. `err` is printed as today.
- **Cancel** (`interrupt()`, EXIT `cleanup()`). The relay is a background job, so the existing `stop_jobs` stops
  it. The rest is unchanged.

Not changed: the headless `exec` path, the stdin FIFO feeder, the runner (it still tails `out` and `err` into the
pane for the owner), the watchdog, exit codes, and stderr timing.

### 2. Tests in `home/development/herdr-run-test.sh`

A streaming case runs on both the TUI path and the hc path, using the script's existing fakes. The command prints a
line, then blocks reading a second line from stdin. The test:

1. sends the first input;
2. reads that output line back while the command is still running;
3. only then sends the second line and checks the final output and exit code.

Before the fix, step 2 times out.

Existing cases must still pass: status, exit code, stderr, cancel, lost and headless.

### 3. Enable agent-mcp's Herdr mode

- `flake.lock`: bump agent-mcp to the agent-mcp#98 merge. That merge carries the `HC_TERMINAL_ID` gate and the
  cleanup probe. Check the herdr patch with `git apply --check`, as on every bump.
- `home/development/agent-mcp.nix:55`: `herdr.enabled = true`.

### 4. Docs

- `docs/applications/herdr.md`: `herdr-run` streams stdout live; stderr comes at the end.
- `docs/tooling/agent-mcp.md`: the `herdr.enabled` row is now `true`, and says Herdr mode works from the TUI and
  the app.

## Alternatives rejected

- **Relay through a second FIFO, with the runner writing the command's stdout to it:** a FIFO blocks the command
  when nobody reads it. That breaks the pane's own `tail` view, and it adds a second reader-ordering problem. A file
  plus `tail --pid` keeps today's runner unchanged.
- **Running the backend directly in the pane with its stdio attached to the caller (`hc run` attach):** hc terminals
  give the command a pty. That would turn agent-mcp's byte protocols into terminal I/O (CRLF, echo).
- **Streaming stderr too:** it interleaves stderr with stdout in the helper's output for no protocol gain (intent,
  open question 1).
- **A separate PR for `herdr.enabled`:** it would leave a window with the fix deployed but the mode off, or the
  mode on before the bump (intent, open question 2).

## Risks

- **A relay that never ends.** If the runner pid is reused before tail checks it, tail could run on. `--pid`
  checks every 0.2 s, and pid reuse within that window is negligible. The final `wait` is bounded, because the
  helper's own traps still stop jobs on a signal.
- **Output order for existing callers** (second-opinion fallback reviews, `herdr-team`): stdout now arrives before
  stderr, not after it. None of them parses the interleaving.
- **Hosts.** p620 and razer get the mode. p510 gets the same home configuration; no app runs there, and the TUI
  path is the same code with the same tests.
- **agent-mcp#98 not yet merged.** This PR waits for it, and the bump pins the merge commit.

## Verification

- `bash home/development/herdr-run-test.sh <built herdr-run>`: all `ok`. The new streaming case fails before the
  fix and passes after it.
- `bash home/development/herdr-team-test.sh <built herdr-team>`: all `ok`.
- `AGENT_BUS_ANNOUNCED=1 just test-host p620` and `just test-host razer`: both build.
- **Live, before the merge.** From a Herdr app terminal on p620, with the branch's `herdr-run` on `PATH` and agent-mcp
  from the #98 branch:
  - `agent-mcp doctor --probe` reports `herdr ok` for codex, agy and claude;
  - one ask per backend ends `succeeded`;
  - while each runs, `hc ls --json` shows a `<label>-…` terminal whose parent is the session, gone after it ends.
- **After the deploy.** The owner sees the subagent row in the app, the check #3559 deferred to here (O1). Then
  agent-mcp#98, #3564 and #3559's leftovers are closed.
