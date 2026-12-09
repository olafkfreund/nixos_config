---
status: draft
issue: 3552
spec: spec/2026-12-09-3552-codex-mcp-disable-comments.md
tiers:
  1: "standard — a small TOML string and comment scanner, with regression cases"
  2: "light — one `|| echo` on one line, checked by a scratch run under set -eu"
reviewers:
  - codex (plan) # agent-team: step 1 is standard
  - codex (diff) # agent-team: a provider other than the implementer (Claude)
files:
  - home/development/codex-mcp-disable.py
  - home/development/codex-mcp-disable.test.sh
  - home/development/codex-cli.nix
  - plan/2026-12-09-3552-codex-mcp-disable-comments.md
dependencies: []
---

<!-- markdownlint-disable MD013 -->

# Plan: the Codex MCP disable step tolerates comments and never aborts activation

`codex-mcp-disable.py` (#3547) counts `"""` and `'''` on every line, comments and ordinary strings included, so a comment like `# delimiter: """` hides the table headers after it and the script refuses with exit 1. `home.activation.codexSystemMcp` does not handle that exit, and Home Manager activation runs with `set -eu` and `pipefail`, so the refusal stops the whole activation. Decisions from the approved spec:

- A character scanner replaces the per-line counting: outside a string `#` starts a comment, `"` a basic string (with `\` escapes), `'` a literal string (no escapes), `"""` / `'''` a multi-line string; single-line strings end at the end of their line, multi-line ones only at their closing delimiter. A line starts a table only when the scanner is outside every string at its start.
- Kept as they are: decoded table names, the value-only `enabled` replacement, and the safety rule (the result must parse to exactly the original with the named `enabled` values set to `false`, or nothing is written, exit 1).
- The call site gets `|| echo "codexSystemMcp: could not disable mcp-server-fetch, mcp-server-git or browseros in <file>; left as it is" >&2`. The script stays strict; the activation carries on.
- p510 is not built or deployed.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a config with triple quotes in a comment or an ordinary string before an optional server's table still gets that server disabled | the new cases of `codex-mcp-disable.test.sh` | pre-merge |
| O2 when the disable script refuses an edit, activation carries on and prints a warning naming the config file | the scratch run of step 2 under `set -eu -o pipefail` | pre-merge |

## Steps

1. `home/development/codex-mcp-disable.py:28-38`: replace the `"""` / `'''` counting in `scan()` with a helper `string_state(line, quote)` that walks the line one character at a time and returns the multi-line string still open at its end (`None`, `'"""'` or `"'''"`), following the rules above; `scan()` keeps its signature and calls it after yielding each line. `home/development/codex-mcp-disable.test.sh`: add a config with `# delimiter: """` before `[mcp_servers.browseros]`, `x = "a \"\"\" b"` before `[mcp_servers.fetch]` and `y = 'c """ d'` before `[mcp_servers.git]`, all three disabled with every other value unchanged (compare the parsed TOML with the expected dict); keep every existing case.
   → verify by `bash home/development/codex-mcp-disable.test.sh` → `ok`; before the change the new case fails (exit 1 from the script)
   Deps: none
   Traps: run Python with `-I`; a `#` inside a string is not a comment; a `"""` that closes and reopens on one line (`a = """x""" # """`) must leave the state outside.
2. `home/development/codex-cli.nix:144-145`: end the disable call with `|| echo "codexSystemMcp: could not disable mcp-server-fetch, mcp-server-git or browseros in ''${CODEX_HOME:-$HOME/.codex}/config.toml; left as it is" >&2`.
   → verify by `just test-host p620` → builds; then run the evaluated `codexSystemMcp` script under `bash -eu -o pipefail` with `HOME` and `CODEX_HOME` in a new scratch folder whose config is a copy of `~/.codex/config.toml` plus `mcp_servers.browseros.url` replaced by a dotted-key definition (no `[mcp_servers.browseros]` header, so the script refuses) → exit 0, the warning printed, the scratch config unchanged by the disable script, the real config's `sha256sum` unchanged
   Deps: 1
   Traps: `''${` escapes `${` in the Nix indented string; the guard matches command text that names hosts, so build with `AGENT_BUS_ANNOUNCED=1`.

## Post-merge

1. Announce on `#agents:freundcloud.org.uk`, pull `main` into `~/.config/nixos`, `just p620`, then `just deploy-via-p620 razer`; confirm 0 failed units and that `codex mcp list` still shows fetch, git and BrowserOS disabled.

## Tests

```bash
bash home/development/codex-mcp-disable.test.sh   # → ok
AGENT_BUS_ANNOUNCED=1 just test-host p620          # → builds
```

Then the scratch run of step 2.

## Rollback

Revert the PR and deploy. The script then counts delimiters per line again, and a refusal aborts activation again.

## Deviations

None yet.

## Evidence

## Review triage
