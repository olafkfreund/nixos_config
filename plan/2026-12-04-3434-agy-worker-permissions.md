---
status: approved
issue: 3434
spec: spec/2026-12-04-3434-agy-worker-permissions.md
tiers:
  1: "heavy — widens what a delegated agent may do (permissions); red check: the generated config has no agy permission_mode today"
  2: "light — documentation in three pages, checked by markdownlint"
reviewers:
  - codex (plan)  # step 1 is heavy, so the plan review runs
  - codex (diff)  # a different provider from the implementer (Claude, the manager)
files:
  - plan/2026-12-04-3434-agy-worker-permissions.md
  - Users/common/features.nix
  - home/development/agent-mcp.nix
  - Users/olafkfreund/profile.nix
  - Users/olafkfreund/p510_home.nix
  - docs/tooling/agent-mcp.md
  - docs/ai/configuration.md
  - docs/ai/working-with-agents.md
dependencies: []
---

<!-- markdownlint-disable MD013 -->

# Plan: let agent-mcp's agy workers run without permission prompts

The manager does both steps, in order, in one session. Each is small, so nothing is handed off and `coders:` is empty.

## Approved decisions (from the spec)

- **New option:** `features.development.agentMcpAgyWorker`.
  - Type `types.enum [ "acceptEdits" "bypassPermissions" ]`, default `"acceptEdits"`.
  - Description: "Permission mode of agent-mcp's agy workers".
  - It sits next to `agentMcpClaudeWorker` and `agentMcpCodexWorker`.
- **Wiring:** `home/development/agent-mcp.nix` writes it to `roles.worker.agy.permission_mode`.
  - `lib.recursiveUpdate` keeps the agy `model`.
  - agent-mcp skips agy's permission prompts for an implement run only when this key is `"bypassPermissions"` (`dist/backends/agy.js:109`).
- **The owner's profiles** set it to `"bypassPermissions"` (#2812): `Users/olafkfreund/profile.nix` for p620 and razer, and `Users/olafkfreund/p510_home.nix` for p510.
- **Unchanged:** review and ask runs, the coder guard, `agyTarget`, and the default for any other user.
- **p510** is evaluated only, never built or deployed without the owner's OK.

## Steps

1. **Option, wiring and profiles.**
   - `Users/common/features.nix:78-82`: add the `agentMcpAgyWorker` option after `agentMcpCodexWorker`, in the same shape.
   - `home/development/agent-mcp.nix:26-29`: add `agy.permission_mode = dev.agentMcpAgyWorker;` to the `worker` block.
   - `Users/olafkfreund/profile.nix:140` and `Users/olafkfreund/p510_home.nix:46`: add `agentMcpAgyWorker = "bypassPermissions";` after the Codex line.
   - Check (owner value), run before and after the change. It must fail before and pass after:

     ```bash
     for h in p620 razer; do
       f=$(nix build --no-link --print-out-paths ".#nixosConfigurations.$h.config.home-manager.users.olafkfreund.xdg.configFile.\"agent-mcp/config.json\".source")
       jq -e '.roles.worker.agy == {"model":"gemini-4-hydrogen-medium","permission_mode":"bypassPermissions"}' "$f"
     done
     ```

   - Check (the generator reads the option): the same build for p620 with the owner value forced to `"acceptEdits"` must give `.roles.worker.agy.permission_mode == "acceptEdits"`. This uses `nix build --impure --expr` over `(builtins.getFlake (toString ./.)).nixosConfigurations.p620.extendModules { modules = [ { home-manager.users.olafkfreund.features.development.agentMcpAgyWorker = lib.mkForce "acceptEdits"; } ]; }`.
     - A hard-coded `bypassPermissions` in the generator fails this check.
     - The option's default must also be `"acceptEdits"`: `nix eval` of `options.features.development.agentMcpAgyWorker.default` in the same home config.
     - Together, an unset option gives `acceptEdits`.
   - Traps:
     - It is a flag in a shared group, so it is declared in `Users/common/features.nix` and read directly, with no bridge file (#2934).
     - Write no `mkIf cond true`.
2. **Docs.** Add a row or line for the new option next to the other two, in their wording:
   - `docs/tooling/agent-mcp.md:25-26` (table: values, default `acceptEdits`, owner `bypassPermissions`, key `roles.worker.agy.permission_mode`);
   - `docs/ai/configuration.md:249-250` (options table) and `:263-264` (example);
   - `docs/ai/working-with-agents.md:146` (prose).

   Fix the stale passages on the same page, `docs/tooling/agent-mcp.md`:
   - **Line 27:** `agyTarget`'s "Set here" is `true` (`modules/programs/agent-team.nix:26`).
   - **Line 29:** "The three `features.development` options" becomes four.
   - **Line 36:** agent-mcp does set `AGY_WORKTREE` for implement runs (`dist/backends/agy.js:124`). Replace the line with the agy worker's permission option.
   - **Line 47:** the worker row names all three backends and the three worker options.

   Check: `npx --no-install markdownlint-cli2` over the three pages → 0 issues. Then `grep -n "AGY_WORKTREE\|three .features\|two worker" docs/tooling/agent-mcp.md` → no stale claim left.

## Tests

- `just validate`, `just test-host p620` and `just test-host razer` pass. p510's toplevel `drvPath` evaluates.
- **Runtime, after deploying p620:**
  1. **Setup:** a throwaway git repo in the session scratchpad, plus a linked worktree of it on a disposable branch (`smoke-3434`), with a clean index. Not `~/.config/nixos`, and not a protected branch.
     - If agent-mcp reports `guard_unprobed` or `backend_unverified`, run `agent-mcp doctor --probe --backend agy` once.
  2. **The run:** `run_start` with backend `agy`, `kind: implement`, `role: worker`.
     - The prompt runs a shell command: `printf ok > smoke.txt && ls`.
  3. **Pass:**
     - verdict `succeeded`, not `denied_actions`, `timed_out` or any failure;
     - at least one shell tool result with `ok: true`;
     - `git status --porcelain --untracked-files=all` in the worktree shows only `?? smoke.txt`, containing `ok`.
  4. **Cleanup:** remove the worktree and the throwaway repo only when step 3 holds. Otherwise keep them for inspection.

## Rollback

Set `agentMcpAgyWorker` back to `"acceptEdits"` in the profile, or revert the merge, then switch.

## Deviations

None yet.

## Evidence

- 1 red: `step 1 owner-value check before the change (printed .roles.worker.agy)` → p620 and razer {"model":"gemini-4-hydrogen-medium"}, no permission_mode
- 1: 00427d21b
- 1: `step 1 owner-value jq -e check on p620 and razer` → PASS on both
- 1: `step 1 forced acceptEdits build via extendModules (scratchpad gen3434.nix)` → permission_mode acceptEdits, PASS
- 1: `lib.evalModules over Users/common/features.nix, agentMcpAgyWorker` → acceptEdits
- 2: ec95a2172
- 2: `npx --no-install markdownlint-cli2 docs/tooling/agent-mcp.md docs/ai/configuration.md docs/ai/working-with-agents.md` → 0 issues
- 2: `grep stale AGY_WORKTREE, three-options and two-worker text in docs/tooling/agent-mcp.md` → none left

## Review triage

- codex-plan r1: 4 findings
- codex-plan r1 F1 [blocker] check lived in an untracked script with no assertion => fixed (plan/2026-12-04-3434-agy-worker-permissions.md)
- codex-plan r1 F2 [blocker] option default alone does not prove the generator reads it => fixed (plan/2026-12-04-3434-agy-worker-permissions.md)
- codex-plan r1 F3 [blocker] runtime test passed on any non-denied failure; setup unspecified => fixed (plan/2026-12-04-3434-agy-worker-permissions.md)
- codex-plan r1 F4 stale AGY_WORKTREE, agyTarget and option-count text on the same page => fixed (plan/2026-12-04-3434-agy-worker-permissions.md)
- codex-diff r1: 1 findings
- codex-diff r1 F1 docs implied bypass also covers implement runs in plan mode => fixed (docs/ai/configuration.md)
