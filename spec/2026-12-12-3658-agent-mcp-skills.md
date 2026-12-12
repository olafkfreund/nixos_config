---
status: approved
issue: 3658
intent: intent/2026-12-12-3658-agent-mcp-skills.md
---

# Spec: skills for delegated agent-mcp runs

## Design

- `flake.lock`: `nix flake update agent-mcp` to 14f33e9.
- `pkgs/agent-mcp/herdr-observation.patch`: the `src/server.ts` hunk's context line becomes
  `tool("run_start", "Start a subagent run.", startInput,`, with the hunk header moved to the new line numbers.
  The patch's change itself (passing `origin` to `manager.start`) stays.
- `home/development/agent-mcp.nix`: inside the existing `recursiveUpdate`, `worker.skills = [ "*" ]` and
  `reviewer.skills = [ "*" ]`. The default trusted folders (`~/.agents/skills`, then Claude's, Codex's and agy's
  skill folders) are the folders Home Manager already fills from `claude-code-skills/default.nix`, so
  `skills.folders` stays unset. The build already runs `agent-mcp runs list` against the config, so a key the
  package rejects fails the build.
- `artifact-workflow/SKILL.md` plan template: an optional step line `Skills: <names, or "none">` after `Traps:`.
- `handoff/SKILL.md` "Run it": a bullet that passes the step's `Skills:` names as `skills` (at most 8) when the
  run's tier is standard or heavy, and leaves them out on a light run.
- `second-opinion/SKILL.md` "Run it (agent-mcp)": an optional `skills` bullet for the same names when the review
  needs them, never on a light model.

## Alternatives rejected

- Name each skill in the config instead of `["*"]`: every new skill would need a config change, and the trusted
  folders hold only skills Home Manager installs.
- `allow_delegate` on the worker, so agent-mcp#110's O3 can run here: it reopens the #1831 and #2291 risk that
  the current config closes on purpose.
- Skills on explorers: explorers run the light tier, which ignored skills in testing.

## Risks

A stale patch fails the agent-mcp build on both hosts; the build check catches it before deploy. A skill that
does not exist is refused at admission (`skill_unknown`), which the handoff reports like any refusal.

## Verification

- O1: the p620 HM build (which runs the config check) passes pre-merge; post-merge,
  `agent-mcp run --dry-run --kind ask --backend codex --role reviewer --skill nixos-standards` exits 0 on p620
  and razer.
- O2: post-merge, an agy session on p620 calls `run_start` with `skills: ["nixos-standards"]` and the run is
  admitted.
- O3: the three skill texts name the `Skills:` line and the tier rule (markdownlint, diff review); post-merge, one
  handoff whose step names a skill returns that skill in the result's `skills`.
