---
status: approved
issue: 3670
spec: spec/2026-12-13-3670-agent-mcp-llm-index.md
tiers:
  1: "light — a few lines in three Nix files plus an assertion; the host builds and just validate are the check"
coders:
  1: "agy — owner: 'use agy for implementations' (2026-12-13), a provider other than the manager's"
reviewers:
  - "codex (plan) — default plan reviewer"
  - "agy (plan) — owner asked agy to review the plans too (2026-12-13)"
  - "codex (diff) — a provider other than agy, which implements step 1"
files:
  - home/development/agent-mcp.nix
  - hosts/common/nixos/llm-index.nix
  - Users/common/features.nix
  - plan/2026-12-13-3670-agent-mcp-llm-index.md
dependencies: []
---

# Plan: give agent-mcp's delegated runs the public llm-index

## Summary

Every agent-mcp role gets `child_mcp = [ "llm-index" ]`, but only on hosts
whose Home Manager config enables `services.llm-index` (p620 and razer).
p510 runs agent-mcp without llm-index, so its config must stay unchanged:
there, Claude runs would otherwise fail with "Claude MCP server definitions
cannot be read".

- **Explicit list only:** no `"inherit"`, no `allow_delegate`.
- **The explorer's `lean.tools` is unchanged.** It limits built-in tools
  only, and a probe on 2026-12-13 showed a plan-mode Claude child with that
  list calls `mcp__llm-index__search` through `ToolSearch`.
- **Public tier only:**
  - an HM assertion fails the build if the registered definition (`want`)
    has any argument containing `private`;
  - the `llmIndexMcp` activation deletes any project-local `llm-index` entry
    from `~/.claude.json`, because agent-mcp prefers project-local entries
    (`agent-mcp src/backends/claude.ts:107`). None exist today.
- **Permission modes:** Claude children in `plan` (ask, review) and
  `bypassPermissions` (this host's workers) can call it; `acceptEdits` and
  `dontAsk` deny MCP calls. The worker option's description says so.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 every role on p620 and razer has child_mcp llm-index, and p510's config is unchanged | `cmd: set -e; for h in p620 razer; do f=$(nix build --no-link --print-out-paths .#nixosConfigurations.$h.config.home-manager.users.olafkfreund.xdg.configFile.\"agent-mcp/config.json\".source); test "$(jq -c '[.roles[].child_mcp]' $f)" = '[["llm-index"],["llm-index"],["llm-index"],["llm-index"]]'; done; f=$(nix build --no-link --print-out-paths .#nixosConfigurations.p510.config.home-manager.users.olafkfreund.xdg.configFile.\"agent-mcp/config.json\".source); test "$(jq -c '[.roles[].child_mcp // empty]' $f)" = '[]'` | pre-merge |
| O2 nothing else changes, and a private registration fails evaluation | `agent-mcp config preview` output in the PR shows only child_mcp added; the step 1 negative probe fails with the assertion message | pre-merge |
| O3 an explorer ask run on claude, codex and agy each searches llm-index successfully | three run IDs whose events.ndjson show a successful llm-index search result naming the file that defines FS_IOC_GETFSUUID | post-merge |
| O4 adoption after 30 days | agent-usage.py (nixarchy-llm-index#20) run at deploy for the 30 days before, and again 30 days later: ≥ 30% of explorer and reviewer runs call llm-index; Grep + Glob per delegated run −25% | post-merge |

## Steps

1. `home/development/agent-mcp.nix` (`settings.roles`, lines 25-35),
   `hosts/common/nixos/llm-index.nix` (HM user module, lines 39-110) and
   `Users/common/features.nix` (lines 73-77):
   - **Role settings.** In `agent-mcp.nix`, define
     `llmIndexChild = lib.optionals (lib.attrByPath [ "services" "llm-index" "enable" ] false config) [ "llm-index" ];`
     (this is the HM `config`) and set
     `child_mcp = llmIndexChild;` on `manager`, `reviewer`, `worker` and
     `explorer` inside the existing `lib.recursiveUpdate roles { … }`.
     Merge into the existing `worker`, `reviewer` and `explorer` attrs; add
     `manager`. On p510 the list is empty, so set `child_mcp` only when it
     is non-empty: use `lib.optionalAttrs (llmIndexChild != [ ])` per
     role. Then p510's JSON is byte-identical.
   - **Assertion.** In `llm-index.nix`, inside
     `home-manager.users.olafkfreund`, where `want = cfg.mcpServers.public`
     is in scope (line 44), add:

     ```nix
     assertions = [{
       assertion = !(lib.any (a: lib.hasInfix "private" a) want.args);
       message = "llm-index: agents must only get the public tier";
     }];
     ```

   - **Activation.** In the `llmIndexMcp` activation, for `claude` only:
     when `~/.claude.json` has any `.projects[].mcpServers["llm-index"]`,
     delete those entries with `jq`. Write only if something changed,
     following the activation's existing write-on-difference pattern.
   - **Note.** In `Users/common/features.nix` line 76, the
     `agentMcpClaudeWorker` description gains: "acceptEdits denies MCP tool
     calls, so children lose llm-index."

   → verify:
   - the O1 command passes;
   - `just validate` passes;
   - negative probe: temporarily change line 44 to
     `want = cfg.mcpServers.private;` and run
     `nix eval .#nixosConfigurations.p620.config.system.build.toplevel.drvPath`,
     which must fail with "llm-index: agents must only get the public tier".
     Revert the line.
   - activation probe: on a copy of `~/.claude.json` with an injected
     project-local `llm-index` entry, the jq expression removes it and
     leaves everything else byte-identical.

   Traps:
   - Work only in `~/.config/nixos-3670`, never in `~/.config/nixos`.
   - Don't touch `policy`, the guards or `backends`.
   - `just validate` runs nixpkgs-fmt.
   - `lean.tools` stays as it is.

## Post-merge

1. Before deploy, run `python3 -I scripts/agent-usage.py --days 30 --json`
   from nixarchy-llm-index#20 (or, if #20 is not merged, its branch) and
   post the output on #3670 as the O4 baseline.
2. Read the agent bus and post. Then
   `AGENT_BUS_ANNOUNCED=1 just p620` and
   `AGENT_BUS_ANNOUNCED=1 just deploy-via-p620 razer`.
3. **O3.** For each backend `claude`, `codex` and `agy`: one agent-mcp
   `ask` run with `role: explorer`, prompt "use the llm-index search tool to
   find where FS_IOC_GETFSUUID is used; reply with the file path".
   - Pass means:
     - a successful `tool_result` (`ok: true`) after the llm-index call;
     - a reply naming the right file.
   - agy's ACP log shows a generic `call_mcp_tool`, so for agy the reply
     naming the file is the search-specific evidence. If that is
     ambiguous, mark agy unverified.
   - Record the three run IDs.
4. **O4.** 30 days later, run `agent-usage.py --days 30 --json` again, post
   it beside the baseline, and tick O4 against the thresholds.

## Tests

| Check | Expected |
| --- | --- |
| O1 command | passes for p620 and razer; p510 unchanged |
| `just validate` | passes |
| negative probe | evaluation fails with the assertion message |
| activation probe | a project-local entry is removed; the rest is identical |
| CI | p510, p620 and razer pass |

## Rollback

Revert the PR and redeploy. Children lose llm-index again. No data is
involved.

## Deviations

From the spec, found in the plan reviews (Codex and agy, 2026-12-13):

- **The list depends on the host.** `child_mcp` is set only where
  `services.llm-index` is enabled, because p510 has no llm-index.
- **The activation removes project-local entries.** agent-mcp prefers
  project-local Claude entries over user scope, so a project-local entry
  could otherwise bypass the assertion.
- **The assertion matches any `private` substring** in the arguments, not
  only the exact element.
- **Step 1 implementation.** agy's run `4ff1204f` ended `failed` with reason
  `denied_actions`: one `run_command` was refused by the guard, and its
  edits were left in the worktree. The lead reviewed them and fixed two bugs
  in the activation's jq:
  - the detection used `jq -e` over a stream, which looks only at the last
    project, so an entry in an earlier project was missed;
  - the removal wrote `"mcpServers": null` into every project that has no
    servers.

  Both are fixed, and the lead ran every check.
- **Diff review fixes** (Codex, r1): the activation no longer rewrites
  `~/.claude.json` with jq and mv, which could lose a concurrent save by
  Claude. It lists projects whose `mcpServers` *has* the `llm-index` key,
  so a `null` override is included, and removes each with
  `claude mcp remove -s local llm-index` in that project, through Claude's
  own config writer.
- **Scope of O2.** It covers the MCP route only. Any agent with a shell can
  already run `llm-index mcp --tier private` or read `private.db`
  directly. That predates this change, which does not make it worse, and
  is tracked in #3672.

## Evidence

- 1: `just validate` → All validations complete!
- 1: `jq -c '[.roles[].child_mcp]' <p620, razer config.json>` → four ["llm-index"] lists on both hosts
- 1: `nix eval --json <third host: services.llm-index.enable>` → false, so no child_mcp there
- 1: `nix eval --raw <p620 toplevel drvPath, want = private>` → error: agents must only get the public tier
- 1: `jq -r '<has("llm-index") per project>' <synthetic projects file>` → /a /d (null and real entries only)
- 1: `claude mcp add -s local llm-index; claude mcp remove -s local llm-index` → 1 local entry, then 0
- 1: `agent-mcp config preview patch3670.json` → loosening: the four roles' child_mcp only
- 1: a173a166c
- 1: f115d307a
- O1: `jq -c '[.roles[].child_mcp]' <p620, razer config.json>` → four ["llm-index"]; third host has none
- O2: `agent-mcp config preview patch3670.json` → only child_mcp loosened; the private probe fails eval

## Review triage

- codex-plan r1: 10 findings
- codex-plan r1 F1 [blocker] unconditional child_mcp breaks Claude runs on the host without llm-index => fixed (3557bd006)
- codex-plan r1 F2 a project-local Claude entry takes precedence over the public user entry => fixed (3557bd006)
- codex-plan r1 F3 plan not in the checker format (Done when, numbered steps, post-merge) => fixed (3557bd006)
- codex-plan r1 F4 O3 must require a successful search result, not just a call => fixed (3557bd006)
- codex-plan r1 F5 the O1 check must build and inspect the exact JSON file => fixed (3557bd006)
- codex-plan r1 F6 attach the agent-mcp config preview, not only a jq diff => fixed (3557bd006)
- codex-plan r1 F7 the option is declared in Users/common/features.nix => fixed (3557bd006)
- codex-plan r1 F8 the negative probe must mutate want and force the toplevel => fixed (3557bd006)
- codex-plan r1 F9 capture the O4 baseline at deploy time => fixed (3557bd006)
- codex-plan r1 F10 the bus flag must also prefix the razer deploy => fixed (3557bd006)
- agy-plan r1: 5 findings
- agy-plan r1 F1 [blocker] the host without llm-index breaks at runtime => fixed (3557bd006)
- agy-plan r1 F2 the grep cannot find the option declaration => fixed (3557bd006)
- agy-plan r1 F3 assertion should match any private substring; the probe mutated the wrong thing => fixed (3557bd006)
- agy-plan r1 F4 O3 must use the explorer role and check ok tool results => fixed (3557bd006)
- agy-plan r1 F5 unrunnable nix eval check and missing razer flag => fixed (3557bd006)
- codex-diff r1: 3 findings
- codex-diff r1 F1 a later private registration or any shell can still reach the private tier => deferred: #3672
- codex-diff r1 F2 jq and mv rewrite of ~/.claude.json can lose a concurrent Claude save => fixed (f115d307a)
- codex-diff r1 F3 null llm-index overrides were not detected or removed => fixed (f115d307a)
