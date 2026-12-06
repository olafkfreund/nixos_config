---
status: approved
issue: 3454
author: olafkfreund
---

# Intent: read-only flake queries for agents, taken from nix-agent

## Problem

Agents working in this repository keep asking two questions about the flake:

- **Which file sets this option?** The config spreads over `modules/`, `home/`, `hosts/`, `Users/` and the nixarchy
  input, so the answer takes several greps. Those miss values that come from `mkDefault`, imports or the input.
- **What does this option resolve to on host X?** Each answer is one `nix eval` per attribute per host, with long
  attribute paths. Home Manager options need the `home-manager.users.olafkfreund.` prefix, which agents often get wrong
  on the first try.

Build failures cost tokens too: a failed `nix build` prints the whole log, where only the failing derivation and its
last lines matter (#3361).

[JEFF7712/nix-agent](https://github.com/JEFF7712/nix-agent) (MIT, Python MCP server, pinned for this review at
`f30923a`) solves these with read-only tools:

- `locate_option`: the files that declare an option and the files that define it, with their values;
- `eval_config`: several attributes in one call, with the Home Manager retry and size limits;
- `build`: trims the log to the failed derivation and its tail.

It also ships `switch` and `generations rollback`. On our hosts they would run through NOPASSWD sudo, and as MCP calls
they never pass the bus guard. They would also skip the Justfile branch check, `deploy-via-p620` for razer and the p510
ask-first rule.

## Proposed outcome

Claude Code, Codex and agy can ask, for p620, razer or p510:

- **which files declare and define an option**;
- **what one or several options evaluate to.**

Each answer comes in one call, as short structured output, and nothing is built or activated. A failed build can also
be summarised to its failing derivation and log tail.

No agent gains a way to switch, roll back or activate a host. Deploys keep going through the Justfile recipes and the
bus guard.

## Affected users and systems

- Agents on p620 and razer: Claude Code, Codex, agy and agent-mcp workers. p510 only as a host whose config is
  evaluated, never one the tool deploys.
- The agent setup in `home/development/` (MCP registration, skills) and its docs in `docs/ai/` and `docs/tooling/`.
- The owner: fewer and shorter tool calls when asking agents about the config.

## Constraints

- **Read-only:** no activation, switch, rollback, `nixos-rebuild` or sudo path of any kind.
- **Third-party code:** pinned to a reviewed commit, keeping the MIT licence notice if code is copied. No API keys
  (#1831).
- Evaluation of p510's config is allowed; building or deploying p510 is not.
- The repository's rules apply: user units and modules follow `AGENTS.md`, and nothing reads decrypted secrets
  (`eval_config` must not print agenix secret values).

## Open questions

1. **How do we take the parts?**
   - **A.** Run upstream nix-agent as a pinned flake input, register it in each agent, and deny its `switch` and
     `generations` tools per agent. This is the least code, but the activation code stays installed and one wrong
     deny list exposes it.
   - **B.** Copy only the read-only modules (`locate`, `eval`, the host and target resolution, the log parser) into
     our own small MCP server or package, with the MIT notice. No activation code exists to expose, but we maintain
     the copy.
   - **C.** Write our own small `nix-query` command, plus a skill, for the two questions, using upstream as reference
     only. This is the least moving parts and works for every agent through the shell, but it has no MCP schema.

   My recommendation is **B or C**: the safety property is that no activation code is present at all, not that it is
   denied.
2. **Is the build-log trimming in scope,** or only the two query tools?
3. **All three agents,** or Claude Code first and then a token comparison before rolling out to Codex and agy?
