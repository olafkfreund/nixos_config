---
status: approved
issue: 3682
author: olafkfreund
---

# Intent: humanizer skill for Claude, Codex and agy on all hosts

## Problem

The owner wants the humanizer skill (blader/humanizer, MIT, v5.0.0) available in
every coding agent on every host. It rewrites English prose that reads as
AI-written, using 26 patterns. It is a single prompt-only `SKILL.md` with no code
and no network access. No host has it today.

## Proposed outcome

- **O1.** On p620, razer and p510, `~/.claude/skills/humanizer/SKILL.md` and
  `~/.agents/skills/humanizer/SKILL.md` come from a pinned Nix store copy of the
  upstream skill.
- **O2.** Claude Code lists `humanizer` as an available skill. Codex and agy can
  load it from `~/.agents/skills`.
- **O3.** Upstream changes reach the hosts only through a bump in this repo, never
  through a runtime install (`npx skills`, plugin marketplace).

## Affected users and systems

- Hosts: p620, razer, p510. p510 is built and deployed only with the owner's OK.
- `home/development/claude-code-skills/default.nix`, the same pattern as
  obsidian-skills (#3425).

## Constraints

- Explicit imports only, and no runtime installer.
- It must not clash with the existing `humanize:*` plugin skills, which are a
  different plugin.
- Skill files are synced by Syncthing under `~/.claude`. Use the existing
  skills module, which already handles that.

## Open questions

None.
