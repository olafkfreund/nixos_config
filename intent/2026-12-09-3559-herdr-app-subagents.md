---
status: approved
issue: 3559
author: olafkfreund
---

# Intent: delegated agent runs show as subagents in the Herdr app

## Problem

When a Claude session in the Herdr app delegates work through agent-mcp (`handoff`, `second-opinion`, scouts), the
Codex, Claude or agy run is invisible in the app. The owner cannot see that it is working, what it is doing, or that
it failed. Two causes:

- `home/development/agent-mcp.nix:55` turns agent-mcp's Herdr mode off (`herdr.enabled = false`), so every run is a
  headless child process. The Agents panel (`freund-agents`) lists only hc terminals, and nests a terminal under the
  agent whose terminal is its `parent`.
- With Herdr mode on, runs go through `herdr-run`, whose hc path names its terminal `↳ <label>`. Current hc rejects
  that name, so `herdr-run` silently falls back to headless (`home/development/herdr-run.sh:264`).

## Proposed outcome

- **O1.** While a delegated run started from a Claude session in the Herdr app is working, it appears in the Agents
  panel nested under that session's row, named by its backend, with its state; it leaves the list when the run ends.
- **O2.** A delegated run returns the same result as today: verdict, final text, changed files and exit state are
  unchanged by running in a terminal.
- **O3.** Where there is no Herdr app or herdr TUI (a plain shell, SSH, CI), delegated runs still run headless as
  today.
- **O4.** `herdr-run`'s fallback reviews, the other user of the same hc path, also show as subagents.

## Affected users and systems

- p620 and razer (agent-mcp and the Herdr app run there); p510 is not touched.
- `home/development/agent-mcp.nix`, `home/development/herdr-run.sh`, possibly `freund-agents` in
  `home/development/herdr-app/mods/`, and `docs/tooling/agent-mcp.md`, `docs/applications/herdr.md`.
- Every session that delegates: the owner's Claude sessions and the other agents on these hosts.

## Constraints

- Reviews and asks stay read-only, and the coder guard and credential deny list keep applying to every run (AGENTS.md,
  Issue #2812).
- A run must never depend on the app: if the terminal cannot be made, the run goes headless, as `herdr-run` already
  does.
- No change to agent-mcp itself unless this repo cannot do it; agent-mcp is its own project.

## Open questions

Answered by the owner ("fix all that right now, starting with agent-mcp settings so it works in herdr-app, then do
everything else"):

1. The Herdr app first; the herdr TUI path of `herdr-run` keeps working and is not made worse.
2. The smaller findings are in scope: integration refresh beyond claude, codex and agy, `HERDR_AGENT` on wrapped
   launches, and the doc's state-reporting claim. Each is checked before it is changed.
