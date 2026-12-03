---
status: approved
issue: 3393
spec: spec/2026-12-03-3393-linkedin-claude-code.md
# No coders: one small step, done by the manager.
tiers:
  1: "light — one config file, about 30 changed lines, checked by eval and the build-time retire test"
reviewers:
  - codex (diff)  # a different provider from the Claude implementer; the only step is light with a check, so no plan review
files:
  - plan/2026-12-03-3393-linkedin-claude-code.md
  - home/development/claude-code-mcp.nix
dependencies: []
---

# Plan: give Claude Code the LinkedIn MCP server when it is enabled

Implements the approved spec. Decisions carried over:

- The `linkedin` entry moves from the one-time `settings.local.json` seed into `sharedMcpDesired`, the set reconciled
  into `~/.claude.json`.
  - It is gated by `linkedinEnabled` and has `type = "stdio"`.
  - The wrapper is unchanged: it exports `LINKEDIN_COOKIE_FILE` as
    `lib.escapeShellArg (toString mcpCfg.linkedin.cookieFile)` and reads the cookie only when the server starts.
- `retiredMcpServers = [ "atlassian" ] ++ lib.optional (!linkedinEnabled) "linkedin";`. The entry is removed while
  LinkedIn is off and never retired while it is on.
- The info text stays.
- Out of scope: the other gated seed-only servers, tracked in #3406; WhatsApp, which is #3392.

## Steps

1. `home/development/claude-code-mcp.nix`:
   - Line 25: `retiredMcpServers = [ "atlassian" ] ++ lib.optional (!linkedinEnabled) "linkedin";`.
   - Lines 96-109 (end of `sharedMcpDesired`): append
     `// lib.optionalAttrs linkedinEnabled { linkedin = { type = "stdio"; command = <the wrapper>; args = [ ]; }; }`,
     with a one-line comment that LinkedIn is retired while it is off.
     - The wrapper is moved verbatim from lines 317-332.
     - `description` is dropped, as for the other reconciled entries.
   - Lines 317-332: delete the seed entry, the whole `// (lib.optionalAttrs linkedinEnabled { ... })` operand.

   → verify by T1 and T2.

   Deps: none

   Traps:
   - The wrapper names the agenix path only. No `builtins.readFile`, and the secret is not read at evaluation time.
   - Delete the whole `//` operand, so the seed chain stays valid.

## Post-merge

- Announce on the agent bus, then switch p620 (`just p620`) and razer (`just deploy-via-p620 razer`) from `main`.
- Run T3 on both. Nothing is built or switched on p510.

## Tests

- **T1 (eval, as configured, LinkedIn off), on p620 and razer:**
  - the `claude-shared-mcp.json` text has no `linkedin` key;
  - the `claudeSharedMcpServers` activation contains `retired='["atlassian","linkedin"]'`;
  - the seed (`claudeMcpSettingsInit`) has no `linkedin`.
- **T1 (eval, fixture with `features.ai.mcp.linkedin.enable = true` on p620):**
  - `mcpServers.linkedin.type` is `"stdio"`;
  - the command is a `linkedin-mcp-wrapper` store path whose derivation text contains
    `LINKEDIN_COOKIE_FILE=` and the agenix path `/run/agenix/api-linkedin-cookie`;
  - the activation's retired list is `["atlassian"]`.

  The fixture evaluates without the secret existing.
- **T2 (build):**
  - `just check-syntax`, `just validate`, `just test-host p620` and `just test-host razer` exit 0. The host builds run
    the build-time retire test (`mcpRetireTest`).
  - `nix eval --raw .#nixosConfigurations.p510.config.system.build.toplevel.drvPath` succeeds.
- **T3 (after the switch):** on p620 and razer, `jq '.mcpServers | has("linkedin")' ~/.claude.json` prints `false`,
  and `jq '.mcpServers | keys' ~/.claude.json` lists the same other servers as before.

## Rollback

Revert the merge commit and switch p620 and razer again. Nothing is stored: LinkedIn is off everywhere.

## Deviations

None yet.

## Evidence

- 1: ebb9123fc
- 1: `T1, nix eval on p620 and razer as configured` → no linkedin in the desired set or seed; retired ["atlassian","linkedin"]
- 1: `T1, p620 fixture with linkedin forced on` → stdio wrapper naming the agenix path; retired ["atlassian"]
- 1: `T2, check-syntax, validate, test-host p620 and razer, p510 drvPath eval` → all exit 0

## Review triage

- codex-diff r1: 1 finding
- codex-diff r1 F1 the plan had no evidence or triage recorded => fixed (plan/2026-12-03-3393-linkedin-claude-code.md)
