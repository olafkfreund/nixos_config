---
status: approved
issue: 3316
author: olafkfreund
---

# Intent: Switch handoff, second-opinion and the team policy to agent-mcp

## Problem

- Claude Code drives Codex and agy through shell wrappers. These are
  `agent-run` (`home/development/agent-run.nix`), `codex-implement`,
  `agy-implement`, `herdr-run` and `herdr-team`. The `handoff` and
  `second-opinion` skills and the managed CLAUDE.md's team policy are
  built on them.
- It works one way only. A session led from Codex or agy cannot hand work
  to Claude Code, or to each other, in the same way.
- Each wrapper covers part of each agent's features, with its own safety
  checks. Steering, follow-ups, resume, cancel and per-role models are
  missing or differ between them.
- agent-mcp (olafkfreund/agent-mcp, merged in PR #2) now does this as one
  local MCP server for all three agents. Nothing on these machines uses it
  yet.
- Google's Antigravity terms say using third-party tools to access the
  service is a breach that can lead to account suspension. Google staff
  have said that wrapping `agy -p` for other agents is not permitted. The
  current `agy-implement` and second-opinion reviews already do exactly
  that, so the risk exists today, with or without agent-mcp.

## Proposed outcome

- agent-mcp is built from its flake (pinned to a commit; there is no npm
  release) and registered for Claude Code, Codex and agy by Home Manager.
  `agent-mcp install` never writes here.
- agent-mcp's config is generated from `modules/programs/agent-team.nix`
  (the role/model table), with the guards, the protected path
  `~/.config/nixos` and herdr. A single source drives both the team policy
  and agent-mcp.
- The `handoff` and `second-opinion` skills, the team policy text and the
  commands that use `agent-run` call agent-mcp's tools and skills
  (`agent-mcp-delegate`, `agent-mcp-review`), from all three agents.
- `agent-run` is removed once the replacements are verified. The
  `*-implement` wrappers follow when nothing calls them.
- Whether agy remains a team member follows the owner's decision below. If
  it stays, that is a recorded owner choice, not a default.

## Affected users and systems

- Home Manager modules: `home/development/{agent-run,codex-cli,antigravity-config,herdr,agent-sandbox-pkgs,default}.nix`,
  `home/development/claude-code-skills/` (handoff, second-opinion),
  `home/development/claude-code-commands/`.
- `modules/programs/agent-team.nix` and `modules/programs/claude-code-managed.nix`,
  plus the generated AGENTS.md for Codex and agy.
- Hosts that run the agents: p620 and razer. p510 gets rule text only and
  needs the owner's OK before any build or deploy.

## Constraints

- Subscription logins only, never API keys. agent-mcp strips API-key
  variables and forces Codex's ChatGPT login.
- The current wrappers keep working until the switch is verified end to
  end, so rolling back is one revert.
- Agents started by agent-mcp follow the same rules as today: they never
  stage, commit, push or deploy, and never work on `main` or in
  `~/.config/nixos`. agent-mcp enforces the worktree, branch, path and
  staging rules itself. #3312 (coder-guard doesn't block `git add`) still
  needs fixing for the existing wrappers.
- agent-mcp's config and MCP registrations hold no secrets and no account
  data.
- Codex caps AGENTS.md at 32 KiB.

## Open questions

1. **agy and Google's terms.** Choose one:
   - keep agy as a team member (implementer and reviewer) and accept the
     risk;
   - keep agy for reviews only;
   - drop agy from the team until Google answers in writing. Codex then
     takes all reviews.

   This decides the team policy table and the default reviewers.
2. **herdr-team.** agent-mcp's herdr stdio probe fails on this machine,
   so it spawns children directly. Keep `herdr-team` for visible
   multi-provider teams, or route everything through agent-mcp?
3. **Skill or tool names.** Should the managed CLAUDE.md name agent-mcp's
   tools, or only the skills, which keeps the text shorter and
   provider-neutral?
