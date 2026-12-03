---
status: approved
issue: 3392
intent: intent/2026-12-03-3392-whatsapp-reader-db.md
---

# Spec: remove the WhatsApp MCP server

## Design

The owner chose removal (intent option (a)). Everything that exists only for WhatsApp MCP is deleted, in one change:

| What | Where | Change |
| ---- | ----- | ------ |
| Package | `pkgs/whatsapp-mcp/default.nix`; `pkgs/default.nix:7` | Delete the directory and the `whatsapp-mcp` line |
| Bridge service | `modules/services/whatsapp-bridge.nix`; `modules/services/default.nix:25` | Delete the file and its import |
| Options | `modules/ai/mcp-servers.nix:99-` (`features.ai.mcp.whatsapp.*`), `:176` (package under `enableAll`), `:201` (info line) | Delete the option block and both uses |
| Host setting | `hosts/common/nixos/dev-workstation.nix:75-78` (`whatsapp.enable = false`) | Delete the block, the only setter |
| Claude Code entry | `home/development/claude-code-mcp.nix:22, 334-347, 496-506` | Delete `whatsappEnabled`, the seed entry and the info text |
| Claude Desktop entry | `home/development/claude-desktop/mcp-config.nix:105-118, 186-196` | Delete the entry and the info text |
| Docs | `docs/ai/configuration.md:217-219`; `docs/MCP-GUIDE.md` (the "WhatsApp Messaging" section, lines 75-93, and the example prompt at 149) | Delete the three option rows, the section and the example |

- **Retire the old entry.** `whatsapp` is added to `retiredMcpServers` in `claude-code-mcp.nix`. A seed written while
  the option was on could still name it, and the reconcile then removes it from `~/.claude.json` and
  `settings.local.json`. The option was never enabled on any host, so this is a safety net, not a migration.
- **No `mkRemovedOptionModule`.** The only setter is in this repository and is deleted in the same change, so no
  configuration can still set the option. An old setting fails evaluation with "option does not exist", which the
  builds catch.

### Kept

These mention WhatsApp but are not WhatsApp MCP:

- the nixi companion's WhatsApp bridge (`hosts/p620/nixos/nixarchy.nix:67`, `hosts/razer/nixos/nixarchy.nix:56`);
- the WhatsApp web app and its key (`home/browsers/chrome.nix:44`, `hosts/common/nixos/omarchy-keys.nix:124`,
  `docs/architecture/desktop.md:139`);
- `karere`, the GTK WhatsApp client on p620 and razer;
- the `whatsapp` word in `scripts/nixos-issue-audit.sh:98` and its fixtures, which watches upstream issues for
  WhatsApp packages in the closure, nixi's included;
- `.gemini/state/topology.json`, generated state that its tool rewrites.

## Alternatives rejected

- **Fixing it (intent option (b)).** The owner chose removal.
- **Keeping the package without the service.** The reader cannot work without the bridge, so it would be dead code.
- **`mkRemovedOptionModule` for the options.** There is no external user of the option, so a removal notice would be
  code that never fires.

## Risks

- **A reference is missed** and evaluation fails. The builds of all three hosts catch it: p510 is evaluated (not
  built) with `nix eval`, so nothing runs on p510.
- **A stale `whatsapp` entry in `~/.claude.json`** after removal. None exists, since the option was never on; the
  retire list removes one if it did.
- **The nixi WhatsApp bridge** is a different program and stays.

## Verification

- `grep -rn "whatsapp-mcp\|whatsapp-bridge\|mcp.whatsapp\|whatsappEnabled\|whatsappMcpServer"` over the repository,
  excluding `intent/`, `spec/`, `plan/` and `.gemini/`, finds nothing.
- `nix eval` of `features.ai.mcp ? whatsapp` is `false` on p620, razer and p510.
- `systemd.services ? whatsapp-bridge` is `false` on all three hosts.
- `just check-syntax`, `just validate`, `just test-host p620` and `just test-host razer` pass. p510's toplevel
  derivation evaluates (`nix eval --raw .#nixosConfigurations.p510.config.system.build.toplevel.drvPath`); nothing is
  built or switched on p510.
- The retire test (`home/development/claude-code-mcp-retire-test.sh`) still passes, and the evaluated Home Manager
  activation script passes `whatsapp` among the retired names.
- `markdownlint` on the two changed docs and the strict docs build pass.
- After the deploy, `~/.claude.json` on p620 and razer has no `whatsapp` key.
