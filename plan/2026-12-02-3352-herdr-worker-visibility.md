---
status: draft
issue: 3352
spec: spec/2026-12-02-3352-herdr-worker-visibility.md
coders:
  1: "codex — track native Codex subagents by identity and restore their sidebar count"
  2: "codex — package Zoetrope and verify its Codex graph"
  3: "codex — expose managed run metadata and build the Herdr run view"
reviewers:
  - "claude (plan) — verify lifecycle, origin, and test coverage"
  - "claude (diff) — independently check both launch paths and lifecycle handling"
tiers:
  1: "heavy — concurrent hook events can otherwise corrupt session state"
  2: "standard — pinned Rust package and existing Herdr plugin integration"
  3: "heavy — crosses CLI, run persistence, and host/session boundaries"
  4: "heavy — verifies and activates the fleet configuration"
files:
  - modules/programs/claude-code-managed.nix
  - modules/programs/codex-herdr-subagents.py
  - modules/programs/codex-herdr-subagents.test.py
  - home/development/herdr.nix
  - pkgs/default.nix
  - pkgs/zoetrope/default.nix
  - pkgs/zoetrope/herdr-plugin.patch
  - pkgs/zoetrope/tests/*
  - overlays/default.nix
  - pkgs/agent-mcp/herdr-observation.patch
  - home/development/codex-agent-mcp.sh
  - home/development/codex-agent-mcp.test.sh
  - home/development/claude-code-mcp.nix
  - home/development/herdr-runs.py
  - home/development/herdr-runs.test.py
  - docs/applications/herdr.md
  - docs/tooling/agent-mcp.md
  - plan/2026-12-02-3352-herdr-worker-visibility.md
dependencies:
  - pkgs/zoetrope/default.nix
---

# Plan: Show Codex workers in Herdr TUI

Show native Codex workers under their own session with a count and inspectable
graph. Keep interactive panes as they are. Show managed agent-mcp runs in a
read-only Herdr terminal view, with status events and origin when verified.
Use p620 and razer only. Keep Handoff, review, cancellation and guard behavior.

## Steps

1. In `modules/programs/claude-code-managed.nix` (managed Codex hook entries
   and executable wrappers around lines 1217–1265), route Codex's
   SubagentStart, SubagentStop, SessionStart and SessionEnd to the dedicated
   `codex-herdr-subagents.py`. Decode only event, parent identity and child
   ID from the hook envelope. Use the installed Codex payload and a live
   hook fixture to verify the parent's identity, using Herdr's current pane
   agent-session value to prevent misattribution if the hook session ID is
   the child's. Validate the pane and its terminal/session identity, keep
   membership per parent, lock the read/modify/write, and make repeated
   or reordered start/stop events idempotent by child ID. Retain terminal
   child IDs for the lifetime of the parent so a late start cannot resurrect
   a stopped child. Reconcile on session start, remove any old pane token on
   verified parent replacement or end, and leave membership in place on a
   turn end or client detach. Fail quietly if the event or Herdr pane cannot
   be associated safely. Restore the `$agents` token on a Codex-specific
   row under `rows_by_agent` in `home/development/herdr.nix`, preserving the
   look of the existing Codex row, and restore it on the Claude row that
   already emits a count. Leave Claude's hook logic and ordinary panes
   alone. Run the Python regression fixtures for concurrent and duplicate
   events, stop-before-start, cancellation, reconnect and reuse.

2. Package the Zoetrope source pinned at the installed plugin's
   `b1f31dd26bd4e9e513885e39edb78d0850a5d1fe` revision in
   `pkgs/zoetrope/default.nix` and register it in `pkgs/default.nix`. Use
   `buildRustPackage` with the source and Cargo dependency hashes. Wire the
   two existing Zoetrope shortcuts in `home/development/herdr.nix` to the
   declarative plugin launchers and absolute store executable, using a
   small launcher patch if needed. Preserve overlay and tab behavior.
   Test the real package and plugin against a Codex parent plus children
   transcript fixture, and verify that the live graph opens from a Codex
   pane without relying on a Cargo-installed binary. Codex's native
   subagent switcher remains available in the pane.

3. In `overlays/default.nix`, apply a small source patch to the pinned
   agent-mcp package. In the patch, record optional display-only origin
   metadata at run creation, from the server's inherited Herdr context,
   after validating owner, host, Herdr session and live pane/terminal
   identity. Keep origin out of the worker environment and policy.
   Expose optional origin through existing list/show projections and expose
   a metadata-only event cursor for the local CLI using the same projection
   as `run_status`. Retain compatibility with old records. Pass the exact
   needed Herdr context on managed Codex and Claude MCP launches. Update
   the Codex registration and its shell test for a narrow migration of the
   existing managed stanza, preserving custom entries. Reuse existing
   same-user run list/state and event data in a stdlib terminal view
   (`home/development/herdr-runs.py`), opened on demand by a Herdr binding.
   Compute the active count from queued, running and cancelling runs.
   Render one row per run with backend, kind, role, elapsed time and state.
   Support opening the timestamp/type timeline and retain terminal status in
   recent history. Show unmatched origins at host level. Run the view on the
   owning workspace host and refresh on reopen or reconnect. Do not include
   prompt, transcript, cwd or environment contents in the UI. Document
   both entry points, what is visible, and how to verify them. Test
   simultaneous runs, original and stale owners, older records, lifecycle and
   cursor replay, privacy filtering, and missing Herdr. Verify that guard,
   worker process group, run routing and cancellation tests still pass.

4. The manager runs `just validate` and builds p620 and razer. Before host
   activation, check and announce on the agent bus and use the fleet
   deployment procedures. In an isolated Herdr session, start two native
   Codex children and one managed worker concurrently. Observe each,
   inspect progress, cancel one, complete another and reconnect. Exercise
   managed dispatch from Codex and Claude and from outside Herdr. Check a
   remote workspace or isolated second Herdr session for correct ownership.
   Confirm the graph and ordinary pane control on both hosts. Existing
   workers and sessions must be left running during checks.

## Tests

Run the two new Python test files with `python3 -I`, the Codex registration
test with Bash, the patched agent-mcp tests and the Zoetrope fixture test.
Then run `just validate`, the p620 and razer host builds, and the live
visibility checks in steps 2 and 4. Record the model versions, which host
owned the pane, and start/finish/cancel observations without saving prompts.

## Rollback

Revert the integration and reactivate the previous host configuration.
The optional origin field remains readable as ordinary run history.
If a display problem occurs, close the viewer. Worker runs retain their
original lifecycle and can still be inspected through agent-mcp and Codex.

## Deviations

None yet.
