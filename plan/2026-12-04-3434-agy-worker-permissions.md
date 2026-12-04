---
status: draft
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
   - Check: `scratchpad/check3434.sh` builds `xdg.configFile."agent-mcp/config.json".source` for p620 and razer and prints `.roles.worker.agy`. Expected: `{"model":"gemini-4-hydrogen-medium","permission_mode":"bypassPermissions"}` on both.
   - Red check (before the change): the same command prints `{"model":"gemini-4-hydrogen-medium"}`.
   - Default check: with the option unset, `nix eval` of the option's default gives `"acceptEdits"`.
   - Traps:
     - It is a flag in a shared group, so it is declared in `Users/common/features.nix` and read directly, with no bridge file (#2934).
     - Write no `mkIf cond true`.
2. **Docs.** Add a row or line for the new option next to the other two, in their wording:
   - `docs/tooling/agent-mcp.md:25-26` (table: values, default `acceptEdits`, owner `bypassPermissions`, key `roles.worker.agy.permission_mode`);
   - `docs/ai/configuration.md:249-250` (options table) and `:263-264` (example);
   - `docs/ai/working-with-agents.md:146` (prose).

   Check: `npx --no-install markdownlint-cli2` over the three pages → 0 issues.

## Tests

- `just validate`, `just test-host p620` and `just test-host razer` pass. p510's toplevel `drvPath` evaluates.
- **Runtime, after deploying p620:**
  1. Run a trivial agy implement run in a scratch linked worktree. Its prompt asks for a file to be created and the directory listed.
  2. Expect a verdict other than `denied_actions`, and a diff with only that file.
  3. Remove the scratch worktree afterwards.

## Rollback

Set `agentMcpAgyWorker` back to `"acceptEdits"` in the profile, or revert the merge, then switch.

## Deviations

None yet.

## Evidence

- 1 red: `scratchpad/check3434.sh before the change` → p620 and razer {"model":"gemini-4-hydrogen-medium"}

## Review triage
