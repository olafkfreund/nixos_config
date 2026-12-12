---
status: approved
issue: 3650
author: olafkfreund
---

# Intent: lean herdr team Claude members

## Problem

herdr team Claude members (`claude-review`, `claude-implement`) start a full `claude`. Every request carries the
claude.ai connectors, every MCP server's tool list, the dynamic system-prompt sections and the whole skills list:
66,171 tokens for a one-word Haiku prompt on p620, against 15,549 for a lean start (measured 2026-12-12, recorded in
olafkfreund/agent-mcp#106). A `claude-review` member is read-only only by permission mode `plan` and instruction; it
still has `Edit` and `Write`.

## Proposed outcome

- **O1.** A new team member's launch carries connectors off, `--exclude-dynamic-system-prompt-sections`, a capped
  skills list, no MCP servers and a role `--tools` list, so its prompt is well under half of today's.
- **O2.** A `claude-review` member has no `Edit` or `Write` tool and no slash commands; a `claude-implement` member
  keeps `Edit` and `Write`.
- **O3.** Hooks (prompt and stop sinks, the coder guard), permission modes and model or effort overrides behave as
  before.

## Affected users and systems

`home/development/herdr-team.sh` (`claude_argv`) and its test; p620 and razer, where herdr-team runs.

## Constraints

Subscription login only; the existing `agent-env env -u ANTHROPIC_API_KEY …` stays. herdr-team sends members typed
prompts, never slash commands. The herdr-plus project pane is the owner's interactive session and is not changed.

## Open questions

None.
