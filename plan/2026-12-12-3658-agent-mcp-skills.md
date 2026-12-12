---
status: draft
issue: 3658
spec: spec/2026-12-12-3658-agent-mcp-skills.md
tiers:
  1: "heavy — dependency bump plus a patch to a deployed package; the build is the check"
  2: "light — two config lines in one file; the HM build runs agent-mcp's config check"
  3: "light — documentation in three skill files, about 15 lines; markdownlint plus the diff review"
reviewers:
  - "codex (plan) — agent-team plan review, since step 1 is heavy"
  - "codex (diff) — agent-team diff review, a provider other than Claude, which implements every step"
files:
  - flake.lock
  - pkgs/agent-mcp/herdr-observation.patch
  - home/development/agent-mcp.nix
  - home/development/claude-code-skills/artifact-workflow/SKILL.md
  - home/development/claude-code-skills/handoff/SKILL.md
  - home/development/claude-code-skills/second-opinion/SKILL.md
  - plan/2026-12-12-3658-agent-mcp-skills.md
dependencies:
  - flake.lock
---

# Plan: skills for delegated agent-mcp runs

agent-mcp 14f33e9 (olafkfreund/agent-mcp#111) adds `skills` to `run_start` and `run_batch`: up to 8 skill names,
resolved from trusted folders, allowed per role by `roles.<role>.skills` (names or exactly `["*"]`). This plan
bumps it, refreshes the herdr patch, lets worker and reviewer runs take any trusted skill, and teaches the plan
template, handoff and second-opinion to pass a step's `Skills:` line on standard and heavy runs only. No role gets
`allow_delegate` (#1831, #2291), so agent-mcp#110's O3 stays out of scope. `skills.folders` stays unset: the
default folders are the ones Home Manager fills.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 p620 and razer run the skills build, and worker and reviewer runs accept skills | `cmd: agent-mcp run --dry-run --kind ask --backend codex --role reviewer --skill nixos-standards && ssh -o BatchMode=yes razer bash -lc 'agent-mcp run --dry-run --kind ask --backend codex --role reviewer --skill nixos-standards'` | post-merge |
| O2 an agy session on p620 can start a run that names a skill | an agy session calls run_start with skills nixos-standards and the run is admitted | post-merge |
| O3 a plan step's Skills line reaches run_start on standard runs | one handoff on p620 whose step names a skill returns it in the result skills | post-merge |

## Steps

1. `flake.lock` and `pkgs/agent-mcp/herdr-observation.patch`: run `nix flake update agent-mcp` (to 14f33e9). In
   the patch's `src/server.ts` hunk that changes `manager.start` (header `@@ -515,7 +516,9 @@`), change the
   context line `tool("run_start", "Start a subagent run; waits up to wait_s for its result.", startInput,` to
   `tool("run_start", "Start a subagent run.", startInput,` and set the header to the new line numbers, found with
   `git apply --check` against the new source.
   → verify: `git apply --check` of the patch against the 14f33e9 source passes, and the p620 HM `agent-mcp`
   package builds.
   Deps: none.
   Traps: the herdr patch is applied in `overlays/default.nix`; leave the patch's other hunks unchanged.
2. `home/development/agent-mcp.nix`, inside `roles = lib.recursiveUpdate roles { ... }`: add
   `skills = [ "*" ];` to the existing `worker` attrset and a new `reviewer.skills = [ "*" ];`, with one comment
   line naming agent-mcp #110.
   → verify: the p620 HM generation builds (its `configFile` runs `agent-mcp runs list` on the config, so a key
   the package rejects fails the build).
   Deps: 1 (the old build rejects `skills`).
   Traps: never `explorer` (light tier ignored skills); never `allow_delegate`.
3. Skill texts:
   - `home/development/claude-code-skills/artifact-workflow/SKILL.md` plan template, after the
     `Traps:` line (about line 231): `Skills: <skill names a worker or reviewer needs, or "none">`.
   - `home/development/claude-code-skills/handoff/SKILL.md` "Run it", after the `prompt` bullet (about line 60):
     a bullet passing the step's `Skills:` names as `skills` (at most 8, names only) when the run's tier is
     standard or heavy, and leaving them out on a light run, because light models ignored them in testing.
   - `home/development/claude-code-skills/second-opinion/SKILL.md` "Run it (agent-mcp)", after the quick-look
     bullet (about line 88): optionally `skills`, the same names when the review needs them, never on a light model.
   → verify: `markdownlint-cli2` on the three files → 0 errors.
   Deps: none.
   Traps: never start a line with `#<number>`; 120-column lines.

## Post-merge

1. Announce on the bus, deploy p620 and razer.
2. Run the Done-when checks and tick them on the issue with `--post-merge` and `--tick 3658`.

## Tests

The p620 HM build (patch applies, config accepted), markdownlint on the skill files, and the Codex reviews.

## Rollback

Revert the merge commit; the old lock, patch and config come back together.

## Deviations

None yet.

## Evidence

## Review triage
