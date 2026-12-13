---
status: approved
issue: 3670
author: olafkfreund
---

# Intent: give agent-mcp's delegated runs the public llm-index

## Problem

agent-mcp starts Codex, agy and Claude runs as workers, reviewers and
explorers. Each run gets only the MCP servers in its role's `child_mcp`
list. That list defaults to `[]`, and `home/development/agent-mcp.nix` never
sets it.

So **no delegated run can use llm-index**. Every delegated scout or worker
finds code by grepping and reading whole files. Explorers, whose whole job
is finding things, are hit hardest: the Claude explorer's tool list is
`Bash Read Glob Grep ToolSearch WebSearch`.

The interactive sessions already have llm-index. Only delegated work is
cut off.

## Proposed outcome

- **O1.** Every delegated run, on every backend and role, can call the
  **public** llm-index tools, on the hosts that run llm-index.
- **O2.** No other server is added, and the private tier is never reachable
  from a child.
- **O3.** It works on every backend: an ask run on Claude, Codex and agy
  each calls llm-index `search` successfully.
- **O4.** The effect is measured 30 days after deploy (#3670 G5), with
  olafkfreund/nixarchy-llm-index#20.

The measurable goals are G1–G5 in #3670.

## Affected users and systems

- **`home/development/agent-mcp.nix`:** the role settings.
- **All agent-mcp runs on p620 and razer** (Codex, agy and Claude
  children).
- **The llm-index MCP registration:** what the children copy their server
  definition from.

## Constraints

- **Public tier only.** Delegated children run hosted models, and private
  documents hold bank details and contracts.
- **An explicit list, never `"inherit"`.** `agent-mcp` itself stays
  excluded, so delegation depth and approval rules are unchanged.
- **This loosens the allowlist.** In agent-mcp's terms, adding a server to
  `child_mcp` is a loosening. This change, its PR and the deploy are the
  owner's confirmation.
- **Guards, coder markers and protected paths are unchanged.**
- **The usual deploy route:** a worktree, a PR, CI, then `just p620` and
  `just deploy-via-p620 razer`.

## Open questions

1. **Which roles?** All four roles, or only explorer and reviewer, which
   only read? **Recommendation:** all four. Workers find code too, and the
   tools are read-only.
2. **The explorer's tool list:** should its `lean.tools` gain the llm-index
   tools explicitly, or is the MCP allowlist enough? This depends on how
   agent-mcp combines the two. **Recommendation:** decide in the spec,
   after reading agent-mcp's lean handling.
