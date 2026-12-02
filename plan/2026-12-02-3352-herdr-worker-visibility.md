---
status: approved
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
   `codex-herdr-subagents.py`. First capture the event kinds and identity
   fields from a harmless native worker in an isolated pane on the installed
   Codex version. Include a child completing, cancelling and receiving
   follow-up work. Confirm which parent, child and turn fields are stable
   before using them. Use the validated root thread identity and Herdr's
   terminal ID to bind each generation of the pane. The pane's mutable
   agent-session value is corroborating evidence only. Reject child
   SessionStart and SessionEnd as parent lifecycle events, including when
   the child has overwritten that mutable value.
   Decode only event type and the needed IDs. Lock membership updates per
   verified parent and use child/execution identity to make duplicate and
   reordered events harmless without suppressing a legitimate new turn.
   Reconcile on verified root-session replacement or end. Keep active work
   across a parent turn ending or a TUI client detaching. The hook emits
   no stdout and ignores events it cannot associate safely. Restore the
   `$agents` token on a Codex row based on the default Herdr Radar layout
   in `home/development/herdr.nix` and on the existing Claude row. Keep the
   Claude hooks and ordinary panes intact. Check the rendered TOML for both
   tokens so regenerating the Radar block cannot silently drop them.
   Run fixtures for child session start/end in the parent pane, duplicate
   and concurrent events, stop-before-start, follow-up, cancellation,
   silence on stdout, reconnect and pane reuse.

2. Package the Zoetrope source pinned at the installed plugin's
   `b1f31dd26bd4e9e513885e39edb78d0850a5d1fe` revision in
   `pkgs/zoetrope/default.nix` and register it in `pkgs/default.nix`. Use
   `buildRustPackage` with the source and Cargo dependency hashes. Wire the
   two existing Zoetrope shortcuts in `home/development/herdr.nix` to the
   declaratively installed plugin launchers and absolute store executable.
   Provide a patched copy of the pinned plugin in the same package output,
   with its own managed plugin ID and a stable Home Manager link. Register
   that link idempotently in the per-user Herdr plugin registry and target it
   from the existing bindings. Retain the user's existing plugin entry.
   Verify the registry and both bindings use the managed copy even if
   `~/.cargo/bin/zoe` precedes the system profile. Preserve overlay and tab
   behavior.
   Test the real package and plugin against a Codex parent plus children
   transcript fixture, and verify that the live graph opens from a Codex
   pane without relying on a Cargo-installed binary. Codex's native
   subagent switcher remains available in the pane.

3. In `overlays/default.nix`, apply a small source patch to the pinned
   agent-mcp package. In the patch, record optional display-only origin
   metadata at run creation, from the server's inherited Herdr context,
   after validating owner, host, Herdr session and live pane/terminal
   identity. Keep origin out of the worker environment and policy.
   Add a dedicated `runs observe` CLI read path that reads existing run
   files directly, shares the metadata projection of `run_status`, and
   provides list and per-run event cursor views. Never instantiate the
   run manager for this path: it creates/chmods directories and its
   default reconciliation can reap a worker. Treat an absent store as an
   empty view. Keep the existing CLI and MCP operations unchanged.
   Retain compatibility with old records. Pass the exact
   needed Herdr context on managed Codex and Claude MCP launches. Update
   the Codex registration and its shell test for a narrow migration of the
   existing managed stanza, preserving custom entries. Use only the
   observation interface in a stdlib terminal view
   (`home/development/herdr-runs.py`), opened on demand by a Herdr binding.
   Compute the active count from queued, running and cancelling runs.
   Render one row per run with backend, kind, role, elapsed time and state.
   Support opening the timestamp/type timeline and retain terminal status in
   recent history. At display time recheck the recorded Herdr instance,
   terminal and parent identity against live pane ownership. Show unmatched
   origins at host level. Verify that the binding launches on the owning
   workspace host with a hostname probe. If a client-side binding cannot
   do so, use a terminal command in an owned pane on the selected server
   and expose the command in the docs. Refresh on reopen or reconnect.
   Do not include
   prompt, transcript, cwd or environment contents in the UI. Document
   both entry points, what is visible, and how to verify them. Test
   simultaneous runs, original and stale owners, older records, lifecycle and
   cursor replay, privacy filtering, and missing Herdr. Test pane reuse
   after a run is recorded. Check that observing a missing store or a
   simulated orphan leaves run metadata, directory modes, locks and running
   process groups unchanged. Run the pinned package's `npm run check`
   against the patched source through the package's check phase to exercise
   the new observer along with guard, worker process group, routing and
   cancellation regressions.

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
test with Bash, agent-mcp's `npm run check` in the patched package and the
Zoetrope fixture test.
Then run `just validate`, the p620 and razer host builds, and the live
visibility checks in steps 2 and 4. Record the model versions, which host
owned the pane, and start/finish/cancel observations without saving prompts.

## Rollback

Revert the integration and reactivate the previous host configuration.
The optional origin field remains readable as ordinary run history.
Restore the previous environment-name list in the exact managed Codex MCP
stanza if rolling back the registration migration. Remove the added managed
Zoetrope plugin registry entry if it persists after activation.
If a display problem occurs, close the viewer. Worker runs retain their
original lifecycle and can still be inspected through agent-mcp and Codex.

## Deviations

- The Codex 0.173.0 live fixture emitted no start hook for an existing
  child's follow-up and no stop hook when a child was interrupted. Step 1
  keeps the verified hooks and adds one read-only, pane-scoped observer.
  It uses Codex's recorded child relationships and turn lifecycle events
  to reconcile activity, expires its Herdr token if observation stops, and
  retires on root replacement or pane loss. A live Codex 0.173.0 fixture
  with a local test provider and disposable Herdr 0.9.5 server measured
  counts of 0, 2, 1, 0, 1, 0 across spawn, interrupt, completion and
  follow-up.
- Step 3 also updates `home/development/codex-cli.nix` to supply the
  pinned Python interpreter to the managed registration migration.
  A live Codex MCP request carried its origin ID in per-call metadata
  and did not inherit the thread ID through stdio. Verify the per-call
  identity against the live pane. Keep unmatched runs at host level.
- P620's existing managed stanza had been serialized by Codex with reordered
  fields and a floating-point timeout. Match the existing settings after
  parsing, amend only the environment list, and check that the resulting
  settings differ only in that list.
