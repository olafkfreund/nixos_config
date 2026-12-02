---
status: approved
issue: 3352
intent: intent/2026-12-02-3352-herdr-worker-visibility.md
---

# Spec: Show Codex workers in Herdr TUI

## Design

### Native Codex threads

Restore the active-worker token to the Codex row in the managed Herdr Radar
configuration. Use the existing Codex SubagentStart and SubagentStop hooks.
Track child IDs within the parent session and pane so duplicate events,
simultaneous workers and pane reuse cannot corrupt the count. Clear state
when the parent session ends, and retain active children across a parent
turn ending or a TUI client disconnecting. Preserve the Claude hooks and
interactive Codex pane behavior.

Provide individual inspection through the existing Zoetrope graph shortcuts
and Codex's native subagent switcher. Package the compatible Zoetrope
executable declaratively and make the Herdr plugin launch it. Verify against
current Codex transcript fixtures and a live local session.

### Managed runs

Add an on-demand, read-only Herdr TUI run view. Show one entry per agent-mcp
run ID with backend, kind, role, elapsed time and state. Use existing status
events to show the timestamps and types of activity. Exclude terminal runs
from the active count and make their final state available in recent history.
Read the existing run store on open and reconnect, including runs started
outside Herdr. The view displays status and event metadata only.

When the calling CLI starts agent-mcp inside Herdr, retain enough origin
information with each run to associate it with the correct parent. Pass only
the Herdr identifiers needed for host, session and pane matching. Verify
that the pane still has the recorded owner. Runs with stale or missing
origins, including older records, appear at the host level. Remote workspaces
read state on the session's owning host. Opening the run view is explicit,
and starting background workers leaves focus alone.

Keep approved-plan Handoff, review routing, process ownership, cancellation,
guard probes and allowlists in place. The view reads status without launching
or rerunning workers. It covers managed work from either Codex or Claude and
uses Herdr's existing detection for interactive Codex panes.

## Alternatives rejected

- Flipping agent-mcp's Herdr wrapper switch. Its stdio probe requires the
  wrapper and command to share a process group. The installed herdr-run
  creates a separate process group for cleanup.
- Starting pane sessions for native children. Codex child threads already
  have a lifecycle and transcript. A second process would duplicate work.
- Deriving managed runs from prompts or process names. The run store has
  stable identities and authoritative status.

## Risks

Codex hook events can repeat or arrive concurrently. Membership updates need
to be atomic. Pane identity can change as sessions restart, so stale origins
must never be assigned to a different worker. The viewer must expose only
metadata from the owning account and must leave worker execution unaffected.

## Verification

- Exercise native membership with concurrent starts, duplicate events,
  completion, cancellation and parent teardown. Verify that Claude's count
  and interactive Codex pane controls continue to work.
- Test managed status with simultaneous runs, terminal transitions, missing
  origin, distinct Herdr sessions and reconnection. Verify that status
  displays contain no prompts, transcripts or environment values.
- In Herdr TUI, run two native Codex children alongside an agent-mcp worker.
  Identify each worker, inspect its progress, cancel one, and reattach the
  TUI. Repeat managed dispatch from the other parent CLI and check a run
  started outside Herdr.
- Build the declared graph executable and verify it opens the Codex
  transcript from the configured Herdr binding. Run `just validate`.
  Build and verify the display on p620 and razer.
