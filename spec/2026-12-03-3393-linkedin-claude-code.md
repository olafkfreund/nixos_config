---
status: approved
issue: 3393
intent: intent/2026-12-03-3393-linkedin-claude-code.md
---

# Spec: give Claude Code the LinkedIn MCP server when it is enabled

## Design

All changes are in `home/development/claude-code-mcp.nix`.

1. **Move the entry.** The `linkedin` entry moves from the one-time seed (`settings.local.json`, lines 317-331) into
   `sharedMcpDesired` (line 41), gated by `linkedinEnabled`. Like the other reconciled entries, it gets
   `type = "stdio"`. The wrapper is unchanged: it exports `LINKEDIN_COOKIE_FILE` as
   `lib.escapeShellArg (toString mcpCfg.linkedin.cookieFile)` and reads the cookie when the server starts. So the
   agenix path is the only thing in the store, and nothing is read at evaluation or build time.
2. **Retire it when off.**
   `retiredMcpServers = [ "atlassian" ] ++ lib.optional (!linkedinEnabled) "linkedin";` (line 25).
   - The reconcile then deletes a `linkedin` entry from `~/.claude.json` and `~/.claude/settings.local.json` on a
     host where LinkedIn is off, including one left by an older seed.
   - While LinkedIn is on, it is in the desired set and not on the retire list, so the two never conflict.
3. **Info text** (lines 488-) stays: it already describes LinkedIn when enabled.

Seed entries are written only when `settings.local.json` does not exist, and Claude Code does not read MCP servers
from it, so dropping LinkedIn from the seed loses nothing.

### Follow-up

A new issue lists the other gated servers that exist only in the seed: `notebooklm`, `obsidian-rest`, `github` and
`grafana`. Each needs the same decision (reconcile or drop). `whatsapp` is removed by #3392.

## Alternatives rejected

- **Keep the entry in both places.** The seed copy is never read by Claude Code, so it is duplicate code that can drift.
- **Always retire on disable without a gate** (a fixed `linkedin` in the list). That would delete the entry even
  while LinkedIn is enabled, because the reconcile removes retired names after adding the desired ones.
- **Fix all gated seed-only servers now.** The owner chose LinkedIn only.

## Risks

- **Syncthing.** `~/.claude/settings.local.json` is synced between hosts. If one host enabled LinkedIn and another did
  not, they would add and remove the entry in turn. Today the option is set once, in
  `hosts/common/nixos/dev-workstation.nix`, for p620 and razer alike, so they agree. `~/.claude.json` sits outside
  `~/.claude` and is per host.
- **The secret does not exist yet.** With LinkedIn on and no secret, the wrapper fails when Claude Code starts the
  server, and Claude Code reports a failed MCP server. That is the same as Claude Desktop today. Nothing changes until
  the owner creates the secret and turns LinkedIn on.
- **Nothing changes today.** LinkedIn is off everywhere. The visible effect is `linkedin` on the retire list, which
  removes nothing because no entry exists.

## Verification

- **Eval, LinkedIn off (as configured):** on p620 and razer, `sharedMcpDesired` has no `linkedin` key, and the
  activation's retired list is `["atlassian","linkedin"]`.
- **Eval, LinkedIn on (fixture):** with `features.ai.mcp.linkedin.enable = true` forced, `sharedMcpDesired` has
  `mcpServers.linkedin` with `type = "stdio"` and a wrapper command. The wrapper text names the agenix path and no
  secret value. The retired list is `["atlassian"]`. The fixture evaluates without the secret existing.
- **Build:** the build-time retire test (`mcpRetireTest`, `claude-code-mcp-retire-test.sh`) passes with the new
  desired set and retired list. `just check-syntax`, `just validate`, `just test-host p620` and
  `just test-host razer` pass. p510 imports this module only through its own Home Manager configuration, so its
  toplevel derivation is evaluated, not built.
- **After the deploy:** `jq '.mcpServers | has("linkedin")' ~/.claude.json` prints `false` on p620 and razer, and the
  other entries are unchanged.
