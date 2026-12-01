---
status: draft
issue: 3316
spec: spec/2026-11-30-3316-agent-mcp-switch.md
coders:
  1: coder    # flake input and overlay: routine, follows the herdr pattern
  2: coder    # new Home Manager module and generated config: routine Nix
  3: coder    # three client registrations: routine Nix and activation shell
  4: coder    # skill rewrites: prose plus tool calls; Codex stays free to review the diff
  5: coder    # policy text and update flows: prose; same reason as step 4
  7: coder    # removing agent-run: mechanical
reviewers:
  - codex     # plan review (team policy default when Claude is the manager)
  - codex     # diff review: every step is implemented by Claude's coder, so Codex is the other provider (agy is no longer a target, per the spec)
files:
  - plan/2026-11-30-3316-agent-mcp-switch.md
  - flake.nix
  - flake.lock
  - overlays/default.nix
  - modules/programs/agent-team.nix
  - home/development/agent-mcp.nix
  - home/development/default.nix
  - home/development/claude-code-mcp.nix
  - home/development/codex-cli.nix
  - home/development/antigravity-config.nix
  - home/development/claude-code-skills/default.nix
  - home/development/claude-code-skills/handoff/SKILL.md
  - home/development/claude-code-skills/second-opinion/SKILL.md
  - home/development/claude-code-commands/default.nix
  - home/development/agent-run.nix
  - home/development/agent-run.sh
  - home/development/agent-run.test.sh
  - home/development/agy-review.sh   # comment that names agent-run.nix
  - modules/programs/claude-code-managed.nix
  - modules/programs/claude-code-managed-claude.md
  - agent-rules/codex-standards.md
  - agent-rules/agy-standards.md
  - AGENTS.md
  - docs/applications/herdr.md
  - docs/architecture/agent-delegation.md
  - .claude/commands/update-antigravity.md
  - .github/workflows/claude-code-watch.yml   # only if the update flow lives here (step 5)
dependencies:
  - flake.nix    # new input agent-mcp
  - flake.lock
---

# Plan: Switch handoff, second-opinion and the team policy to agent-mcp

## Context

Claude Code drives Codex and agy through shell wrappers. The main ones are
`agent-run`, `codex-implement` and `agy-implement`, and the `handoff` and
`second-opinion` skills run on them. agent-mcp
(github.com/olafkfreund/agent-mcp, merged in PR #2) is a local MCP server
that does the same for all three agents in every direction. This plan
installs it through Nix, points the skills and the team policy at it, and
retires `agent-run`.

## Approved decisions (from the spec)

- **agy is no longer a target by default.** Nothing starts agy for another
  agent, because Google's Antigravity terms bar third-party tools from
  accessing the service.
  - agy stays a caller: an agy session can use agent-mcp to reach Claude
    Code and Codex.
  - One switch, `agyTarget` (default `false`), turns agy back on as a
    target in agent-mcp's config, the routing text, the default reviewers
    and `second-opinion`.
  - *Form:* `agyTarget` is a plain attribute in
    `modules/programs/agent-team.nix`, not a NixOS option. That file is a
    plain attrset imported by both the NixOS and Home Manager modules, so
    one attribute reaches every consumer.
- **herdr:** `herdr-team` is unchanged and out of scope. agent-mcp runs
  with `herdr.enabled = false`.
- **Policy text** names the skills (`handoff`, `second-opinion`), not
  agent-mcp's tools.
- **Package:** a flake input `agent-mcp`, pinned by `flake.lock`, exposed
  as `pkgs.agent-mcp`. The package has `bin/agent-mcp` and skills at
  `lib/node_modules/@olafkfreund/agent-mcp/skills/{agent-mcp-delegate,agent-mcp-review}`.
- **Config:** `~/.config/agent-mcp/config.json` is generated from the role
  map.
  - `protected_paths = ["~/.config/nixos"]`.
  - `required_guards`:
    - claude: `/etc/claude-code/hooks/coder-guard`;
    - codex: `/etc/codex/hooks/coder-guard` (`claude-code-managed.nix:1175`);
    - agy: `/etc/antigravity/hooks/coder-guard`.

    Each is `{path, kind: "executable"}`.
  - `coder_markers`: codex `CODEX_CODER=1`, agy `AGY_CODER=1`.
  - `backends.agy.enabled = agyTarget`.
  - `allow_unverified = true` for each backend: review and ask only;
    implement still needs `agent-mcp doctor --probe` after a CLI update.
  - `herdr.enabled = false`.
  - The config is validated at build time.
- **Registrations** use the profile path
  `${config.home.profileDirectory}/bin/agent-mcp` with `serve`, never a
  store path. `~/.claude` and `~/.gemini` sync between hosts, and this
  follows the graphify precedent at `antigravity-config.nix:92-96`.
  - Claude: user scope, through `claude-code-mcp.nix`.
  - Codex: `[mcp_servers.agent_mcp]` with `tool_timeout_sec = 60` and
    `env_vars = ["AGENT_MCP_DEPTH"]`.
  - agy: `timeoutSeconds: 300`, with tools `agents_list`, `run_start`,
    `run_status`, `run_result`, `run_send` and `run_cancel` marked
    `eager: true`.
- **Skills:**
  - `handoff` and `second-opinion` are rewritten on agent-mcp tools and
    installed to every agent.
  - `agent-mcp-delegate` and `agent-mcp-review` are installed from the
    package.
  - `reviewer-contract.md` is unchanged.
- **Retire `agent-run`** last, after verification. `herdr-run`,
  `herdr-team`, `agy-review`, `codex-implement` and `agy-implement` stay;
  a follow-up issue covers the last two.
- **Hosts:** p620 and razer get the module. p510 gets rule text only, and
  building or deploying it needs the owner's OK.

## Steps

The manager commits each step. Workers never stage, commit, push, deploy
or switch. Each step ends with `nix flake check --no-build` passing, plus
the step's own check.

1. **Flake input.**
   - `flake.nix`: add the input next to `herdr` (around line 343):
     ```nix
     agent-mcp = {
       url = "github:olafkfreund/agent-mcp";
       inputs.nixpkgs.follows = "nixpkgs";
     };
     ```
     Add a comment saying it is pinned by the lock and bumped with
     `nix flake update agent-mcp`.
   - `overlays/default.nix` (next to `herdr`, line 20-22):
     ```nix
     agent-mcp = inputs.agent-mcp.packages.${prev.stdenv.hostPlatform.system}.default;
     ```
   - Then run `nix flake lock`.

   → Verify:
   ```sh
   nix build .#nixosConfigurations.p620.pkgs.agent-mcp
   ./result/bin/agent-mcp --help
   ```
   Both succeed, and `ls result/lib/node_modules/@olafkfreund/agent-mcp/skills`
   lists both skills.

   Traps: `flake.lock` must change only for the new input. Check with
   `git diff flake.lock`.
2. **`agyTarget` switch and the agent-mcp module.**
   - `modules/programs/agent-team.nix`: add `agyTarget = false;` beside
     `limits`, with a one-line comment citing Google's terms and #3316.
   - New `home/development/agent-mcp.nix`, imported in
     `home/development/default.nix` next to `./agent-run.nix` (line 18),
     under `features.development.enable`:
     - `home.packages = [ pkgs.agent-mcp ];`
     - `xdg.configFile."agent-mcp/config.json"` is generated with
       `pkgs.formats.json`.
   - **Role mapping:** `roles.<role>.claude` and `.codex` are
     `{ model; effort; }` from `team.roles`. `roles.<role>.agy` is
     `{ model = "${model}-${effort}"; }`, because agy names encode the
     effort; this matches the table row in `agent-team.nix:26-28`.
   - **Build-time validation:** a `runCommand` sets `AGENT_MCP_CONFIG` to
     the generated file, with empty temporary `HOME`, `XDG_CONFIG_HOME` and
     `XDG_STATE_HOME`, and runs `agent-mcp runs list`. It fails the build
     if the config is rejected. Confirm once by hand that an invalid key
     makes this fail.

   → Verify:
   - `nix build` of the p620 Home Manager activation package passes;
   - `jq .` on the generated file shows the four roles, agy disabled and
     no secrets.

   Traps:
   - Don't set `policy.max_depth` (the default 2 is fine).
   - No secrets or host names beyond the guard paths.
3. **Registrations.**
   - **Claude** (`claude-code-mcp.nix`): add
     `agent-mcp = { type = "stdio"; command = "${config.home.profileDirectory}/bin/agent-mcp"; args = [ "serve" ]; };`
     to the declared servers, gated on `dev.enable`, like `graphify` (lines
     90-95).
   - **Codex** (`codex-cli.nix`, after `codexNixdMcp` at line 109): add an
     activation entry `codexAgentMcp`.
     - If `codex mcp get agent_mcp` fails, append this table to
       `$HOME/.codex/config.toml` (create it if missing):
       ```toml
       [mcp_servers.agent_mcp]
       command = "<profile>/bin/agent-mcp"
       args = ["serve"]
       tool_timeout_sec = 60
       env_vars = ["AGENT_MCP_DEPTH"]
       ```
     - Write it under `$DRY_RUN_CMD`, preceded by a blank line.
     - `codex mcp add` can't set `tool_timeout_sec`, so append instead.
   - **agy** (`antigravity-config.nix`, `sharedMcpServers`, lines 72-96):
     add an `agent-mcp` entry with the profile path, `args = [ "serve" ]`,
     `timeoutSeconds = 300` and the six eager tools.
     - It is added unconditionally under `dev.enable`, because agy as a
       caller is allowed.
     - The additive merge keeps an existing entry.

   → Verify:
   - On a scratch `HOME`, run the activation script's Codex block twice:
     the table is appended once.
   - `nix build` of the Home Manager package for p620 and razer passes.

   Traps:
   - Never `exit` in an activation entry (`codex-cli.nix:107`).
   - The Claude reconcile only adds; removal later needs
     `retiredMcpServers`.
4. **Skills.**
   - `claude-code-skills/default.nix`:
     - add `agent-mcp-delegate` and `agent-mcp-review` to `localSkills`,
       with `src` pointing at the package's skills directory and
       `to = everyAgent`;
     - change `second-opinion` and `handoff` to `to = everyAgent`, with
       updated comments. #1831 and #2291 limited these to Claude so
       reviewers and implementers could not delegate to each other.
       agent-mcp's children get no agent-mcp server unless the role's
       `allow_delegate` is set, which it is not here, so a run cannot
       delegate again.
     - Replace the assert (lines 84-88) with one that checks
       `second-opinion/SKILL.md` contains `run_start` and
       `review_target`, and that `handoff/SKILL.md` contains `run_start`
       and `kind: implement` (or the exact strings the rewrite uses).
   - `handoff/SKILL.md`: replace the `agent-run` section (around line 29)
     with:
     - `run_start` (`backend` from the plan's `coders:`, `kind:
       implement`, `role: worker`, `cwd` = the task's linked worktree,
       `prompt` = the step text plus the plan path);
     - then `run_status` until it finishes, and `run_result`;
     - the verdict (`status`, `reason`, `changed_files`) replaces
       `agent-run`'s JSON line.
     - Keep the hard rules and the herdr-team section (lines 53-72).
     - Say agy is only a valid `coders:` target when `agyTarget` is on.
   - `second-opinion/SKILL.md`:
     - Each review is `run_start` (`kind: review`, `role: reviewer`,
       `review_target` `uncommitted`, `base:<ref>` or `commit:<sha>`, or
       `kind: ask` for a plan), with the reviewer contract text in the
       prompt.
     - The "other provider" rule: with agy off, use Codex, or Claude Code
       when Codex leads.
     - Keep the herdr-team path (lines 102-105).
     - Keep the `agy-review` and `codex -p review` text only in a short
       "agy target on" section, or drop it if the assert no longer needs
       it.

   → Verify:
   - `nix build` passes (the assert);
   - `ls ~/.claude/skills ~/.agents/skills` after step 6 shows all four
     skills.

   Traps:
   - SKILL.md must stay client-neutral, with no Claude-only syntax.
   - The reviewer contract path is still mentioned.
5. **Policy text and update flows.**
   - `modules/programs/claude-code-managed-claude.md`:
     - Lines 32, 50-55, 69, 81 and 93-95: replace `codex-implement`,
       `agy-implement` and `agent-run` wording with the `handoff` and
       `second-opinion` skills.
     - Routing and default reviewers come from a new placeholder
       `@agent_routing@`, which `claude-code-managed.nix` (around line
       1166) fills with one of two texts, depending on `team.agyTarget`:
       - **off:** large mechanical edits go to the manager's worker or
         Codex; small tricky logic goes to Codex; plan review is Codex
         (Claude Code when Codex leads); diff review is whichever of
         Claude Code and Codex didn't implement;
       - **on:** today's text, verbatim.
   - `agent-rules/codex-standards.md:36` and `agent-rules/agy-standards.md:8`:
     name the skills.
   - `claude-code-commands/default.nix:26-29`: `agent-run` becomes the
     `handoff` skill. The parallel-steps text keeps its worktree recipe but
     drops "(`agent-run` refuses a dirty worktree)" in favour of agent-mcp's
     own refusal (an empty index and a linked worktree).
   - `AGENTS.md:64, 90-116`, `docs/applications/herdr.md:177`,
     `docs/architecture/agent-delegation.md`: update the wording.
   - **Update flows:** add an `agent-mcp doctor --probe --backend <x>`
     step after a version bump.
     - Add it to `.claude/commands/update-antigravity.md` (around line 117).
     - Add it to wherever the Claude Code update is applied. Find it with
       `grep -rn claude-code-update .github`; if that's only a watcher
       workflow, add the note to the update command or doc it opens.

   → Verify:
   - `nix build` passes;
   - the generated AGENTS.md is under 32 KiB: `wc -c` on the built files
     for Codex and agy;
   - `grep -rn "agent-run\|codex-implement\|agy-implement"` on the policy
     files finds only the intended mentions.

   Traps:
   - Codex's 32 KiB cap.
   - p510 gets this text, but it is only built when the owner approves.
6. **Switch and verify. Manager, p620.**
   - Announce on the agent bus first.
   - Run `nixos-rebuild switch` on p620; razer follows the normal flow.
   - Then check:
     - `agent-mcp doctor` exits 0, with agy "disabled in config";
     - `claude mcp list`, `codex mcp list` and agy's MCP list each show
       agent-mcp;
     - `~/.codex/config.toml` has the table once;
     - after a second switch, it is still there once.
   - End to end, in a scratch repository under `$TMPDIR` with a linked
     worktree on a feature branch:
     - `handoff`, Claude Code → Codex: implement, a non-empty diff,
       nothing staged, HEAD unmoved;
     - `handoff`, Codex → Claude Code: the same;
     - `second-opinion` from Claude Code: a Codex review of an uncommitted
       change;
     - from an agy session, agent-mcp hands an ask to Codex;
     - implement in `~/.config/nixos` is refused with `protected_path`.

   → Record a pass/fail table for the PR.

   Traps: p510 is never built or deployed without the owner's OK.
7. **Retire `agent-run`.** Only after step 6 passes.
   - `home/development/agent-run.nix:104-112`: remove the `agent-run`
     package. Keep `herdr-run`, `herdr-team` and `agy-review`. Consider
     renaming the file only if it then holds no `agent-run`; that is
     optional, and skipping it is the default.
   - Delete `agent-run.sh` and `agent-run.test.sh`.
   - Fix the comment at `agy-review.sh:37` if it names `agent-run.nix`
     and the file was renamed.

   → Verify:
   - `nix build` for p620 and razer;
   - `grep -rn agent-run --include=*.nix --include=*.md --include=*.sh . | grep -vE '^./(intent|spec|plan)/'`
     is empty, apart from prose saying it was retired.

   Traps: none beyond the build.

## Tests

- `nix flake check --no-build`, plus `nix build` of the p620 and razer
  Home Manager and system closures.
- The build-time config validation (step 2) and the skills assert
  (step 4).
- Step 6's checks on p620.
- CI on the PR.

## Rollback

- Revert the merge commit and switch.
- The old wrappers stay installed until step 7, so a revert of step 7 alone
  restores `agent-run`.
- Registrations left behind after a revert:
  - Claude: `claude mcp remove agent-mcp` (the reconcile doesn't remove);
  - Codex: delete the `[mcp_servers.agent_mcp]` table from
    `~/.codex/config.toml`;
  - agy: delete the `agent-mcp` entry from `~/.gemini/config/mcp_config.json`.

## Follow-ups (not in this plan)

- Remove `codex-implement` and `agy-implement` once nothing calls them.
- Re-enable `agyTarget` if Google confirms in writing.

## Deviations

None yet.
