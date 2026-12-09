---
status: approved
issue: 3552
author: olafkfreund
---

# Intent: the Codex MCP disable step tolerates comments and never aborts activation

## Problem

`home/development/codex-mcp-disable.py` (#3547) tracks multi-line strings by counting `"""` and `'''` on every line,
including in comments and ordinary quoted strings. A comment such as `# delimiter: """` hides every table header after
it, and the script's safety check then refuses the edit with exit 1.

`home.activation.codexSystemMcp` in `home/development/codex-cli.nix` runs the script without handling that exit.
Home Manager's activation script runs with `set -eu` and `pipefail`, so any refusal by the script stops the whole
activation, not only this step.

Codex's PR review of #3551 found the first part; today's config on p620 has no `"""`, so nothing broke.

## Proposed outcome

- **O1.** A Codex config with triple quotes in a comment or in an ordinary string before an optional server's table
  still gets that server disabled.
- **O2.** When the disable script refuses an edit, Home Manager activation carries on and prints a warning naming the
  config file.

## Affected users and systems

- Codex on p620 and razer, through Home Manager activation.
- `home/development/codex-mcp-disable.py`, its test, and `home/development/codex-cli.nix`.
- p510 is not affected.

## Constraints

- Keep the script's safety rule: it never writes a file it does not parse, or an edit that changes more than the
  named `enabled` values.
- p510: no build or deploy.

## Open questions

None.
