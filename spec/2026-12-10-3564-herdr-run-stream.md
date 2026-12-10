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

(Revised after the Codex plan review, 2026-12-10. The earlier design used a background `tail --pid`. It could skip
the relay when `out` appeared late, drop the last bytes in `lost()`, and wait without a bound on a runner that kept
running after publishing its status.)

Today the helper waits for `$dir/status` in 1 s steps, then prints `$dir/out` in one go (line 342). The runner writes
the command's stdout to `out` and publishes `status` only after the command has exited (lines 200-223).

The helper copies new bytes itself, from a known offset, with no background process:

- **The `relay` function.** If `$dir/out` exists and has grown past `sent` bytes, it copies exactly the new bytes
  to stdout with `dd if="$dir/out" iflag=skip_bytes,count_bytes skip="$sent" count="$n" status=none`, then advances
  `sent`. It is binary-safe and adds nothing.
  - If `dd` fails (the caller's stdout is gone), relaying stops for the rest of the run, so no prefix is sent
    twice. The wait continues, so cleanup runs as today.
- **The wait loop** (lines 324-339) ticks every 0.2 s (`sleep_for 0.2`) and calls `relay` on each tick. The
  pane-and-runner liveness check keeps its 5 s period (every 25 ticks) and its two-miss rule. A late `out` is
  simply picked up on a later tick, so there is no startup deadline to miss.
- **Normal end.** After `status` appears, one last `relay` drains the rest; the writer has finished, because
  `status` is written after the command exits. Then `err` goes to stderr as today. The final `cat "$dir/out"` goes
  away.
- **Lost run** (`lost()`, line 94). After `stop_group` has stopped the writer, `relay` drains the unread rest
  exactly once, in place of `cat "$dir/out"`. Then `err` goes to stderr as today.
- **Cancel** (`interrupt()`) is unchanged: it never printed `out`, and the relay has no process to stop.

Not changed: the headless `exec` path, the stdin FIFO feeder, the runner (it still tails `out` and `err` into the
pane for the owner), the watchdog, exit codes, and stderr timing.

### 2. Tests in `home/development/herdr-run-test.sh`

A `python3` driver (already in the test `PATH`) runs each new case with pipes, not FIFOs, under a hard deadline. On
timeout it kills the helper's process group and fails. The cases:

- **`pane-stream` and `hc-stream`.** The command echoes each line it reads. The driver:
  1. sends `one`;
  2. must read `one` back within 10 s, while the command still runs;
  3. sends `two` and closes stdin;
  4. must read `two`, then EOF, then exit 0;
  5. checks the stdout bytes exactly.
- **`lost-drain`.** The command writes a final unterminated binary suffix, then its pane vanishes. The output must
  equal the command's bytes exactly, with nothing repeated.

Each case is run separately before the fix (red), so one failure doesn't hide the others. Existing cases must still
pass: byte-exact I/O, status, cancel, lost and headless.

### 3. Enable agent-mcp's Herdr mode

- `flake.lock`: bump agent-mcp to the agent-mcp#98 merge, and check that the lock's `rev` equals the merge SHA.
  That merge carries the `HC_TERMINAL_ID` gate and the cleanup probe.
- Check the herdr patch with `git apply --check`, as on every bump. If it doesn't apply, rebase
  `pkgs/agent-mcp/herdr-observation.patch`.
- `home/development/agent-mcp.nix:55`: `herdr.enabled = true`.

### 4. Docs

- `docs/applications/herdr.md`: `herdr-run` streams stdout live; stderr comes at the end.
- `docs/tooling/agent-mcp.md`: the `herdr.enabled` row is now `true`, and says Herdr mode works from the TUI and
  the app.

## Alternatives rejected

- **A background `tail -c +1 -f --pid=<runner>` relay** (the first draft): it could miss a late `out`, it can't say
  how many bytes it has sent (so `lost()` could drop or repeat the end), and it waits without a bound on a runner
  that is still alive after publishing `status`.
- **Relaying through a second FIFO, with the runner writing the command's stdout to it:** a FIFO blocks the command
  when nobody reads it. That breaks the pane's own `tail` view.
- **Running the backend directly in the pane with its stdio attached to the caller:** hc terminals give the command
  a pty. That would turn agent-mcp's byte protocols into terminal I/O (CRLF, echo).
- **Streaming stderr too:** it interleaves stderr with stdout for no protocol gain (intent, open question 1).
- **A separate PR for `herdr.enabled`:** it would leave a window with the fix deployed but the mode off, or the mode
  on before the bump (intent, open question 2).

## Risks

- **Latency.** Output reaches the caller within about 0.2 s, not instantly. agent-mcp's probe allows 20 s, and its
  protocols don't depend on sub-second replies.
- **Polling cost.** One `stat` every 0.2 s per running delegated run, and `dd` only when `out` has grown.
- **Output order for existing callers** (second-opinion fallback reviews, `herdr-team`): stdout now arrives before
  stderr, not after it. None of them parses the interleaving.
- **Hosts.** p620 and razer get the mode. p510 gets the same home configuration, but it is built and switched only
  with the owner's explicit OK for this change.
- **agent-mcp#98 not yet merged.** This PR waits for it, and the bump pins the merge SHA.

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
