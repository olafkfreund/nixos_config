---
status: approved
issue: 3434
intent: intent/2026-12-04-3434-agy-worker-permissions.md
---

<!-- markdownlint-disable MD013 -->

# Spec: let agent-mcp's agy workers run without permission prompts

## Design

Add a third worker option, shaped like the two that exist.

- **`Users/common/features.nix`:** a new `features.development.agentMcpAgyWorker`.
  - Type `types.enum [ "acceptEdits" "bypassPermissions" ]`, default `"acceptEdits"`.
  - Description: "Permission mode of agent-mcp's agy workers".
  - It sits next to `agentMcpClaudeWorker` and `agentMcpCodexWorker`.
- **`home/development/agent-mcp.nix`:** the `worker` block of the role overrides (lines 25-30) gets `agy.permission_mode = dev.agentMcpAgyWorker;`.
  - `lib.recursiveUpdate` keeps the agy `model` that comes from `team.roles`.
  - Why this key: agent-mcp (`dist/backends/agy.js:109`) passes `--dangerously-skip-permissions` to an implement run only when `config.roles[role].agy.permission_mode === "bypassPermissions"`, and the run is not in plan mode.
  - Its config schema (`dist/config.js:13`) accepts `permission_mode` as an optional name.
  - Any other value (here `"acceptEdits"`) leaves today's behaviour: agy runs in `accept-edits` mode with prompts.
- **The owner's profiles:** `agentMcpAgyWorker = "bypassPermissions";` next to the other two.
  - `Users/olafkfreund/profile.nix:139-140` covers p620 and razer.
  - `Users/olafkfreund/p510_home.nix:45-46` covers p510.
  - Both cite the #2812 decision, like their neighbours.
- **Docs:** each place that lists the two worker options gets the third, with the same columns and wording:
  - `docs/tooling/agent-mcp.md:25-26`;
  - `docs/ai/configuration.md:249-250` and `:263-264`;
  - `docs/ai/working-with-agents.md:146`.

Unchanged by this design:

- review and ask runs: plan mode with permissions skipped, already;
- the `antigravityGuard` binary and the coder guard (`/etc/antigravity/hooks/coder-guard`), which still block commits and deploys;
- `agyTarget`, which still decides whether agy is enabled at all.

## Alternatives rejected

- **Set `permission_mode` for agy unconditionally in `agent-mcp.nix`.** That would remove the per-user choice the other two options keep, and the restricted default the intent requires.
- **One option for all three backends.** Each backend's values have different names: Codex uses sandbox names. That would rename two existing options for no gain.
- **Run agy implement steps through the `agy-implement` fallback instead of agent-mcp.** That bypasses agent-mcp's worktree, verdict and changed-files checks, which the handoff skill relies on.
- **Change agent-mcp to skip permissions for every agy implement run.** That is an upstream policy change. The repo already has the switch it needs.

## Risks

- **A wider agy worker.** With permissions skipped, an agy implement run can run any shell command in its worktree.
  - What limits it: the coder guard hook (blocks commit, push, deploy, switch and reboot), the linked-worktree requirement, and the diff review.
  - This is the same position as the Claude Code and Codex workers today, which #2812 accepted.
- **Hosts:** p620 and razer get the new config at the next deploy. p510's profile changes but is not built or deployed without the owner's OK. The p510 configuration is evaluated only.
- **If agent-mcp ever renames the key,** the option would silently stop working. The runtime check below would show it.

## Verification

- **Eval and build:** `just validate`, `just test-host p620` and `just test-host razer`, plus an eval of p510's toplevel `drvPath`.
- **Generated config:**
  - The built home config for p620 must give `jq '.roles.worker.agy' config.json` → `{"model": "gemini-4-hydrogen-medium", "permission_mode": "bypassPermissions"}`.
  - The model must be unchanged.
  - A default user (option unset) must get `"acceptEdits"`.
- **Runtime, after deploying p620:** a trivial agy implement run in a scratch linked worktree, with a prompt that needs a shell command (for example, create a file and list the directory).
  - Its verdict must not be `denied_actions`.
  - The diff is checked, and the scratch worktree is removed.
- **Docs:** markdownlint over the changed pages.
