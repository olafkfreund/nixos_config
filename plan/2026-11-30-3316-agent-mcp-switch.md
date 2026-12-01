---
status: approved
issue: 3316
spec: spec/2026-11-30-3316-agent-mcp-switch.md
coders:
  1: coder    # flake input, overlay and host flag: routine, follows the herdr/graphify pattern
  2: coder    # Home Manager module and generated config: routine Nix
  3: coder    # registrations and the Codex activation script with its test: routine Nix and shell
  4: coder    # skill rewrites: prose plus tool calls; keeps Codex free to review the diff
  5: coder    # policy text and update flows: prose; same reason as step 4
  7: coder    # removing agent-run: mechanical
reviewers:
  - codex     # plan review (team policy default when Claude is the manager)
  - codex     # diff review: Claude's coder implements every step, so Codex is the other provider (agy is no longer a target, per the spec)
files:
  - plan/2026-11-30-3316-agent-mcp-switch.md
  - flake.nix
  - flake.lock
  - overlays/default.nix
  - Users/common/features.nix
  - Users/olafkfreund/profile.nix
  - modules/programs/agent-team.nix
  - home/development/agent-mcp.nix
  - home/development/codex-agent-mcp.sh
  - home/development/codex-agent-mcp.test.sh
  - home/development/default.nix
  - home/development/claude-code-mcp.nix
  - home/development/codex-cli.nix
  - home/development/antigravity-config.nix
  - home/development/agent-rules.nix
  - home/development/agent-rules/codex-standards.md
  - home/development/agent-rules/agy-standards.md
  - home/development/claude-code-skills/default.nix
  - home/development/claude-code-skills/handoff/SKILL.md
  - home/development/claude-code-skills/second-opinion/SKILL.md
  - home/development/claude-code-skills/artifact-workflow/SKILL.md
  - home/development/claude-code-commands/default.nix
  - home/development/agent-run.nix
  - home/development/agent-run.sh
  - home/development/agent-run.test.sh
  - home/development/agy-review.sh   # only its comment naming agent-run.nix, if that file is renamed
  - modules/programs/claude-code-managed.nix
  - modules/programs/claude-code-managed-claude.md
  - AGENTS.md
  - docs/applications/herdr.md
  - docs/architecture/agent-delegation.md
  - .claude/commands/update-antigravity.md
  - .claude/commands/update-claude-code.md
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
installs it through Nix on p620 and razer, points the skills and the team
policy at it, and retires `agent-run`.

## Prerequisite (agent-mcp repository, not this plan)

olafkfreund/agent-mcp#3: children must never get `NIX_CONFIG` (spec A1).
A login shell's `NIX_CONFIG` carries the GitHub token. Step 1 pins a commit
that contains that fix. Until it is merged, step 1 stops.

## Approved decisions (spec plus amendments A1–A6)

- **agy is no longer a target by default.** Google's Antigravity terms bar
  third-party tools from accessing the service.
  - agy stays a caller: an agy session can use agent-mcp to reach Claude
    Code and Codex.
  - `agyTarget` (default `false`) is a plain attribute in
    `modules/programs/agent-team.nix` (A5).
  - Turning it on restores agy as a review target in agent-mcp's config,
    the routing text and `second-opinion`.
  - agy *implementation* also needs agent-mcp to pass `AGY_WORKTREE`. That
    is a follow-up issue, opened in step 7.
- **Hosts (A2).** A new flag `features.development.agentMcp` is set in
  `Users/olafkfreund/profile.nix`, which p620 and razer import and p510
  doesn't. It gates the package, config, registrations and the two
  packaged skills. p510 still gets the rewritten skill and policy text.
- **herdr:** `herdr-team` is unchanged. agent-mcp runs with
  `herdr.enabled = false`.
- **Policy text** names the skills (`handoff`, `second-opinion`), not
  agent-mcp's tools.
- **Package:** the flake input `agent-mcp` is exposed as `pkgs.agent-mcp`.
  It provides `bin/agent-mcp` and skills at
  `lib/node_modules/@olafkfreund/agent-mcp/skills/{agent-mcp-delegate,agent-mcp-review}`.
- **Config** (`~/.config/agent-mcp/config.json`), generated from
  `agent-team.nix`:
  - **Roles:** `roles.<role>.claude` and `.codex` are `{model, effort}`.
    `roles.<role>.agy` is `{model = "<model>-<effort>"}`, because agy names
    carry the effort (`agent-team.nix:26-28`).
  - **Worker permissions (A4, owner decision #2812):**
    `roles.worker.codex.sandbox = "danger-full-access"` and
    `roles.worker.claude.permission_mode = "bypassPermissions"`. Reviewers
    and explorers stay read-only, which agent-mcp enforces for `review` and
    `ask`.
  - **Policy:**
    - `protected_paths = ["~/.config/nixos"]`;
    - `required_guards` (each `{path, kind: "executable"}`):
      - claude: `/etc/claude-code/hooks/coder-guard`;
      - codex: `/etc/codex/hooks/coder-guard` (`claude-code-managed.nix:1175`);
      - agy: `/etc/antigravity/hooks/coder-guard`;
    - `guard_probe.codex = ["sh", "-c", "grep -qF /etc/codex/hooks/coder-guard /etc/codex/requirements.toml"]`.
      This is the registration check `codex-implement` makes
      (`codex-cli.nix:37-43`); copy its exact test.
    - `coder_markers`: codex `{CODEX_CODER = "1"}`, agy `{AGY_CODER = "1"}`.
  - **Backends:** `backends.agy.enabled = agyTarget`;
    `backends.<each>.allow_unverified = true` (review and ask only).
  - `herdr.enabled = false`.
- **Registrations** use the profile path
  `${config.home.profileDirectory}/bin/agent-mcp` with `serve`, never a
  store path. `~/.claude` and `~/.gemini` sync between hosts; the graphify
  precedent is at `antigravity-config.nix:92-96`.
  - Claude: user scope, through `claude-code-mcp.nix`.
  - Codex: `[mcp_servers.agent_mcp]` with `tool_timeout_sec = 60` and
    `env_vars = ["AGENT_MCP_DEPTH"]`.
  - agy: `timeoutSeconds: 300`, with `agents_list`, `run_start`,
    `run_status`, `run_result`, `run_send` and `run_cancel` marked
    `eager: true`.
- **Skills:**
  - `handoff` and `second-opinion` are rewritten on agent-mcp and installed
    to `claude` and `agents` (A6).
  - Contract-bound reviews omit `review_target`. They put the contract, the
    plan path and the exact diff scope in the prompt (A3).
  - `agent-mcp-delegate` and `agent-mcp-review` come from the package.
  - On `backend_unverified`, a skill runs
    `agent-mcp doctor --probe --backend <x>` once, then retries (A6).
- **Plan template:** `coders:` gains `claude`, meaning Claude Code through
  agent-mcp, for plans that Codex or agy lead (A6).
- **Retire `agent-run`** last, after verification. `herdr-run`,
  `herdr-team`, `agy-review`, `codex-implement` and `agy-implement` stay.

## Steps

The manager commits each step. Workers never stage, commit, push, deploy
or switch. "Build" below means building both systems:

```sh
nix build .#nixosConfigurations.p620.config.system.build.toplevel \
          .#nixosConfigurations.razer.config.system.build.toplevel
```

Home Manager is built as part of each system. Every step ends with that
build and `nix flake check --no-build` passing.

1. **Flake input and host flag.** Only after agent-mcp#3 is merged.
   - `flake.nix`, next to `herdr` (around line 343):

     ```nix
     agent-mcp = {
       url = "github:olafkfreund/agent-mcp";
       inputs.nixpkgs.follows = "nixpkgs";
     };
     ```

     Comment that it is pinned by the lock and bumped with
     `nix flake update agent-mcp`.
   - `overlays/default.nix` (next to line 22):

     ```nix
     agent-mcp = inputs.agent-mcp.packages.${prev.stdenv.hostPlatform.system}.default;
     ```

   - `Users/common/features.nix:71`: add
     `agentMcp = mkEnableOption "agent-mcp: cross-agent runs for Claude Code, Codex and agy (#3316)";`.
   - `Users/olafkfreund/profile.nix:136`: add `agentMcp = true;`.
   - Run `nix flake lock`. The locked revision must contain the agent-mcp#3
     fix; check with `git -C <agent-mcp> merge-base --is-ancestor <fix> <rev>`.

   → Verify:
   - `nix build .#nixosConfigurations.p620.pkgs.agent-mcp` succeeds and
     `./result/bin/agent-mcp --help` runs;
   - `ls result/lib/node_modules/@olafkfreund/agent-mcp/skills` lists both
     skills;
   - `git diff flake.lock` touches only the new input.
2. **`agyTarget` and the agent-mcp module.**
   - `modules/programs/agent-team.nix`: add `agyTarget = false;` beside
     `limits`, with a comment citing Google's terms and #3316.
   - New `home/development/agent-mcp.nix`, imported in
     `home/development/default.nix` (next to line 18), all under
     `lib.mkIf (dev.enable && dev.agentMcp)`:
     - `home.packages = [ pkgs.agent-mcp ];`
     - `xdg.configFile."agent-mcp/config.json".source` is a validated file:
       - a `runCommand` writes the JSON (from `pkgs.formats.json`), runs
         `agent-mcp runs list` with `AGENT_MCP_CONFIG` pointing at it and
         empty temporary `HOME`, `XDG_CONFIG_HOME` and `XDG_STATE_HOME`;
       - then it copies the file to `$out`.

       The installed file is that output, so a rejected config fails the
       build.
   - Fill in the config from "Approved decisions".

   → Verify:
   - build;
   - temporarily add an unknown key, confirm the build fails, then
     remove it;
   - `jq .` on the built file shows four roles, agy disabled, the worker
     permissions, the guards and the probe, and no secrets.
   - p510 evaluation check:

     ```sh
     nix eval .#nixosConfigurations.p510.config.home-manager.users.olafkfreund.xdg.configFile --apply 'f: f ? "agent-mcp/config.json"'
     ```

     prints `false`; the same for p620 prints `true`.

   Traps: don't set `policy.max_depth`. No host names in the config.
3. **Registrations.**
   - **Claude** (`claude-code-mcp.nix`, next to `graphify`, lines 90-95,
     under the same `dev.agentMcp` gate):

     ```nix
     agent-mcp = { type = "stdio"; command = "${config.home.profileDirectory}/bin/agent-mcp"; args = [ "serve" ]; };
     ```

     The reconcile replaces declared entries wholesale and removes those in
     `retiredMcpServers`; removing the declaration later needs that list.
   - **Codex:** a new script `home/development/codex-agent-mcp.sh`, run by a
     `codexAgentMcp` activation entry after `codexNixdMcp`
     (`codex-cli.nix:109`), with `DRY_RUN_CMD` passed through. Given the
     config path and the agent-mcp path:
     1. **No `config.toml`:** create it with mode 0600, containing only the
        table.
     2. **A `[mcp_servers.agent_mcp]` header already present** (a literal
        line match): leave the file alone. If
        `codex mcp get agent_mcp --json` shows a different `command`, or no
        `tool_timeout_sec`, print a warning.
     3. **`codex mcp list` fails** (the file doesn't parse): print a
        warning and leave it alone.
     4. **Otherwise:** copy the file with `cp -p` to a temporary file in
        the same directory, append a blank line and the table, then `mv`
        it over the original.

     In a dry run, print what would happen and touch nothing.
   - `home/development/codex-agent-mcp.test.sh`, in the style of
     `agent-run.test.sh`, runs against scratch files and a fake `codex`.
     Cases:
     - fresh;
     - run twice: one table;
     - an existing different table: unchanged, with a warning;
     - malformed: unchanged, with a warning;
     - dry run: unchanged;
     - mode preserved.
   - **agy** (`antigravity-config.nix`, `sharedMcpServers`, lines 72-96,
     under the gate): an `agent-mcp` entry with the profile path,
     `args = [ "serve" ]`, `timeoutSeconds = 300` and the six eager tools.
     An existing entry wins in the merge (line 470), so step 6 checks the
     effective entry.

   → Verify: `bash home/development/codex-agent-mcp.test.sh` passes, and
   build.

   Traps: never `exit` in an activation entry (`codex-cli.nix:107`). The
   script is called as a program; it can exit itself.
4. **Skills and the plan template.**
   - **Check #1831 and #2291 first.** Read the intents and specs of #1831
     (reviewers delegating) and #2291 (Codex and agy handing off to each
     other). Confirm their risks are covered:
     - agent-mcp children get no agent-mcp server, because no role sets
       `allow_delegate`;
     - the depth limit applies;
     - `implement` refuses `main`, protected paths, a detached HEAD and a
       staged index.

     Write a short note for the PR. If a risk is not covered, stop and
     report.
   - `claude-code-skills/default.nix`:
     - `second-opinion` and `handoff` become `to = everyAgent`, with the
       comments updated to cite the check above;
     - add `agent-mcp-delegate` and `agent-mcp-review` with `src` from the
       package skills directory, `to = everyAgent`, merged in only when
       `dev.agentMcp` is set;
     - replace the assert (lines 84-88) with checks that
       `second-opinion/SKILL.md` contains `run_start` and `kind: review`,
       and that `handoff/SKILL.md` contains `run_start` and
       `kind: implement`.
   - `handoff/SKILL.md`: replace the `agent-run` section (around line 29)
     with this procedure:
     - `run_start`: `backend` from `coders:` (`codex`, or `claude` for
       Claude Code), `kind: implement`, `role: worker`, `cwd` = the task's
       linked worktree on its branch, `prompt` = the step text and the plan
       path;
     - then `run_status` until it finishes, and `run_result`;
     - report `status`, `reason` and `changed_files`;
     - on `backend_unverified`: run `agent-mcp doctor --probe --backend <x>`
       once and retry;
     - agy is valid only when `agyTarget` is on.

     Keep the hard rules. Keep the herdr-team section (lines 49-72), and
     state that it applies only inside herdr.
   - `second-opinion/SKILL.md`:
     - a contract-bound review is `run_start` with `kind: review`,
       `role: reviewer` and **no** `review_target`. The prompt holds the
       contract verbatim, the plan path, the exact scope and "do not
       modify anything";
     - a plan review is `kind: ask`;
     - `review_target` is only for a quick look outside the contract;
     - the other provider: Codex, or Claude Code when Codex leads. agy only
       when `agyTarget` is on;
     - keep the herdr-team path. Keep `agy-review` and `codex -p review` in
       a short "agy target on / no agent-mcp" fallback section.
   - `artifact-workflow/SKILL.md:125`: the `coders:` comment lists
     `coder | claude | codex | agy`, with one line saying that `claude` is
     Claude Code through agent-mcp, and `agy` only when `agyTarget` is on.

   → Verify: build (the assert); the skill text is client-neutral.
5. **Policy text and update flows.**
   - **Routing placeholder.** `modules/programs/claude-code-managed-claude.md`
     gets `@agent_routing@`. It is filled from one Nix value with two texts,
     chosen by `team.agyTarget`, in **both** renderers:
     `claude-code-managed.nix` (around line 1166) and
     `home/development/agent-rules.nix` (line 16, which today replaces only
     `@team_table@`).
     - **Off:** large mechanical edits go to the manager's worker or Codex;
       small tricky logic goes to Codex; plan review is Codex (Claude Code
       when Codex leads); diff review is whichever of Claude Code and Codex
       didn't implement.
     - **On:** today's text.
   - **Same file, lines 32, 50-55, 69, 81 and 93-95:** the skills replace
     the wrapper names.
   - `home/development/agent-rules/codex-standards.md:36` and
     `agy-standards.md:8`: name the skills.
   - `claude-code-commands/default.nix:24-29`:
     - `agent-run` becomes the `handoff` skill;
     - the parallel recipe uses
       `git worktree add -b <task-branch>-s<n> ../<repo>-<issue>-s<n> HEAD`;
     - the note about `agent-run` refusing a dirty worktree becomes
       agent-mcp's refusals.
   - `AGENTS.md:64, 90-116`, `docs/applications/herdr.md:177` and
     `docs/architecture/agent-delegation.md`: update the wording.
   - `.claude/commands/update-claude-code.md` and
     `update-antigravity.md:117`: after the switch, run
     `agent-mcp doctor --probe --backend <x>`. Automatic bumps rely on the
     skills' retry.

   → Verify:
   - build;
   - for the rendered `/etc/claude-code/CLAUDE.md` and both rendered
     AGENTS.md files (Codex and agy), `grep -c @agent_routing@` is 0, and
     each is under 32 KiB (`wc -c`);
   - repeat with `agyTarget = true` temporarily, confirm the "on" text
     appears in all three, then revert.
6. **Switch and verify. Manager on p620, with the owner.**
   - Run `just validate` and `just test-host p620`. Note the current
     generation with `nixos-rebuild list-generations`.
   - Announce on the agent bus.
   - The owner runs:

     ```sh
     sudo nixos-rebuild switch --flake ~/.config/nixos-3316#p620
     ```

     (`quick-deploy` requires `main`.)
   - Run `agent-mcp doctor --probe --backend codex` and `--backend claude`.
     Both must clear: one model turn each, plus the Codex guard probe.
   - The first Claude worker run asks for the one-time `bypassPermissions`
     acceptance. The owner does it once, as `owner_action` reports.
   - Check:
     - `claude mcp list`, `codex mcp list` and agy's MCP list each show
       agent-mcp, and agy's effective entry has the eager tools;
     - `~/.codex/config.toml` has the table once, and still once after a
       second activation.
   - **End to end**, outside herdr (`HERDR_ENV` unset), in a scratch
     repository under `$TMPDIR`. Each case uses a linked worktree on a
     feature branch.
     - `handoff`, Claude Code → Codex: implement, a non-empty diff, nothing
       staged, HEAD unmoved;
     - `handoff`, Codex → Claude Code: the same;
     - `second-opinion` from Claude Code: a Codex contract review of a
       diff, with the reply in the contract's shape;
     - the parallel recipe from step 5 for two steps;
     - from an agy session, agent-mcp hands an ask to Codex;
     - implement in `~/.config/nixos` is refused with `protected_path`.

   → Record a pass/fail table for the PR.

   Rollback here: `sudo nixos-rebuild switch --rollback`.

   Traps: p510 is never built or deployed without the owner's OK.
7. **Retire `agent-run`.** Only after step 6 passes.
   - Before deleting, list callers:

     ```sh
     git grep -nw agent-run -- ':!intent' ':!spec' ':!plan' | grep -v 'agent-run\.nix'
     ```

     Only `agent-run.sh`, its test and historical prose may remain.
   - `home/development/agent-run.nix:104-112`: remove the `agent-run`
     package; keep `herdr-run`, `herdr-team` and `agy-review`.
   - Delete `agent-run.sh` and `agent-run.test.sh`.
   - Open the follow-up issue: remove `codex-implement` and
     `agy-implement`, and let agent-mcp pass `AGY_WORKTREE` with the agy
     registration and probe checks (A5). Cite it in the PR.

   → Verify: build, and the grep above shows no caller.

## Tests

- `nix flake check --no-build`, and the two system builds after every
  step.
- The config validation (step 2), the p510 absence check (step 2), the
  Codex activation test (step 3), the skills assert (step 4) and the
  rendered routing checks (step 5).
- Step 6 on p620.
- CI on the PR.

## Rollback

- Before merge: `sudo nixos-rebuild switch --rollback` on p620.
- After merge: revert and deploy. Reverting step 7 alone restores
  `agent-run`.
- Registrations left behind after a revert:
  - Claude: add `agent-mcp` to `retiredMcpServers`, or run
    `claude mcp remove agent-mcp`;
  - Codex: delete the `[mcp_servers.agent_mcp]` table from
    `~/.codex/config.toml`;
  - agy: delete the `agent-mcp` entry from `~/.gemini/config/mcp_config.json`.

## Deviations

- **Worker permissions are options (owner request, 2026-12-01).** The
  hard-coded unrestricted worker settings (A4) become two Home Manager
  options, so each user picks their own level. They are declared next to
  `agentMcp` in `Users/common/features.nix` and read by
  `home/development/agent-mcp.nix` in step 2:
  - `features.development.agentMcpClaudeWorker`: enum `acceptEdits` |
    `bypassPermissions`, default `acceptEdits`. This becomes
    `roles.worker.claude.permission_mode`.
  - `features.development.agentMcpCodexWorker`: enum `workspace-write` |
    `danger-full-access`, default `workspace-write`. This becomes
    `roles.worker.codex.sandbox`.

  The defaults are agent-mcp's safe ones. `Users/olafkfreund/profile.nix`
  sets `bypassPermissions` and `danger-full-access`, the owner's #2812
  decision. Step 2's `jq` check covers both values. Step 2 also builds once
  with the defaults to confirm that config validates.
- **Step 2, Codex guard probe.** "Approved decisions" gave a `grep -qF`
  command but also said to copy `codex-implement`'s exact test, and the two
  differ. The probe uses that test: `yq` counts `PreToolUse` hooks whose
  command is the guard. A `grep` would also pass for a guard registered
  under another event. `sh` and `yq` are store paths. A rejected config
  fails the build with agent-mcp's generic "overlay file is invalid"
  message, which doesn't name the bad key.
- **Step 3, Codex registration script.** The script does three things the
  plan didn't spell out:
  - It also runs `codex mcp get agent_mcp` after `codex mcp list`, so a
    table written another way (a quoted header or an inline table) gets a
    warning and is left alone rather than defined twice.
  - It resolves a symlinked `config.toml` first, so `mv` keeps the link.
  - It sets `CODEX_HOME` to the config's directory, so Codex reads that
    same file.

  The test covers 11 cases: the plan's 6 plus a missing trailing newline,
  a table without `tool_timeout_sec`, the other spelling, a fresh dry run
  and the symlink. Neither CI nor `just` runs it, which matches
  `agent-run.test.sh`.
- **Step 4, skills.**
  - `handoff` also probes and retries once on `guard_unprobed`, which the
    same `doctor --probe` clears.
  - Both skills keep a fallback for hosts without agent-mcp (p510):
    `codex-implement exec` in `handoff` and `codex -p review exec` in
    `second-opinion`.
  - `second-opinion` drops three sections: the bare `codex review`
    commands and their two flag traps (`review_target` replaces them), the
    legacy sandboxed-wrapper section, and the notes on running headless
    reviews in parallel.
  - Plan reviews pass `role: reviewer`, because `ask` otherwise defaults
    to `explorer`.
  - Inside herdr, only Codex and agy steps and Codex reviews use
    `herdr-team`; a Claude Code step always uses `run_start`.

  The #1831 and #2291 check found their risks covered: no agent-mcp server
  in children, the depth limit, and the `implement` refusals.

  Remaining risk: an unrestricted worker (#2812) can still run `codex` or
  `claude` from its shell, as it can today. Only instructions stop it: the
  role contract, and a new line in `handoff` saying a subagent never uses
  the skill.
- **Step 5, policy text, plus a configuration doc (owner request,
  2026-12-01).**
  - New `docs/tooling/agent-mcp.md` covers:
    - every option and how it maps to agent-mcp's config;
    - where each client registration comes from;
    - how to change and apply a setting;
    - the first run after a switch;
    - why agy is off;
    - troubleshooting.

    It is linked from `AGENTS.md` and `docs/architecture/agent-delegation.md`
    and added to the `mkdocs.yml` nav. `mkdocs.yml` wasn't in `files:`.
  - `@agent_routing@` also names the plan and diff reviewers, so the
    reviewer bullets say "the plan reviewer" and "the diff reviewer" and
    the text has one source (`routing` in `agent-team.nix`).
  - Lines 93-95 already named the skills and are unchanged.
  - In `AGENTS.md`, the Codex and agy implementer bullets merge into one
    about `handoff`. A note says agent-mcp reviews are read-only and worker
    permissions are options, so the #2812 "every launch path" text stays
    true.
  - The parallel recipe also deletes each step branch, so a rerun works.
  - In `update-antigravity.md`, the agy `doctor --probe` applies only with
    `agyTarget` on.
  - The first-run instruction for `bypassPermissions` is confirmed in
    step 6.
- **Diff review fixes (Codex, 2026-12-01).** All six findings confirmed and fixed:
  - `codex-cli.nix`: `codex-implement` also unsets `NIX_CONFIG`, so the p510
    fallback in `handoff` cannot pass the GitHub token. The file is outside `files:`.
  - `codex-agent-mcp.sh`: the appended file is checked with
    `codex mcp get agent_mcp` in a scratch `CODEX_HOME` before it replaces
    the original. An inline `mcp_servers = {...}` is left unchanged with a
    warning. New test case.
  - `handoff`: agy is not an implementer until #3331. The `codex-implement`
    fallback is for `coders: codex` only; it never stands in for another backend.
  - `second-opinion`: `git status --porcelain` before and after the agent-mcp
    review path as well.
  - `mkdocs-full.yml` gets the `agent-mcp` page as well. The file is outside `files:`.
- **Step 7 implemented by the manager.** The worker did not pick it up.
- **agy needs an MCP allow rule (owner test, 2026-12-01).** In the owner's agy
  1.5.20 session, `run_start` reported "not enabled for server agent-mcp", although
  the other tools worked. The e2e test passed because it gave agy
  `mcp(agent-mcp/*)`. `antigravity-config.nix` adds that rule to the allow list
  it merges, gated on `agentMcp`.
