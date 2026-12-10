---
status: draft
issue: 3564
spec: spec/2026-12-10-3564-herdr-run-stream.md
tiers:
  1: "heavy: process lifecycle (a background relay that must end with the run and lose no bytes); regression check is herdr-run-test.sh"
  2: "light: documentation in two files, under 40 lines; check is markdownlint through the pre-commit hook"
  3: "light: a lock bump and one boolean; check is the p620 and razer builds"
  4: "standard: the live check from a Herdr app terminal, run by the manager"
coders:
  1: "codex: small tricky logic (process lifecycle in a shell helper); the owner asked for Codex as a coder; independent of step 2"
  2: "agy: documentation; the owner asked for agy as a coder; independent of step 1, so it runs after step 1 in the same worktree"
reviewers:
  - "codex (plan): the agent-team plan review"
  - "agy (diff): reviews step 1, which Codex implemented"
  - "codex (diff): reviews step 2, which agy implemented; the owner asked for both providers as reviewers"
files:
  - home/development/herdr-run.sh
  - home/development/herdr-run-test.sh
  - home/development/agent-mcp.nix
  - docs/applications/herdr.md
  - docs/tooling/agent-mcp.md
  - flake.lock
  - plan/2026-12-10-3564-herdr-run-stream.md
dependencies:
  - flake.lock  # agent-mcp bump to the agent-mcp#98 merge
---

# Plan: herdr-run streams stdout, so agent-mcp runs show as subagents in the Herdr app

Approved decisions, carried over from the spec:

- **The relay.** `herdr-run`'s helper streams the command's stdout live with
  `tail -c +1 -s 0.2 -f --pid="$runner_pid" "$dir/out" &`, on both the TUI path and the hc path.
  - It starts once `$dir/runner.pid` and `$dir/out` exist.
  - `--pid` ends tail once the runner has exited, after a last read to the end of the file. Nothing at the end is
    lost, and no relay outlives the run.
  - The final `cat "$dir/out"` goes away. After `status` the helper `wait`s for the relay, then prints `err` as
    today.
- **Lost run.** `lost()` doesn't print `out` again once the relay has started (it stops the relay instead), and
  prints it as today otherwise.
- **Cancel.** `interrupt()` and `cleanup()` stop the relay through the existing `stop_jobs`.
- **Unchanged:** headless `exec`, the stdin FIFO feeder, the runner and its pane `tail`, the watchdog, exit codes,
  and stderr at the end.
- **One PR,** merged after agent-mcp#98. It holds the fix, the agent-mcp bump to the #98 merge, `herdr.enabled =
  true`, and docs.
- **Rejected:** a second FIFO for stdout, attaching the backend to a pty, streaming stderr, and a separate PR for
  the flag.

Repo facts for the steps:

- `herdr-run` is built in `home/development/agent-run.nix:9-19` from `agent-env.sh` + `herdr-run.sh`, with
  `writeShellApplication`'s strict mode. Its `checkPhase` runs shellcheck and `herdr-run-test.sh`.
- To test without a build, assemble the tool the same way: `{ printf '#!/usr/bin/env bash\nset -o errexit -o
  nounset -o pipefail\n'; cat home/development/agent-env.sh home/development/herdr-run.sh; } > "$t/herdr-run" &&
  chmod +x "$t/herdr-run"`. Then run `bash home/development/herdr-run-test.sh "$t/herdr-run" </dev/null` and
  `shellcheck "$t/herdr-run"`.
- The test's TUI fakes are set up before `pane-io` (`herdr-run-test.sh:108-115`). The hc fakes (`hc`,
  `herdr-app`, `HC_TERMINAL_ID=lead`) are set up before `hc-io-status` (`:470-490`).
- The helper's relevant lines in `herdr-run.sh`:
  - `lost()`: line 94;
  - runner: `runner.pid` at line 138, `: > out` at line 200;
  - wait loop: lines 324-339;
  - `cat "$dir/out"`: line 342.

## Steps

1. **`home/development/herdr-run.sh` and `home/development/herdr-run-test.sh`:** the relay, as above.
   - In the helper, just before `report working` (about line 313), which both paths reach:
     - wait in `sleep_for 0.5` steps (at most about 10 s, scaled) for `$dir/runner.pid` and `$dir/out`;
     - read `runner_pid`;
     - start the relay and record its pid in `relay_pid`;
     - if the files never appear, leave the relay unset; the wait loop's lost handling covers it.
   - Replace `cat "$dir/out"` (line 342) with `wait "$relay_pid"` when the relay is set, else `cat "$dir/out"`.
   - In `lost()`, stop the relay if it is set, and print `out` only when it wasn't.
   - Tests: add a `pane-stream` case after `pane-io`, and an `hc-stream` case after `hc-io-status`. In each:
     - the command is `bash -c 'printf "first\n"; read -r line; printf "%s\n" "$line"'`;
     - its stdin is a FIFO the test holds open, and its stdout is read through another FIFO;
     - the test reads `first` within a few seconds while the command still runs (the test writes nothing yet);
     - then it writes `second`, and checks the remaining output `second`, exit code 0, and no leftover `tail`
       process from the run.

   → Red: the stream cases time out before the fix. Green: the assembled tool passes `herdr-run-test.sh` (all
   `ok`) and shellcheck.

   Deps: none.

   Traps:
   - strict mode: an unset `relay_pid` must not abort; use `${relay_pid:-}`;
   - `$dir` is removed by `cleanup` on EXIT, so `wait` for the relay before exiting;
   - the test must not hang if the relay is broken: bound every read with `timeout` or `read -t`;
   - existing cases are byte-exact (`assert_bytes`), so the relay must add nothing.
2. **Docs:**
   - `docs/applications/herdr.md`, in the section that describes `herdr-run`'s I/O: stdout streams live; stderr
     arrives at the end.
   - `docs/tooling/agent-mcp.md:57`: the `herdr.enabled` row is `true`: delegated runs go through `herdr-run` and
     show as subagents in the Herdr app and the TUI.

   → Markdownlint passes through the pre-commit hook.

   Deps: none.

   Traps: line length 120; no host or user names.
3. **The agent-mcp bump and the flag (manager),** after agent-mcp#98 merges:
   - `nix flake update agent-mcp`;
   - `git apply --check pkgs/agent-mcp/herdr-observation.patch` against the new agent-mcp commit;
   - `home/development/agent-mcp.nix:55`: `herdr.enabled = true;`.

   → `AGENT_BUS_ANNOUNCED=1 just test-host p620` and `just test-host razer` build. This also runs step 1's tests
   in `checkPhase`.

   Deps: 1; agent-mcp#98 merged.

   Traps: if the herdr patch doesn't apply, rebase it as in earlier bumps and strip hunk header context text.
4. **Live check (manager),** before the merge, from this app terminal (`HC_TERMINAL_ID` set, `HERDR_ENV` unset,
   listed by `herdr-app ls`):
   - put the step 1 assembled `herdr-run` first on `PATH`;
   - use agent-mcp from the #98 branch, with an `AGENT_MCP_CONFIG` overlay `{"herdr":{"enabled":true}}`;
   - `doctor --probe` reports `herdr ok` for codex, agy and claude;
   - one ask per backend ends `succeeded`;
   - while each runs, `hc ls --json` shows a `<label>-…` terminal with parent `HC_TERMINAL_ID`, gone after it ends.

   → Outputs under `## Evidence`. These also complete agent-mcp#98's step 3.

   Deps: 1.

## Post-merge

1. Announce on the agent bus. Build p620, razer and p510 from the merged `main`, then switch them; 0 failed units
   on each.
2. The owner opens the Herdr app, delegates a run, and confirms the subagent row (#3559's O1). Record it on #3564,
   agent-mcp#98 and #3559, then close #3564 and agent-mcp#98.

## Tests

- `herdr-run-test.sh` (assembled tool and `checkPhase`): all `ok`, including `pane-stream` and `hc-stream`.
- `herdr-team-test.sh`: all `ok`.
- p620 and razer build.
- Step 4's live check.

## Rollback

- Revert the merge and deploy.
- To keep the relay but stop Herdr mode, set `herdr.enabled = false` alone.

## Evidence

None yet.

## Deviations

None yet.
