---
status: approved
issue: 3564
spec: spec/2026-12-10-3564-herdr-run-stream.md
tiers:
  1: "heavy: process I/O of every delegated run (no byte lost or repeated, no hang); regression check is herdr-run-test.sh"
  2: "light: documentation in two files, under 40 lines; check is markdownlint through the pre-commit hook"
  3: "light: a lock bump and one boolean; checks are the pinned rev, git apply --check and the p620 and razer builds"
  4: "standard: the live check from a Herdr app terminal, run by the manager"
coders:
  1: "codex: small tricky logic (byte-exact relay in a shell helper); the owner asked for Codex as a coder; independent of step 2"
  2: "agy: documentation; the owner asked for agy as a coder; independent of step 1, run after it in the same worktree"
reviewers:
  - "codex (plan): the agent-team plan review"
  - "agy (diff): reviews step 1, which Codex implemented"
  - "codex (diff): reviews step 2 (agy's) and step 3 (manager's: lock rev, patch check, flag), with step 4's recorded evidence; the owner asked for both providers as reviewers"
files:
  - home/development/herdr-run.sh
  - home/development/herdr-run-test.sh
  - home/development/agent-mcp.nix
  - docs/applications/herdr.md
  - docs/tooling/agent-mcp.md
  - flake.lock
  - pkgs/agent-mcp/herdr-observation.patch  # only if git apply --check fails on the bump
  - plan/2026-12-10-3564-herdr-run-stream.md
dependencies:
  - flake.lock  # agent-mcp bump to the agent-mcp#98 merge
---

# Plan: herdr-run streams stdout, so agent-mcp runs show as subagents in the Herdr app

Approved decisions, carried over from the spec:

- **The `relay` function** copies new stdout bytes itself, from a known offset, with no background process.
  - If `$dir/out` exists and has grown past `sent`:
    `dd if="$dir/out" iflag=skip_bytes,count_bytes skip="$sent" count="$n" status=none`, then advance `sent`.
  - If `dd` fails (the caller's stdout is gone), relaying stops for the rest of the run. Nothing is sent twice,
    and cleanup runs as today.
- **The wait loop** ticks every 0.2 s and relays on each tick. The liveness check keeps its 5 s period (every 25
  ticks) and two-miss rule. A late `out` is picked up on a later tick.
- **Normal end:** one last `relay` after `status` appears, then `err` to stderr as today. The final
  `cat "$dir/out"` goes away.
- **Lost run:** `lost()` relays the unread rest exactly once after `stop_group`, in place of `cat "$dir/out"`.
- **Cancel:** `interrupt()` is unchanged.
- **Unchanged:** headless `exec`, the stdin FIFO feeder, the runner and its pane `tail`, the watchdog, exit codes,
  and stderr at the end.
- **One PR,** merged after agent-mcp#98. It holds the fix, the agent-mcp bump pinned to the #98 merge SHA,
  `herdr.enabled = true`, and docs.
- **Rejected:** a background `tail --pid` relay, a second FIFO, attaching the backend to a pty, streaming stderr,
  and a separate PR for the flag.

Repo facts for the steps:

- `herdr-run` is built in `home/development/agent-run.nix:9-19` from `agent-env.sh` + `herdr-run.sh`, with
  `writeShellApplication`'s strict mode. Its `checkPhase` runs shellcheck and `herdr-run-test.sh`, with `python3`
  on the test `PATH` (`agent-run.nix:8`).
- To test without a build, assemble the tool the same way: `{ printf '#!/usr/bin/env bash\nset -o errexit -o
  nounset -o pipefail\n'; cat home/development/agent-env.sh home/development/herdr-run.sh; } > "$t/herdr-run" &&
  chmod +x "$t/herdr-run"`. Then run `bash home/development/herdr-run-test.sh "$t/herdr-run" </dev/null` and
  `shellcheck "$t/herdr-run"`.
- The test's TUI fakes are set up before `pane-io` (`herdr-run-test.sh:108-115`). The hc fakes (`hc`,
  `herdr-app`, `HC_TERMINAL_ID=lead`) are active from about line 475. The suite runs under `set -e`.
- The helper's relevant lines in `herdr-run.sh`:
  - `lost()`: line 94;
  - `report working`: line 314;
  - wait loop: lines 324-339;
  - `cat "$dir/out"`: line 342.
- The runner publishes `status` only after `wait "$cpid"` (line 223).

## Done when

| Outcome (intent) | Proven by | When |
|---|---|---|
| O1 stdout reaches the caller live and unchanged, in full at the end | `pane-stream`, `hc-stream` and `lost-drain` pass; all existing byte-exact cases pass | pre-merge |
| O2 exit code, stderr, cancel, watchdog and headless behave as today | the existing `herdr-run-test.sh` cases and `herdr-team-test.sh` pass | pre-merge |
| O3 `doctor --probe` passes for codex, agy and claude from an app terminal, and `herdr.enabled = true` on p620 and razer | step 4's probe output; step 3's diff and builds | pre-merge |
| O4 a delegated run shows as a subagent under the session while it works, and returns the same result | CLI: step 4's `hc ls --json` child with parent `HC_TERMINAL_ID` and `succeeded` asks | pre-merge |
| O4, seen by the owner | the owner sees the subagent row in the app after the deploy | post-merge |

## Steps

1. **`home/development/herdr-run.sh` and `home/development/herdr-run-test.sh`:** the relay, as above.
   - Add `relay()` near `lost()`, with `sent=0` set before the wait loop.
   - In `lost()`: after `stop_group`, call `relay` in place of `[[ -f $dir/out ]] && cat "$dir/out"`.
   - Wait loop (lines 324-339):
     - `sleep_for 0.2`, then `relay`;
     - liveness every 25 ticks;
     - update the loop's comment.
   - After the loop: `relay` in place of `cat "$dir/out"`.
   - Tests: a `python3` driver, written inline by the test with a heredoc into `$tmp`. It runs the tool with
     pipes, in a new session, under a 30 s deadline, and on timeout kills the session and exits 1. Cases:
     - **`pane-stream`** (after `pane-io`) and **`hc-stream`** (after `hc-io-status`). The command is
       `bash -c 'while IFS= read -r l; do printf "%s\n" "$l"; done'`. The driver:
       1. sends `one`;
       2. must read `one` within 10 s while the tool still runs;
       3. sends `two` and closes stdin;
       4. must read `two`, EOF and exit 0;
       5. checks the stdout bytes are exactly `one\ntwo\n`.
     - **`lost-drain`** (next to `pane-vanishes`, about line 143). The command writes `partial\0tail` with no
       newline, then the fake pane vanishes. Stdout must be exactly those bytes, once.
     - Each new case first runs alone against the unchanged helper (red): the stream cases time out, so they fail
       before the fix.

   → Red, per case: each new case fails against the original helper. Green: the assembled tool passes
   `herdr-run-test.sh` (all `ok`) and shellcheck.

   Deps: none.

   Traps:
   - strict mode: `sent` and `n` are integers; `((size > sent)) || return 0`;
   - `dd` failure must not abort the helper, so guard it and set a `relay_off` flag;
   - existing cases are byte-exact (`assert_bytes`), so the relay must add nothing;
   - the driver never opens a FIFO and bounds the whole case, not just reads.
2. **Docs:**
   - `docs/applications/herdr.md`, where `herdr-run`'s I/O is described: stdout streams live (within about
     0.2 s); stderr arrives at the end.
   - `docs/tooling/agent-mcp.md:57`: the `herdr.enabled` row is `true`: delegated runs go through `herdr-run` and
     show as subagents in the Herdr app and the TUI.

   → Markdownlint passes through the pre-commit hook.

   Deps: none.

   Traps: line length 120; no host or user names.
3. **The agent-mcp bump and the flag (manager),** after agent-mcp#98 merges:
   - `nix flake update agent-mcp`;
   - check that `jq -r '.nodes["agent-mcp"].locked.rev' flake.lock` equals the #98 merge SHA;
   - `git apply --check pkgs/agent-mcp/herdr-observation.patch` against that commit. Rebase the patch only if the
     check fails; it is listed in `files:` for that case;
   - `home/development/agent-mcp.nix:55`: `herdr.enabled = true;`.

   → `AGENT_BUS_ANNOUNCED=1 just test-host p620` and `just test-host razer` build. This also runs step 1's tests
   in `checkPhase`.

   Deps: 1; agent-mcp#98 merged.

   Traps: strip hunk header context text from a rebased patch (the pre-push spell check).
4. **Live check (manager),** before the merge, from this app terminal (`HC_TERMINAL_ID` set, `HERDR_ENV` unset,
   listed by `herdr-app ls`):
   - put the step 1 assembled `herdr-run` first on `PATH`;
   - use agent-mcp from the #98 branch, with an `AGENT_MCP_CONFIG` overlay `{"herdr":{"enabled":true}}`;
   - `doctor --probe` reports `herdr ok` for codex, agy and claude;
   - one ask per backend ends `succeeded`;
   - while each runs, `hc ls --json` shows a `<label>-…` terminal with parent `HC_TERMINAL_ID`, gone after it ends.

   → Outputs under `## Evidence`. These also complete agent-mcp#98's step 3. Codex's diff review reads them.

   Deps: 1.

## Post-merge

1. Announce on the agent bus. Build p620 and razer from the merged `main`, then switch them; 0 failed units on
   each. p510 only with the owner's explicit OK for this change.
2. The owner opens the Herdr app, delegates a run, and confirms the subagent row (the post-merge O4 row). Record it
   on #3564, agent-mcp#98 and #3559, then close #3564 and agent-mcp#98.

## Tests

- `herdr-run-test.sh` (assembled tool and `checkPhase`): all `ok`, including `pane-stream`, `hc-stream` and
  `lost-drain`.
- `herdr-team-test.sh`: all `ok`.
- p620 and razer build.
- Step 4's live check.

## Rollback

- Revert the merge and deploy.
- To keep the relay but stop Herdr mode, set `herdr.enabled = false` alone.

## Evidence

- 1 red: with the original helper, `pane-stream` times out (manager rerun; the suite stops there under `set -e`).
  Codex ran each new case alone: `pane-stream`, `hc-stream` and `lost-drain` each failed.
- 1 green: the assembled tool passes `herdr-run-test.sh`, all `ok` including `pane-stream`, `hc-stream`,
  `lost-drain` and `labels`, and shellcheck (manager rerun). Implemented by Codex (`gpt-6.2-astra`, high, tier heavy),
  run 77c5e3ec; the `claude` label by the manager (see Deviations).
- 4: from app terminal `t34` (`HERDR_ENV` unset, listed by `herdr-app ls`), with the step 1 `herdr-run` first on
  `PATH` and agent-mcp from the #98 branch with `herdr.enabled`:
  - `doctor --probe`: `herdr passes stdio through` for codex, agy and claude; `probes.json` herdr labels all `true`;
  - one ask each: `succeeded`;
  - children of `t34` while running: `codex-nl3khq` (t43), `agy-oqczga` (t46), `claude-evxjgb` (t48); none after.

- 2: markdownlint passes on both files (agy ran `markdownlint-cli2`; the pre-commit hook reruns it). Implemented by
  agy (`gemini-4-hydrogen-low`, tier light), run 9319e182; the manager added `claude-<suffix>` to the terminal names.

## Deviations

- Step 1: `herdr-run` accepted only the labels `codex` and `agy`, so agent-mcp's claude probe exited 2 (usage) and
  O3 failed for claude. `herdr-run.sh:2-7` now also accepts `claude`, with a `labels` test case. Found in step 4's
  live check; the manager made the change.
