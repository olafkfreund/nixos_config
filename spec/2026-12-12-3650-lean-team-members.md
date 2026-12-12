---
status: approved
issue: 3650
intent: intent/2026-12-12-3650-lean-team-members.md
---

# Spec: lean herdr team Claude members

## Design

`claude_argv` in `home/development/herdr-team.sh` (line 81) already writes `$work/claude-settings.json` and sets
`argv`. It changes in three places:

- The settings JSON gains `"disableClaudeAiConnectors": true`.
- It writes `$work/claude-mcp.json` as `{"mcpServers":{}}`.
- `argv` becomes `agent-env env -u ANTHROPIC_API_KEY -u ANTHROPIC_API_KEY_FILE ENABLE_CLAUDEAI_MCP_SERVERS=false
  SLASH_COMMAND_TOOL_CHAR_BUDGET=2000 claude --model … --effort … --permission-mode … --settings …` followed by
  `--exclude-dynamic-system-prompt-sections --strict-mcp-config --mcp-config "$work/claude-mcp.json" --tools <list>`,
  and `--disable-slash-commands` for `claude-review`.

Tools: `claude-implement` `Bash,Read,Edit,Write,Glob,Grep,ToolSearch`; `claude-review`
`Bash,Read,Glob,Grep,ToolSearch`. The values follow craicoverflow/herdr-spec-kit (MIT) `adapters.py` `lean_args`.

## Alternatives rejected

- Lean the herdr-plus `claude` pane too: it is the owner's own interactive session, which uses connectors and MCP.
- Keep the MCP servers: they cost about 22k tokens a request even with deferred tools, and members do not use them;
  they report through files.
- A config option per flag: herdr-team has two fixed roles, so constants in `claude_argv` are enough.

## Risks

A member that needs a tool outside its list fails that call: a reviewer can still read and run commands. A Claude
Code release that drops a flag fails the launch, which `herdr-team up` reports as the member's screen.

## Verification

- O1: `herdr-team-test.sh` asserts the full launched argv and env for both roles; a live
  `claude -p … --output-format json` with the member's argv shows the token count.
- O2: the test asserts the review tool list and `--disable-slash-commands`; the live run's init event lists no
  `Edit`/`Write` for review.
- O3: the existing test assertions on hooks, modes and `--model`/`--effort` overrides keep passing.
