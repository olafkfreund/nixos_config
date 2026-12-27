---
status: approved
issue: 3968
tiers:
  1: "light — one list and its migration in one script, about 20 lines, with an existing test script"
reviewers:
  - codex (diff)  # default diff reviewer, on the pull request
files:
  - plan/2026-12-27-3968-codex-agent-mcp-env.md
  - home/development/codex-agent-mcp.sh
  - home/development/codex-agent-mcp.test.sh
dependencies: []
---
# Plan: Codex's agent_mcp entry gets the env_vars of agent-mcp 0.3.0

## Why

`agent-mcp doctor` 0.3.0 warns (`mcp-entry`) that the managed `agent_mcp` table in Codex's `config.toml` lacks four
names in `env_vars`. Codex passes no other environment to MCP servers, so an agent-mcp used from Codex would ignore
a config overlay or moved XDG folders. The activation script only migrates the first managed list, not the one hosts
have now.

## Proposed outcome

- **O1.** The script writes the new list, and migrates both earlier managed lists to it. Any other table
  stays unchanged.
- **O2.** After a deploy, `agent-mcp doctor` no longer warns about `mcp-entry`.

## Design

Add `AGENT_MCP_CONFIG`, `XDG_CONFIG_HOME`, `XDG_STATE_HOME` and `XDG_DATA_HOME` to the list, and keep the `HERDR_*`
names, which agent-mcp still uses (#3923). The migration compares the table with each earlier managed list instead
of one. Rejected: replacing any `env_vars`, which would overwrite a list the user edited. Risk: a wrong edit of
`config.toml`; the script still writes a copy, checks it parses to exactly the wanted settings, and renames it.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the script writes and migrates the new list | the script's test | pre-merge |
| O2 doctor no longer warns | `agent-mcp doctor` on p620 and razer, read by hand | post-merge |

## Steps

1. `home/development/codex-agent-mcp.sh:12-16,47-52`: the new list, and a loop over the two earlier lists;
   add the case to `codex-agent-mcp.test.sh` first → verify by `bash home/development/codex-agent-mcp.test.sh`
   Deps: none
   Traps: a table with any other difference must stay byte for byte the same.
   Skills: none

## Post-merge

1. Deploy p620 and razer, and run `agent-mcp doctor` on each. p510 waits for the owner.

## Tests

`bash home/development/codex-agent-mcp.test.sh` and `shellcheck` on both files: no failure.

## Rollback

Revert the commit. A migrated `config.toml` keeps the longer list, which older versions of agent-mcp accept.

## Deviations

None yet.

## Evidence

- 1: `bash home/development/codex-agent-mcp.test.sh` → 17 cases passed; exit 1 with the old script
- 1: `shellcheck home/development/codex-agent-mcp.sh home/development/codex-agent-mcp.test.sh` → exit 0
- O1: `bash home/development/codex-agent-mcp.test.sh` → 17 cases passed, both earlier lists migrate
- O1: `diff before config.toml` → on a copy of p620's file only the `env_vars` line changed

## Review triage

- codex-diff r1: 0 findings
