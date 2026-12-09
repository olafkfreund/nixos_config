---
status: approved
issue: 3552
intent: intent/2026-12-09-3552-codex-mcp-disable-comments.md
---

<!-- markdownlint-disable MD013 -->

# Spec: the Codex MCP disable step tolerates comments and never aborts activation

## Design

1. **Read TOML strings and comments properly (O1).** In `home/development/codex-mcp-disable.py`, replace the per-line `"""` / `'''` counting in `scan()` with a small character scanner that carries its state across lines:
   - outside a string, `#` ends the line (the rest is a comment), `"` starts a basic string, `'` a literal string, and `"""` / `'''` a multi-line one;
   - a basic string honours `\` escapes; a literal string has none;
   - a basic or literal single-line string ends at the end of its line; a multi-line one only at its closing delimiter.

   A line starts a table only when the scanner is outside every string at the start of that line, as today. Everything else stays: decoded table names, the value-only `enabled` replacement, and the safety rule that the result must parse to exactly the original with the named `enabled` values set to `false`, or nothing is written (exit 1).
2. **A refusal never stops activation (O2).** In `home.activation.codexSystemMcp` (`home/development/codex-cli.nix:144`), append `|| echo "codexSystemMcp: could not disable mcp-server-fetch, mcp-server-git or browseros in <file>; left as it is" >&2` to the script's call. The script itself has already printed why. A warning is enough: the three servers are optional, and the next activation tries again.

## Alternatives rejected

- **Parse with a TOML library that keeps formatting (`tomlkit`).** It is not in the Python the activation uses, and adding a dependency for one key is more than the fix needs.
- **Drop the multi-line string tracking.** A header-like line inside a multi-line string would then be taken for a table again: the bug fixed in #3551 (Codex diff review r1 F1).
- **Make the script exit 0 on a refusal.** The exit code is the test's evidence that nothing was written; handling it at the call site keeps the script honest and the activation running.

## Risks

- A TOML form the scanner still misreads is refused by the safety rule and only warned about: no data loss, and the server stays enabled.
- Applies on p620 and razer where `features.ai.mcp.enable` is set. p510 is not built or deployed.

## Verification

- O1: `bash home/development/codex-mcp-disable.test.sh` with new cases: a comment `# delimiter: """` before an optional table, a basic string `x = "a \"\"\" b"` and a literal string `y = 'c """ d'` before another, each table disabled and nothing else changed; the earlier cases still pass.
- O2: the `codexSystemMcp` script, run under `set -eu -o pipefail` with `HOME` and `CODEX_HOME` in a scratch folder whose config defines `browseros` with a dotted key (`mcp_servers.browseros.url = "…"`, which has no table header to edit, so the script refuses), exits 0 and prints the warning; after the deploy on p620, `journalctl` or the deploy output shows no activation failure.
