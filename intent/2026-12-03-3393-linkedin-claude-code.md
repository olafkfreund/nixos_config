---
status: approved
issue: 3393
author: olafkfreund
---

# Intent: give Claude Code the LinkedIn MCP server when it is enabled

## Problem

Enabling `features.ai.mcp.linkedin` gives Claude Desktop a LinkedIn MCP server but not Claude Code.

- Claude Code reads MCP servers from `~/.claude.json`. Home Manager reconciles a fixed set into it
  (`sharedMcpDesired`, `home/development/claude-code-mcp.nix:41`).
- LinkedIn is defined only in the one-time seed for `~/.claude/settings.local.json` (lines 267-364). That file is
  written once, when it does not exist, and never reconciled again.

LinkedIn is enabled on no host today (`hosts/common/nixos/dev-workstation.nix:69`), and its cookie secret has not
been created.

The Codex scout found the same seed-only pattern for other servers. Some are always on (`playwright`, `context7`,
`terraform`, `plex-mcp`, `arr-suite`, `audiobook`, and others) and look deliberate: Claude Code gets them another way,
or not at all by choice. Others are gated like LinkedIn (`notebooklm`, `obsidian-rest`, `github`, `whatsapp`,
`grafana`).

## Proposed outcome

- With `features.ai.mcp.enable` and `features.ai.mcp.linkedin.enable` on, `~/.claude.json` carries a `linkedin`
  entry after a Home Manager activation. It uses the same cookie-file wrapper as Claude Desktop, so the cookie is read
  at runtime and never enters the Nix store.
- With LinkedIn off, there is no `linkedin` entry, including on a host where it was on before.
- Nothing changes today on any host, because LinkedIn is off everywhere.

## Affected users and systems

- `home/development/claude-code-mcp.nix` (the reconciled set and the retire list) and its retire test
  (`home/development/claude-code-mcp-retire-test.sh`).
- p620 and razer only through their Home Manager configurations. p510 is not built or switched.

## Constraints

- The secret is referenced by its agenix path only. It is never read at evaluation or build time.
- Entries that Claude Code or the user added to `~/.claude.json` survive the reconcile, as they do today.
- `~/.claude` is synced between hosts by Syncthing, so the change must hold when two hosts reconcile the same file.

## Open questions

Decided by the owner at approval (2026-12-03), on the recommendations below.

1. Removal when LinkedIn is turned off. The reconcile keeps entries it no longer declares. Recommendation: put
   `linkedin` on the retire list whenever it is disabled, so an old entry is removed.
2. Scope. Recommendation: LinkedIn only, as the issue says, and file a follow-up issue for the other gated seed-only
   servers (`notebooklm`, `obsidian-rest`, `github`, `grafana`). `whatsapp` is #3392.
