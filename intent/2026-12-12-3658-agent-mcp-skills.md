---
status: approved
issue: 3658
author: olafkfreund
---

# Intent: skills for delegated agent-mcp runs

## Problem

agent-mcp 14f33e9 (olafkfreund/agent-mcp#111, issue #110 there) lets `run_start` and `run_batch` take `skills`,
which agent-mcp resolves from trusted skill folders and gives to the child run. nixos_config still pins the
earlier build, its herdr patch no longer applies to the new `src/server.ts`, no role allows any skill, and the
handoff and second-opinion skills and the plan template have no way to say which skills a step needs. A delegated
worker therefore starts without the repository's own skills (for example `nixos-standards`), even when the plan
says it needs them.

## Proposed outcome

- **O1.** p620 and razer run the agent-mcp build with skills, and worker and reviewer runs accept `skills`.
- **O2.** An agy session on p620 can start an agent-mcp run that names a skill.
- **O3.** A plan step can carry a `Skills:` line, and the handoff and second-opinion skills pass it as
  `run_start` `skills` for standard-tier models or above; one handoff on p620 shows the skill in its result.

## Affected users and systems

`flake.lock`, `pkgs/agent-mcp/herdr-observation.patch`, `home/development/agent-mcp.nix`, and the handoff,
second-opinion and artifact-workflow skills under `home/development/claude-code-skills/`; deployed to p620 and
razer. p510 is not touched.

## Constraints

No role gets `allow_delegate`: children still get no agent-mcp server (#1831, #2291), so agent-mcp#110's O3
(a delegating Claude worker passes a skill on) is out of scope here. Light-tier runs get no skills: in the
agent-mcp tests, Codex `gpt-6-luna` at low effort ignored them. Skills are names only, never skill text.

## Open questions

None.
