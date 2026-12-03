---
status: approved
issue: 3392
spec: spec/2026-12-03-3392-whatsapp-reader-db.md
# No coders: the steps are sequential and small, so the manager does them in one session.
tiers:
  1: "standard — deletions across seven code files and a generalised retire test, with eval and host builds as the check"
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
  - home/development/claude-code-mcp-retire-test.sh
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
     - delete the `whatsapp-mcp` package line under `enableAll` (line 176), and move its terminating `;` to the
       LinkedIn line above (175);
     - delete the info line (line 201).
   - `hosts/common/nixos/dev-workstation.nix:75-78`: delete the `whatsapp = { ... };` block.
   - `home/development/claude-code-mcp.nix`:
     - delete `whatsappEnabled` (line 22), the seed entry (the whole `//` operand with its comment, lines 333-351)
       and the info text (lines 496-506);
     - change line 25 to `retiredMcpServers = [ "atlassian" "whatsapp" ];`.
   - `home/development/claude-desktop/mcp-config.nix`: delete the entry (the whole `//` operand with its comment,
     lines 104-122, keeping the `;` that closes the attribute set, so it ends after the LinkedIn operand) and the info
     text (lines 186-200).
   - `home/development/claude-code-mcp-retire-test.sh`: seed and check **every** retired name, not only `atlassian`.
     - Read the list from the activation script's `retired='[...]'` line.
     - Add each name as a stale entry to both fixture files, and expect all of them removed. Keep the unrelated-entry,
       idempotence and dry-run assertions.
     - A reconcile that handled only the first retired name now fails the build.

   → verify by T1 and T2.

   Deps: none

   Traps:
   - Delete whole `//` operands, so the attribute-set chains stay valid.
   - The nixi `services.nixi.companion.whatsapp` options are a different module and stay.
   - p510 is evaluated only, never built or switched.
2. Docs:
   - `docs/ai/configuration.md:217-219`: delete the three `features.ai.mcp.whatsapp.*` rows. Line 205 (the
     `enableAll` row): drop "WhatsApp" from the list of servers with their own flag.
   - `docs/MCP-GUIDE.md`: delete the "WhatsApp Messaging" section (lines 75-93) and the example prompt
     "Send a WhatsApp message to Z" (line 149).

   → verify by T3.

   Deps: 1

   Traps: none.

## Post-merge

- Announce on the agent bus, then switch p620 (`just p620`) and razer (`just deploy-via-p620 razer`) from `main`.
- Run T4 on both. Nothing is built or switched on p510.

## Tests

- **T1 (no references):** this prints nothing:

  ```bash
  git grep -nE 'whatsapp-mcp|(^|[^[:alnum:]_-])whatsapp-bridge|mcp\.whatsapp|whatsappEnabled|whatsappMcpServer|whatsappBridge' \
    -- . ':!intent' ':!spec' ':!plan' ':!.gemini'
  ```

  The pattern does not match `nixi-whatsapp-bridge`. This
  refines the spec's grep, which would have matched the kept nixi bridge (Codex plan review r1).
- **T1 (kept):** `git grep -c nixi-whatsapp-bridge hosts/p620/nixos/nixarchy.nix hosts/razer/nixos/nixarchy.nix`
  prints 1 for each.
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
  - `grep -ci whatsapp docs/MCP-GUIDE.md` prints 0;
  - `markdownlint docs/ai/configuration.md docs/MCP-GUIDE.md` exits 0;
  - `nix develop .#docs --command mkdocs build --strict -f mkdocs-full.yml` has 0 warnings.
- **T4 (after the switch):**
  - `jq '.mcpServers | has("whatsapp")' ~/.claude.json` prints `false` on p620 and razer;
  - `systemctl list-unit-files whatsapp-bridge.service` lists nothing.

## Rollback

Revert the merge commit and switch p620 and razer again. The change has no step that deletes state, so anything a
bridge once wrote under `/var/lib/whatsapp-mcp` stays where it is.

## Deviations

None yet.

## Evidence

- 1: f88aebe8f
- 1: f8dbca58a
- 1: `T1 git grep for the removed names` → nothing; nixi-whatsapp-bridge kept once on p620 and razer
- 1: `T1 nix eval on p620, razer and p510` → no mcp.whatsapp, no whatsapp-bridge; retired ["atlassian","whatsapp"]
- 1: `T2, check-syntax, validate, test-host p620 and razer, p510 drvPath eval` → all exit 0
- 1: `retire test against the real reconcile, and against a delete-first-only and a detect-first-only one` → 0, 1, 1
- 2: dbb901c8c
- 2: `T3, grep -ci whatsapp on both docs, markdownlint, mkdocs build --strict` → 0 and 0, exit 0, 0 warnings

## Review triage

- codex-plan r1: 4 findings
- codex-plan r1 F1 [blocker] the T1 grep matched the kept nixi WhatsApp bridge => fixed (plan/2026-12-03-3392-whatsapp-reader-db.md)
- codex-plan r1 F2 [blocker] step 2 missed the enableAll row, and T3 missed the example prompt => fixed (plan/2026-12-03-3392-whatsapp-reader-db.md)
- codex-plan r1 F3 the deletion ranges ended inside Nix expressions => fixed (plan/2026-12-03-3392-whatsapp-reader-db.md)
- codex-plan r1 F4 the retire test checked only atlassian => fixed (plan/2026-12-03-3392-whatsapp-reader-db.md)
- codex-diff r1: 1 finding
- codex-diff r1 F1 a guard that detected only the first retired name passed the test => fixed (f8dbca58a)
