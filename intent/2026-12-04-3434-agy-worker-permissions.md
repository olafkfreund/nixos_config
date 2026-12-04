---
status: draft
issue: 3434
author: olafkfreund
---

<!-- markdownlint-disable MD013 -->

# Intent: let agent-mcp's agy workers run without permission prompts

## Problem

Work handed to agy through agent-mcp (`kind: implement`, role `worker`) fails with `denied_actions` and produces nothing.

- **Example:** run `554ebfea` on 2026-12-04 made five tool calls that succeeded. agy then refused an action it would have had to ask about, ended its turn with no text, and agent-mcp failed the run.
- **Why:** headless agy cannot ask. agent-mcp passes `--dangerously-skip-permissions` to an agy implement run only when `roles.worker.agy.permission_mode` is `bypassPermissions` in its config.
- **What is missing:** this repo writes that config in `home/development/agent-mcp.nix:25-30`. It has options for Claude Code workers (`agentMcpClaudeWorker`) and Codex workers (`agentMcpCodexWorker`), but none for agy, so the setting is never written.
- **Policy:** the owner's decision in #2812 is that agy runs with skip-permissions on every launch path. The missing option is a gap, not a choice.

## Proposed outcome

- An agy worker that agent-mcp starts on the owner's hosts runs without permission prompts, as Claude Code and Codex workers already do.
- A handed-off agy step finishes with a diff, or fails for a reason other than `denied_actions`.
- The setting is a per-user option next to the other two, so going back is a one-line change.

## Affected users and systems

- `Users/common/features.nix`: the worker options.
- `home/development/agent-mcp.nix`: the generated `~/.config/agent-mcp/config.json`.
- `Users/olafkfreund/profile.nix` (p620 and razer) and `Users/olafkfreund/p510_home.nix` (p510): the owner's values.
- Hosts: p620 and razer. The p510 profile changes too. p510 is not built or deployed without the owner's OK.

## Constraints

- **The default stays restricted.** A user who does not set the option gets today's behaviour.
- **Unchanged:** review and ask runs, which agent-mcp already runs with permissions skipped in plan mode.
- **Guards stay in force:** the agy coder guard (`/etc/antigravity/hooks/coder-guard`) still blocks commits and deploys. agent-mcp keeps refusing implement runs outside a linked worktree.
- **agy stays opt-in** (`agyTarget`, #3378). This change only matters where agy is enabled.

## Open questions

1. Does p510's profile get the same value as p620 and razer, as it does for the other two options? I recommend yes, to keep the three hosts consistent; it would reach p510 only with your OK to deploy.
