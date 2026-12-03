---
status: approved
issue: 3392
author: olafkfreund
---

# Intent: let the WhatsApp MCP server read the bridge's message history

## Problem

The WhatsApp MCP server (`pkgs/whatsapp-mcp`, upstream `lharries/whatsapp-mcp` at `7d6a06d`) cannot read anything
the bridge stores.

- **The path is wrong.** The reader opens
  `os.path.join(dirname(__file__), '..', 'whatsapp-bridge', 'store', 'messages.db')`
  (`whatsapp-mcp-server/whatsapp.py:10`). That path is inside the Nix store, and there is no variable or argument to
  change it.
- **The path is out of reach.** The bridge (`modules/services/whatsapp-bridge.nix`) writes `store/messages.db` under
  its working directory, `features.ai.mcp.whatsapp.dataDir` (`main.go:57`). It runs as a `DynamicUser` with a 0700
  `StateDirectory`. systemd keeps a dynamic user's state under `/var/lib/private`, which is 0700 root. So the reader,
  which runs as the login user from Claude Code or Claude Desktop, cannot reach the database at any path.
- **Sending works.** The reader sends through the bridge's API at `http://localhost:8080/api`
  (`whatsapp.py:11`), which needs no file access.

WhatsApp MCP is enabled on no host today (`hosts/common/nixos/dev-workstation.nix:75`). The nixi companion's WhatsApp
bridge on p620 and razer is a different program and is not affected.

## Proposed outcome

With `features.ai.mcp.whatsapp.enable` on, the MCP server's history tools (list chats, search messages) return what
the bridge stored, and sending still works. The bridge's identity store (`store/whatsapp.db`, the linked device keys)
stays readable by the bridge only.

## Affected users and systems

- `pkgs/whatsapp-mcp/default.nix` (the reader's path) and `modules/services/whatsapp-bridge.nix` (who may read the
  history).
- No host changes today, because WhatsApp MCP is off everywhere. p510 is not built or switched.

## Constraints

- AGENTS.md rule 2: the bridge keeps `DynamicUser`, `ProtectSystem = "strict"`, `NoNewPrivileges` and
  `ProtectHome`, unless the owner approves an exception and it is documented.
- The device keys in `whatsapp.db` must not become readable by the login user.
- No runtime test is possible without linking a phone, so the fix is proven by evaluation, a build, and a fixture
  database.

## Open questions

Decided by the owner at approval (2026-12-03): option (a), remove WhatsApp MCP.

1. **Approach.** Keeping `DynamicUser` and sharing a directory is not possible: systemd puts every state directory of
   a dynamic user under `/var/lib/private` (0700 root), whatever the directory's own mode. Two real choices:
   - **(a) Remove it (recommended).** Delete the WhatsApp MCP option, package, bridge module, MCP entries and docs.
     It is enabled nowhere, it has never worked, and the nixi companion already covers WhatsApp on p620 and razer.
   - **(b) Fix it.** Give the bridge a static `whatsapp` user and group instead of `DynamicUser`, a rule-2 exception
     to document in AGENTS.md. Make `store/` group-readable with `messages.db`, keep `whatsapp.db` 0600, put the login
     user in the group, and patch the reader to open `<dataDir>/store/messages.db` read-only (`mode=ro`).
2. If (a): the agenix secret and options for WhatsApp MCP, if any, go too; a host that sets the option would then
   fail evaluation, which the builds catch.
