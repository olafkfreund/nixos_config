---
status: approved
issue: 3316
intent: intent/2026-11-30-3316-agent-mcp-switch.md
---

# Spec: Switch handoff, second-opinion and the team policy to agent-mcp

## Answers to the intent's open questions (proposed)

1. **agy and Google's terms.**
   - agy stops being a *target*: nothing here starts `agy` for another agent
     by default. The team policy routes implementation and reviews to Claude
     Code and Codex only.
   - agy stays a *caller*. An agy session the owner starts can use
     agent-mcp to hand work to Claude Code or Codex. That is agy using an MCP
     server, not a third-party tool accessing agy.
   - One option, `agentTeam.agyTarget.enable` (default `false`), turns agy
     back on as a target everywhere: in agent-mcp's config, the routing text
     and the default reviewers. Flipping it back after Google answers is a
     one-line change.
2. **herdr-team** stays for visible teams inside herdr and is out of scope.
   agent-mcp's herdr probe fails on this machine, so agent-mcp runs with
   `herdr.enabled = false` and spawns children directly.
3. **Team policy text** names the skills (`handoff`, `second-opinion`), not
   agent-mcp's tools. The skills name the tools.

## Design

### Package

- A new flake input `agent-mcp` (`github:olafkfreund/agent-mcp`), pinned by
  `flake.lock` and exposed through the overlay as `pkgs.agent-mcp`, the way
  `herdr` comes in (`flake.nix:343-344`).
- The package ships `bin/agent-mcp` and the skills at
  `lib/node_modules/@olafkfreund/agent-mcp/skills/`.

### Home Manager module: `home/development/agent-mcp.nix`

The module is imported from `home/development/default.nix`, under the same
`features.development` gate as `agent-run.nix`. It does three things.

**1. Installs `pkgs.agent-mcp`.**

**2. Writes `~/.config/agent-mcp/config.json`, generated from
`modules/programs/agent-team.nix`.**

- `roles.<role>.<backend>` gets `{model, effort}` from the role map: Claude
  Code as `claude`, Codex as `codex`, agy as `agy`.
- `backends.agy.enabled = cfg.agyTarget.enable`.
- `policy.protected_paths = [ "~/.config/nixos" ]` (`protected_branches`
  keeps its default of `main` and `master`).
- `policy.required_guards`: the three installed guards,
  `/etc/claude-code/hooks/coder-guard`, `/etc/codex/hooks/coder-guard` and
  `/etc/antigravity/hooks/coder-guard`. The plan checks the Codex path
  against `claude-code-managed.nix`.
- `policy.coder_markers`: `CODEX_CODER=1` and `AGY_CODER=1`.
- `herdr.enabled = false`.
- The file is validated at build time with `agent-mcp`'s JSON Schema.

**3. Registers agent-mcp with each client by the command name
`agent-mcp serve`, never a store path.** `~/.claude` and `~/.gemini` are
synced between hosts by Syncthing, so a store path would break on the other
host.

- **Claude Code:** one more declared server in
  `home/development/claude-code-mcp.nix`, using its additive user-scope
  reconcile into `~/.claude.json`.
- **Codex:** an activation step like the existing `nixd` one
  (`codex-cli.nix:109-114`). If `codex mcp get agent_mcp` fails, it runs
  `codex mcp add agent_mcp -- agent-mcp serve`, then sets
  `tool_timeout_sec = 60`. If `codex mcp add` cannot set the timeout, the
  plan uses the append-only table that `agent-mcp install codex` writes.
- **agy:** one entry in `sharedMcpServers` (`antigravity-config.nix:72-101`)
  with `timeoutSeconds: 300` and the core tools marked `eager`. agy can then
  call Claude Code and Codex.

### Skills

- `agent-mcp-delegate` and `agent-mcp-review` are installed from the package
  to `claude`, `agents` and `codex` (`claude-code-skills/default.nix:41-45`).
- **`handoff`:**
  - Rewritten to start the step with agent-mcp:
    - `run_start` with `kind: implement` and `role: worker` in the task's
      linked worktree, using the backend that `coders:` names;
    - then `run_status` / `run_result`;
    - the verdict replaces `agent-run`'s JSON line.
  - The herdr-team section stays.
  - It is installed to all three agents. This lifts the Claude-only limit
    from #2291. That limit existed because the agy and Codex wrappers were
    sessions the owner starts, while agent-mcp enforces the worktree,
    branch, path and staging rules for every caller. The plan re-reads
    #2291 to confirm nothing else depended on the limit.
- **`second-opinion`:**
  - Rewritten to run each review with `run_start` (`kind: review`,
    `role: reviewer`), with the plan path, `review_target` and the reviewer
    contract.
  - `agy-review` and `codex -p review` calls are kept only behind
    `agyTarget.enable`. With agy off, the "other provider" is Codex (or
    Claude Code when Codex leads).
  - The build-time assert (`default.nix:84-88`) is updated to check for
    `run_start` instead of `agy-review` and `-p review`.
- `reviewer-contract.md` is unchanged.

### Team policy

- `claude-code-managed-claude.md` (lines 32, 50-55, 69, 81, 93-95) and
  `agent-rules/{codex,agy}-standards.md` name the `handoff` and
  `second-opinion` skills instead of `codex-implement`, `agy-implement` and
  `agent-run`.
- Routing with `agyTarget.enable = false`:
  - large mechanical edits go to the manager's worker or Codex;
  - small tricky logic goes to Codex;
  - plan review goes to Codex (Claude Code when Codex leads);
  - diff review goes to whichever of Claude Code and Codex did not
    implement.
- With the option on, today's routing text is used.
- The role table (`agent-team.nix`) is unchanged; it still lists agy's
  models.
- `claude-code-commands/default.nix:26-28` and `AGENTS.md:64,90-116` are
  updated to match.

### Retire `agent-run`

- The last step removes `home/development/agent-run.nix`'s `agent-run` and
  its test, once the checks below pass.
- `herdr-run`, `herdr-team` and `agy-review` stay, because herdr-team and
  the agy option still use them.
- `codex-implement` and `agy-implement` stay; a follow-up issue removes
  them once nothing calls them.

## Alternatives rejected

- **`agent-mcp install` on each host.** It writes outside Nix, isn't
  reproducible, and fights Syncthing. agent-mcp itself refuses to write
  under `~/.config/nixos`.
- **The npm package.** It isn't published yet. The flake input pins an
  exact commit instead.
- **A `managed-mcp.json` for Claude Code.** That's a different mechanism
  from every other server here, and it would block the owner's own
  `claude mcp` changes.
- **Dropping agy entirely.** It would also lose agy as a caller, which the
  terms don't restrict, and losing the models list makes turning it back on
  harder.
- **Keeping `agent-run` alongside the skills.** Two paths for the same job,
  with different safety checks.

## Risks

- **Version gate after CLI updates.** Claude Code, Codex and agy update
  often (the `claude-code-update` automation). agent-mcp answers
  `backend_unverified` for an untested version until `agent-mcp doctor
  --probe` passes, which blocks `implement`; `review` and `ask` can use
  `allow_unverified`.
  - Mitigation: set `allow_unverified` for review and ask; add a
    `doctor --probe` step to the update flows
    (`.claude/commands/update-antigravity.md` and the Claude Code update
    automation); doctor shows what's missing.
- **Claude children load the owner's global setup.** They load the managed
  CLAUDE.md and hooks, as `claude -p` does today. The role contract reduces
  the effect but can't remove it.
- **AGENTS.md size.** Codex caps it at 32 KiB; the policy text must shrink,
  not grow. The plan checks the size.
- **The Codex MCP timeout.** If `tool_timeout_sec` isn't set, Codex's
  default timeout may cut off a held `run_start` (`wait_s` up to 50 s).
- **Hosts.** p620 and razer get the module. p510 gets rule text only;
  building or deploying p510 needs the owner's OK.

## Amendments (2026-12-01, from the Codex plan review)

- **A1. No GitHub token reaches a child.** agent-mcp passes every `NIX_*`
  variable to its children, including `NIX_CONFIG`. A login shell's
  `NIX_CONFIG` carries the GitHub access token, which
  `home/development/agent-env.sh:9` excludes on purpose. agent-mcp is fixed
  first, so children never get `NIX_CONFIG`, and the flake input pins a
  commit with that fix.
- **A2. p510 gets rule text only, enforced.** p510 imports
  `home/development/default.nix` with `features.development` on. The
  package, config, registrations and the two packaged skills sit behind a
  new `features.development.agentMcp` flag, set on p620 and razer only. An
  evaluation check proves they are absent on p510. The rewritten `handoff`
  and `second-opinion` text is rule text and still reaches p510.
- **A3. Contract-bound reviews carry the prompt.** With `review_target`
  set, Codex runs its native review and drops the prompt, and with it the
  reviewer contract and the plan path. `second-opinion` therefore omits
  `review_target`. It runs `kind: review` with the contract, the plan path
  and the exact diff scope (`git diff <base>...HEAD`, uncommitted or one
  commit) in the prompt. `review_target` stays for quick looks outside the
  contract.
- **A4. Launch permissions follow the owner's decision (#2812).** Agents
  that the manager starts run unrestricted. In agent-mcp's config:
  - `roles.worker.codex.sandbox = "danger-full-access"`;
  - `roles.worker.claude.permission_mode = "bypassPermissions"`, which
    needs your one-time acceptance;
  - reviewers and explorers stay read-only.

  Guards stay enforced:
  - the Codex guard's registration in `/etc/codex/requirements.toml` is
    checked by a `guard_probe` (the check `codex-implement` makes today);
  - the Claude guard goes in as a blocking `PreToolUse` hook.
- **A5. The switch is a plain attribute, and agy implementation is not
  restored by it.**
  - `agyTarget` is an attribute in `modules/programs/agent-team.nix`, the
    plain file every consumer already imports. It replaces the
    `agentTeam.agyTarget.enable` option named above.
  - Turning it on restores agy *reviews*.
  - agy *implementation* also needs agent-mcp to pass `AGY_WORKTREE` (the
    run's directory), which agy's guard adapter requires
    (`modules/programs/agy-guard-adapter.sh:76`), plus the registration
    and per-version probe checks `agy-implement` makes. That needs a
    follow-up issue.
- **A6. Smaller corrections.**
  - Skills go to `claude` and `agents` only, because Codex reads
    `~/.agents/skills`; a `codex` copy would be a duplicate.
  - The plan template's `coders:` gains `claude`, meaning Claude Code
    through agent-mcp. It is for plans that Codex or agy lead; `coder`
    remains Claude's local worker.
  - The parallel-steps recipe gives each step's worktree its own branch,
    because agent-mcp refuses a detached HEAD.
  - When a run is refused with `backend_unverified`, the skills run
    `agent-mcp doctor --probe --backend <x>` once and retry. That covers
    the automatic CLI bumps from `package-autoupdate.yml`, which no person
    follows up.

## Verification

- `nix flake check`, plus building the Home Manager configuration for p620
  and razer.
- A unit-style check that the generated `config.json` validates against
  agent-mcp's schema and contains no secrets.
- On p620 after the switch:
  - `agent-mcp doctor` returns 0 (agy shows "disabled in config");
  - each client lists agent-mcp's tools: `claude mcp list`,
    `codex mcp list`, agy's MCP list.
- End to end on p620, in a scratch repository under `$TMPDIR`:
  - `handoff` from Claude Code to Codex, and from Codex to Claude Code:
    implement in a linked worktree, a non-empty diff, nothing staged, HEAD
    unmoved;
  - `second-opinion` from Claude Code, giving a Codex review of a diff;
  - from an agy session, agent-mcp hands work to Codex;
  - a refusal: implement in `~/.config/nixos` is refused with
    `protected_path`.
- `grep -r agent-run` finds no callers outside history (intent, spec and
  plan folders) before `agent-run` is removed.
