---
status: draft
issue: 3670
spec: spec/2026-12-13-3670-agent-mcp-llm-index.md
tiers:
  1: light      # a few lines in two Nix files, plus an assertion, with an existing check (just validate, CI)
coders:
  1: agy        # owner: "use agy for implementations" (2026-12-13); a provider other than the manager's
reviewers:
  - codex       # plan review (default plan reviewer), and diff review by a provider other than the implementer (agy)
---

# Plan: give agent-mcp's delegated runs the public llm-index

## Approved decisions (self-contained)

- **All four roles,** `manager`, `reviewer`, `worker` and `explorer`, get
  `child_mcp = [ "llm-index" ]`, at role level for all backends.
  - Explicit list only: no `"inherit"`, and no `allow_delegate`.
  - Nothing else in the agent-mcp config changes.
- **The explorer's `lean.tools` is unchanged.** It limits built-in tools
  only, and its name pattern can't name MCP tools anyway. A probe on
  2026-12-13 showed a plan-mode Claude child with that list finds and calls
  `mcp__llm-index__search` through `ToolSearch`.
- **Public tier only.** A Nix assertion in `hosts/common/nixos/llm-index.nix`
  fails the build if the registered server definition (`want`/`wantJson`)
  contains `--tier private`. Claude, Codex and agy all copy that one
  registration, which is at user scope for Claude
  (`llm-index.nix:99`, `-s user`).
- **Permission modes.** Claude children in `plan` mode (ask and review) and
  in `bypassPermissions` (this host's workers) can call it. `acceptEdits`
  and `dontAsk` deny MCP calls. The worker option's description gets a
  one-line note saying so.

## Steps

### 1. The role settings, the assertion and the note

- **Files:**
  - `home/development/agent-mcp.nix`, `settings.roles`, around lines 25-35;
  - `hosts/common/nixos/llm-index.nix`, in the HM user `let` / `config`;
  - the option declaring `agentMcpClaudeWorker`. Find it with
    `grep -rn 'agentMcpClaudeWorker' modules home | grep mkOption`.
- **Change:**
  1. In the `lib.recursiveUpdate roles { … }` attrset, give each of
     `manager`, `reviewer`, `worker` and `explorer`:
     `child_mcp = [ "llm-index" ];`. Merge it into the existing `worker`,
     `reviewer` and `explorer` attrs; add `manager`.
  2. In `llm-index.nix`, add
     `assertions = [{ assertion = !(lib.elem "private" want.args); message = "llm-index: agents must only get the public tier"; }];`
     where `want` is in scope. Use the HM module's `assertions` (inside
     `home-manager.users.olafkfreund`), or lift `want` to NixOS scope,
     whichever evaluates.
  3. Add one line to the worker option's description: "acceptEdits and
     dontAsk deny MCP tool calls, so children lose llm-index."
- **Check:**
  - `nix eval --json .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.xdg.configFile` …
    or read the generated agent-mcp config in the toplevel build. All four
    roles have `["llm-index"]`.
  - `just validate`.
  - A temporary local edit changing `"public"` to `"private"` in `want`
    makes evaluation fail with the assertion message. Revert it.
- **Traps:**
  - Never work in `~/.config/nixos`. This worktree is
    `~/.config/nixos-3670`.
  - Don't touch `policy`, the guards or `backends`.
  - `just validate` runs nixpkgs-fmt.
- **Deps:** none.

### 2. Lead: preview, build, PR, deploy, live checks

- Build the p620 and razer toplevels, then diff the generated agent-mcp
  config against `~/.config/agent-mcp/config.json` with `jq -S`: only
  `child_mcp` is added. Attach the diff to the PR as the preview.
- Get the Codex diff review, open the PR, wait for CI on p510, p620 and
  razer, then merge on the owner's OK.
- Read the agent bus and post. Then
  `AGENT_BUS_ANNOUNCED=1 just p620` and `just deploy-via-p620 razer`.
- **G2:** one `ask` run per backend through agent-mcp, with the prompt
  "use the llm-index search tool to find where FS_IOC_GETFSUUID is used;
  reply with the file path". Each `events.ndjson` shows an llm-index search
  `tool_call`. Record the run IDs.
- **G5:** a comment on the issue after 30 days, with
  `agent-usage.py --days 30` against the 30 days before deploy (from
  olafkfreund/nixarchy-llm-index#20).

## Tests

| Check | Expected |
| --- | --- |
| `just validate` | passes |
| generated config | `child_mcp = ["llm-index"]` for all four roles; nothing else changed |
| assertion probe | evaluation fails when `--tier private` is in the registration |
| CI | p510, p620 and razer pass |
| live `ask` run, claude / codex / agy | an llm-index search `tool_call` in each run log |

## Rollback

Revert the PR and redeploy. Children lose llm-index again. No data is
involved.
