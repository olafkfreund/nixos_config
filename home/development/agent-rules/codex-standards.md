# Codex global standards

> Agent OS User Standards
> Adapted from `~/.claude/CLAUDE.md` on 2026-09-16.
> Maintained copy: update this tracked file and rebuild to change Codex instructions.

## Purpose

This file directs Codex to use your personal Agent OS standards for all development work.
These global standards define your preferred way of building software across all projects.

---

## Global Standards

Agent-OS standards and workflow templates (read on demand, not auto-loaded):

- Standards: `~/.agent-os/standards/{tech-stack,code-style,best-practices}.md` —
  note the tech-stack defaults describe a Rails/PostgreSQL/React stack;
  per-project standards override them.
- Claude workflow commands: `/plan-product`, `/create-spec`, `/execute-tasks`,
  `/analyze-product` are Claude commands, not native Codex commands. In Codex,
  follow the included artifact workflow and available task-relevant skills.
- If a referenced standards file is missing, report its absence rather than
  inventing its contents.

NixOS-specific standards live in the installed `nixos` skill and applicable
specialized NixOS skills (load on demand).

## Model by stage

Models and efforts per role are in the Team policy table below.

- Intent, spec, plan, revision decisions and reviews: the manager session
  (`codex-manager`, manager row).
- Implementation of an approved `plan/`: use `handoff` through agent-mcp
  for tiered delegation, including inside Herdr. The plan's `tiers:` entry
  selects the worker model and effort, and `handoff` governs retries.
  Plans without `tiers:` use agent-mcp for delegated Codex work with the
  existing worker model and effort.
  A guarded worker reports changed files and plan deviations. The manager commits.
- Another provider's review goes through the `second-opinion` skill.
- `/review` and `codex -p review` use the reviewer row. The explorer row is
  only for narrow, read-only lookups.
- At every gate's "stop for review", name the model and command for the next
  stage.
