---
status: approved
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

1. `home/development/codex-mcp-disable.py:28-38`: replace the `"""` / `'''` counting in `scan()` with a helper `string_state(line, quote)` that walks the line one character at a time and returns the multi-line string still open at its end (`None`, `'"""'` or `"'''"`), following the rules above; `scan()` keeps its signature and calls it after yielding each line. `home/development/codex-mcp-disable.test.sh`: add a config with `# delimiter: """` before `[mcp_servers.browseros]`, `x = "a \"\"\" b"` before `[mcp_servers.fetch]`, `y = 'c """ d'` before `[mcp_servers.git]` and `z = "a ''' b"` before `[mcp_servers.other]`, all four disabled and `x`, `y`, `z` keeping their values with every other value unchanged (compare the parsed TOML with the expected dict); keep every existing case.
   → verify by `bash home/development/codex-mcp-disable.test.sh` → `ok`; before the change the new case fails (exit 1 from the script)
   Deps: none
   Traps: run Python with `-I`; a `#` inside a string is not a comment; a `"""` that closes and reopens on one line (`a = """x""" # """`) must leave the state outside.
2. `home/development/codex-cli.nix:144-145`: end the disable call with `|| echo "codexSystemMcp: could not disable mcp-server-fetch, mcp-server-git or browseros in ''${CODEX_HOME:-$HOME/.codex}/config.toml; left as it is" >&2`.
   → verify by `just test-host p620` → builds; then run the evaluated `codexSystemMcp` script under `bash -eu -o pipefail` with `DRY_RUN_CMD=` (set, empty), `HOME` set to a new scratch folder and `CODEX_HOME` to its `.codex`, holding a fixed config (not a copy of the live one, where BrowserOS is already disabled): `[mcp_servers.nixos]` and `[mcp_servers.github]` matching the registrations the block wants, and BrowserOS enabled and defined only by a root-level dotted key `mcp_servers.browseros.url = "http://127.0.0.1:9000/mcp"` (no table header, so the script refuses) → exit 0; stderr has the script's refusal and the warning naming the exact scratch path; the scratch config's `sha256sum` is the same before and after; the real config's `sha256sum` unchanged
   Deps: 1
   Traps: `''${` escapes `${` in the Nix indented string; the guard matches command text that names hosts, so build with `AGENT_BUS_ANNOUNCED=1`.

## Post-merge

1. Announce on `#agents:freundcloud.org.uk`, pull `main` into `~/.config/nixos`, `just p620`. Before razer: `journalctl -u home-manager-olafkfreund.service --since <deploy start>` shows this activation finished successfully, and `codex mcp list` still shows fetch, git and BrowserOS disabled.
2. `just deploy-via-p620 razer`; 0 failed units on both hosts.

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

- 1: 0f5620635
- 1: `bash home/development/codex-mcp-disable.test.sh` → ok (with the comment, escaped, literal and ''' cases)
- O1: `bash home/development/codex-mcp-disable.test.sh` → ok: browseros, fetch, git and other disabled after triple quotes in a comment and in ordinary strings, their values unchanged

- 2: c451ce3df
- 2: `AGENT_BUS_ANNOUNCED=1 just test-host p620` → builds nixos-system-p620
- O2: `the codexSystemMcp script under bash -eu -o pipefail, DRY_RUN_CMD empty, with a fixed scratch config defining browseros by a dotted key` → exit 0; stderr has the script's refusal and the warning naming the exact scratch path; scratch and real config sha256 unchanged

- 1: ec579d4f4
- 1 red: `bash codex-mcp-disable.test.sh against the scanner before ec579d4f4` → exit 1 on the four- and five-quote closing case
- O1: `bash home/development/codex-mcp-disable.test.sh` → ok, now comparing the whole parsed file and with four- and five-quote closing runs

## Review triage

- codex-plan r1: 3 findings
- codex-plan r1 F1 [blocker] the step 2 scratch run copied the live config, where BrowserOS is already disabled, so the script would not refuse; DRY_RUN_CMD could be unset under bash -u => fixed (ec1da972f)
- codex-plan r1 F2 the escaped basic-string case cannot catch a scanner that treats ''' inside a basic string as a delimiter => fixed (ec1da972f)
- codex-plan r1 F3 the post-merge step did not check that this deploy's Home Manager activation itself succeeded => fixed (ec1da972f)
- codex-diff r1: 2 findings
- codex-diff r1 F1 a multi-line string closing with four or five quotes left the scanner inside a string, so a later header was missed => fixed (ec579d4f4)
- codex-diff r1 F2 the regression test compared single values, not the whole parsed file => fixed (ec579d4f4)
