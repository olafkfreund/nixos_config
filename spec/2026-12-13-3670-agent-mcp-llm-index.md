---
status: approved
issue: 3670
intent: intent/2026-12-13-3670-agent-mcp-llm-index.md
---

# Spec: give agent-mcp's delegated runs the public llm-index

Approved intent decisions:

- all four roles;
- the explorer's tool list is decided here.

## Design

### Change: `home/development/agent-mcp.nix`

In `settings.roles`, through the existing `lib.recursiveUpdate`, every role
gets one line:

```nix
child_mcp = [ "llm-index" ];
```

- The roles are `manager`, `reviewer`, `worker` and `explorer`.
- `child_mcp` is set at role level (agent-mcp `src/config.ts:50`), so it
  applies to all three backends.
- It is an explicit list: no `"inherit"`, and `allow_delegate` stays
  unset, so `agent-mcp` stays excluded (`src/policy.ts:514`).

### The explorer's tool list: no change

agent-mcp's `lean.tools` becomes Claude's `--tools` flag. It must match
`^[A-Za-z][A-Za-z0-9_]*$`, so it cannot name `mcp__llm-index__search`, and
it limits built-in tools only.

Probed on p620 on 2026-12-13 with
`claude -p --permission-mode plan --strict-mcp-config` and an llm-index-only
MCP config, using the explorer's list `--tools Bash,Read,Glob,Grep,ToolSearch`:

- the model found `mcp__llm-index__search` through `ToolSearch`;
- it called the tool, and got 6 hits.

So the MCP allowlist alone is enough. `lean.tools` stays as it is.

### What each backend does with it

| Backend | How the child gets llm-index | Permission to call it |
| --- | --- | --- |
| Claude | `--strict-mcp-config` with the `llm-index` entry copied from user or local scope in `.claude.json`. The `llmIndexMcp` activation writes it there (registered at user scope: `-s user`, `llm-index.nix:99`; confirmed in `~/.claude.json`). | **ask and review runs use `plan` mode: allowed** (probed). **Workers use `bypassPermissions` on this host (`Users/olafkfreund/profile.nix:139`): allowed.** `acceptEdits` and `dontAsk` deny MCP calls (probed), so they must not be chosen for a role that should search. |
| Codex | Every other configured MCP server is disabled with config overrides; `mcp_servers.llm-index` stays. | Checked by the live test below. |
| agy (ACP) | Each `call_mcp_tool` request is allowed only for listed servers. | Allowed for `llm-index`, checked by the live test. |

### Public tier only

Every child gets its definition from the registered `llm-index` entry,
which runs `llm-index mcp --tier public`
(`hosts/common/nixos/llm-index.nix`, `wantJson`). A check fails the build
if any of those registrations contains `--tier private`:

- **What it checks:** the `llmIndexMcp` activation's `wantJson`, by a Nix
  assertion in `llm-index.nix`.
- **Why that is enough:** the Claude, Codex and agy entries all come from
  that one value.

## Alternatives rejected

- **`child_mcp = "inherit"`.** It would hand children every server,
  including agent-mcp itself, which needs `allow_delegate`. The intent
  forbids it.
- **Only explorer and reviewer.** The intent decided on all four roles.
  Workers find code too.
- **Adding the llm-index tools to `lean.tools`.** It's not possible (the
  name pattern), and not needed (probed).
- **A private-tier child server.** Never allowed: children run hosted
  models.

## Risks

- **Claude children in `acceptEdits` or `dontAsk` mode cannot call it.**
  Today no role uses those modes. If the worker options change, workers
  lose the index quietly. Mitigations:
  - the option description in `profile.nix` gets a note;
  - a follow-up issue in agent-mcp proposes adding
    `permissions.allow: ["mcp__<server>__*"]` for every `child_mcp` server.
    That is out of scope here.
- **The Claude registration scope.** If `llmIndexMcp` writes project scope
  rather than user scope, agent-mcp refuses Claude runs: "missing
  definition". The live test catches it, and the fix is the scope flag in
  the activation.
- **Every delegated session pays the tool list.** About 3.5 KB, or 3.0 KB
  after #21. Claude defers MCP tools behind `ToolSearch`, so its cost is
  smaller.
- **This loosens the allowlist.** The deploy is the owner's confirmation.
  `agent-mcp config preview` output is attached to the PR.

## Verification

| Goal | Evidence |
| --- | --- |
| G1 | `jq '.roles[].child_mcp' ~/.config/agent-mcp/config.json` shows `["llm-index"]` for all four roles; nothing else changed in the `agent-mcp config preview` diff |
| G2 | one `ask` run per backend (claude, codex, agy) asking to find `FS_IOC_GETFSUUID` with llm-index; each run's `events.ndjson` shows the llm-index search `tool_call`. The run IDs go in the PR |
| G3 | the Nix assertion; `nix eval` of a mutated `wantJson` containing `--tier private` fails |
| G4 | the explorer `ask` run from G2 uses the unchanged `lean.tools` and still calls llm-index |
| G5 | 30 days after deploy, `agent-usage.py` (olafkfreund/nixarchy-llm-index#20) counts against the 30 days before it: share of explorer and reviewer runs with ≥ 1 llm-index call ≥ 30%, and Grep + Glob per delegated run −25% |

Plus `just validate`, CI for p510, p620 and razer, and the deploy to p620
and razer.
