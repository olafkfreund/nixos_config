---
status: draft
issue: 3392
spec: spec/2026-12-03-3392-whatsapp-reader-db.md
# No coders: the steps are sequential and small, so the manager does them in one session.
tiers:
  1: "standard — deletions across seven code files, with eval and host builds as the regression check"
  2: "light — documentation in two files, checked by markdownlint and the strict docs build"
reviewers:
  - codex (plan)  # step 1 is standard, so the plan review runs
  - codex (diff)  # a different provider from the Claude implementer
files:
  - plan/2026-12-03-3392-whatsapp-reader-db.md
  - pkgs/whatsapp-mcp/default.nix
  - pkgs/default.nix
  - modules/services/whatsapp-bridge.nix
  - modules/services/default.nix
  - modules/ai/mcp-servers.nix
  - hosts/common/nixos/dev-workstation.nix
  - home/development/claude-code-mcp.nix
  - home/development/claude-desktop/mcp-config.nix
  - docs/ai/configuration.md
  - docs/MCP-GUIDE.md
dependencies: []
---

# Plan: remove the WhatsApp MCP server

Implements the approved spec. Decisions carried over:

- **Remove** everything that exists only for WhatsApp MCP: the package, the bridge service, the
  `features.ai.mcp.whatsapp.*` options, the one host setting, the Claude Code and Claude Desktop entries, and the docs.
- **Retire** `whatsapp` in `retiredMcpServers`, so a stale entry in `~/.claude.json` or `settings.local.json` is
  removed.
- **No `mkRemovedOptionModule`:** the only setter is deleted in the same change.
- **Kept**, because they are not WhatsApp MCP:
  - the nixi companion's WhatsApp bridge (`hosts/p620/nixos/nixarchy.nix`, `hosts/razer/nixos/nixarchy.nix`);
  - the WhatsApp web app and its key;
  - `karere`;
  - the `whatsapp` word in `scripts/nixos-issue-audit.sh` and its fixtures;
  - `.gemini/state/topology.json`.

## Steps

1. Code:
   - Delete `pkgs/whatsapp-mcp/` and its line in `pkgs/default.nix:7`.
   - Delete `modules/services/whatsapp-bridge.nix` and its import in `modules/services/default.nix:25`.
   - `modules/ai/mcp-servers.nix`:
     - delete the `whatsapp` option block (lines 99-121);
     - delete the `whatsapp-mcp` package line under `enableAll` (line 176);
     - delete the info line (line 201).
   - `hosts/common/nixos/dev-workstation.nix:75-78`: delete the `whatsapp = { ... };` block.
   - `home/development/claude-code-mcp.nix`:
     - delete `whatsappEnabled` (line 22), the seed entry (lines 334-347) and the info text (lines 496-506);
     - change line 25 to `retiredMcpServers = [ "atlassian" "whatsapp" ];`.
   - `home/development/claude-desktop/mcp-config.nix`: delete the entry (lines 105-118) and the info text
     (lines 186-196).

   → verify by T1 and T2.

   Deps: none

   Traps:
   - Delete whole `//` operands, so the attribute-set chains stay valid.
   - The nixi `services.nixi.companion.whatsapp` options are a different module and stay.
   - p510 is evaluated only, never built or switched.
2. Docs:
   - `docs/ai/configuration.md:217-219`: delete the three `features.ai.mcp.whatsapp.*` rows.
   - `docs/MCP-GUIDE.md`: delete the "WhatsApp Messaging" section (lines 75-93) and the example prompt
     "Send a WhatsApp message to Z" (line 149).

   → verify by T3.

   Deps: 1

   Traps: none.

## Post-merge

- Announce on the agent bus, then switch p620 (`just p620`) and razer (`just deploy-via-p620 razer`) from `main`.
- Run T4 on both. Nothing is built or switched on p510.

## Tests

- **T1 (no references):**
  `git grep -nE "whatsapp-mcp|whatsapp-bridge|mcp\.whatsapp|whatsappEnabled|whatsappMcpServer|whatsappBridge" -- .
  ':!intent' ':!spec' ':!plan' ':!.gemini'` prints nothing.
- **T1 (eval):** on p620, razer and p510:
  - `config.features.ai.mcp ? whatsapp` is `false`;
  - `config.systemd.services ? whatsapp-bridge` is `false`.

  On p620 and razer, the Home Manager activation `claudeSharedMcpServers` contains
  `retired='["atlassian","whatsapp"]'`.
- **T2 (build):**
  - `just check-syntax`, `just validate`, `just test-host p620` and `just test-host razer` exit 0. The p620 and razer
    builds include the build-time retire test (`mcpRetireTest`).
  - `nix eval --raw .#nixosConfigurations.p510.config.system.build.toplevel.drvPath` succeeds.
- **T3 (docs):**
  - `grep -ci whatsapp docs/ai/configuration.md` prints 0;
  - `grep -c "WhatsApp Messaging" docs/MCP-GUIDE.md` prints 0;
  - `markdownlint docs/ai/configuration.md docs/MCP-GUIDE.md` exits 0;
  - `nix develop .#docs --command mkdocs build --strict -f mkdocs-full.yml` has 0 warnings.
- **T4 (after the switch):**
  - `jq '.mcpServers | has("whatsapp")' ~/.claude.json` prints `false` on p620 and razer;
  - `systemctl list-unit-files whatsapp-bridge.service` lists nothing.

## Rollback

Revert the merge commit and switch p620 and razer again. No state is lost: the bridge was never enabled, so
`/var/lib/whatsapp-mcp` does not exist.

## Deviations

None yet.

## Evidence

## Review triage
