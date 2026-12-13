---
status: approved
issue: 3682
spec: spec/2026-12-13-3682-humanizer-skill.md
tiers:
  1: "light — one file, about 15 lines, the existing obsidian-skills pattern; checked by the home builds"
reviewers:
  - codex (diff)   # diff review: a provider other than the implementer (Claude); no plan review, every step is light
files:
  - home/development/claude-code-skills/default.nix
  - plan/2026-12-13-3682-humanizer-skill.md
dependencies:
  - home/development/claude-code-skills/default.nix   # adds a pinned fetchFromGitHub of blader/humanizer
---

# Plan: humanizer skill for Claude, Codex and agy on all hosts

These are the approved decisions:

- Pin blader/humanizer at `a7d8ee075f06e624024beac0d4485b179a5e16ab` (v5.0.0, MIT), hash
  `sha256-68wIor6AOHc5s49HX4872VFlnTpNkgplGIlDMzSQqjg=`.
- Link only `SKILL.md`, `LICENSE` and `agents/openai.yaml` into a skill tree.
- Install it to `everyAgent`, which is `~/.claude/skills` and `~/.agents/skills`, on every host that loads the skills
  module: p620, razer and p510.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the skill is in `~/.claude/skills/humanizer` and `~/.agents/skills/humanizer` from a pinned store copy on all hosts | the p620 and p510 home generations contain both `SKILL.md` links into the pinned source | pre-merge |
| O2 Claude lists `humanizer`; Codex and agy can load it | after deploy a Claude session on p620 lists `humanizer`; `~/.agents/skills/humanizer/SKILL.md` exists on p620, razer and p510 | post-merge |
| O3 updates only through a bump in this repo | `rev` and `hash` are pinned in `default.nix`; no `npx skills` and no marketplace entry anywhere in the repo | pre-merge |

## Steps

1. `home/development/claude-code-skills/default.nix:51-61`: add `humanizerSrc` (pinned `fetchFromGitHub`) and
   `humanizerTree` (`runCommand` linking `SKILL.md`, `LICENSE`, `agents/openai.yaml`) after `obsidianSkills`, and the
   entry `humanizer = { src = humanizerTree; to = everyAgent; };` in the skill set → verify by building p620's and
   p510's home generations and checking the two `SKILL.md` paths
   Deps: none
   Traps:
   - Building p510's home generation on p620 is only a build, not a deploy. It still needs a bus announcement because
     of the guard.
   - The `runCommand` must fail if any of the three files is missing (`test -e`), like `graphifySkill` does.
   Skills: none

## Post-merge

1. Deploy p620 and razer (`just quick-deploy p620`, `just deploy-via-p620 razer`). Deploy p510 only with the owner's
   OK.
2. Check O2 on each host as it is deployed, and tick it on the issue.

## Tests

- `just check-syntax` → clean.
- The p620 home generation build → `.claude/skills/humanizer/SKILL.md` and `.agents/skills/humanizer/SKILL.md` exist.

## Rollback

Revert the commit and deploy. The skill folders are removed with the generation.

## Deviations

None yet.

## Evidence

- 1: `readlink -f p620-hm/home-files/.claude/skills/humanizer/SKILL.md` → /nix/store/bgp0f4902x7b7rai6bxdz4ry60qi2ca8-source/SKILL.md
- 1: `readlink -f p510-hm/home-files/.agents/skills/humanizer/SKILL.md` → /nix/store/bgp0f4902x7b7rai6bxdz4ry60qi2ca8-source/SKILL.md
- 1: `bash -ec 'test -e /nonexistent; echo reached'` → exit 1, nothing printed (per-line tests fail the build)
- O1: `readlink -f p620-hm/home-files/.agents/skills/humanizer/SKILL.md` → /nix/store/bgp0f4902x7b7rai6bxdz4ry60qi2ca8-source/SKILL.md
- O1: `readlink -f p510-hm/home-files/.claude/skills/humanizer/SKILL.md` → /nix/store/bgp0f4902x7b7rai6bxdz4ry60qi2ca8-source/SKILL.md
- O3: `rg -n 'humanizer|npx skills' --type nix .` → only default.nix (pinned fetchFromGitHub); no runtime installer

## Review triage

- codex-diff r1: 1 findings
- codex-diff r1 F1 an && chain of tests does not fail the build under set -e => fixed (home/development/claude-code-skills/default.nix)
