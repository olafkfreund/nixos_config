---
status: approved
issue: 3294
spec: spec/2026-11-29-3294-agent-review-contract.md
coders:
  1: manager  # three text edits, below the handoff threshold
reviewers:
  - codex  # diff review (agent-team default)
---

# Plan: agent config for the reviewer contract and artifact gates

Decisions: as in the spec (copied from the approved Factory plans).

## Steps

1. `home/development/claude-code-skills/second-opinion/SKILL.md`: step 0 in
   "Build the prompt"; "### Reviewer contract" with the verbatim copy and the
   prompt-capable diff path; "Handle the result" claims-checked bullet.
   `modules/programs/claude-code-managed-claude.md:66-80`: both diff-review
   bullets name the contract. `home/development/claude-code-skills/artifact-workflow/SKILL.md`:
   approve rule, `## Deviations` rule, template fields.
   → verify (quote the whole installable):
   `nix eval --raw '.#nixosConfigurations.p620.config.home-manager.users.olafkfreund.home.file.".codex/AGENTS.md".source'`
   succeeds. Traps: AGENTS.md < 32 KiB; no rebuild.

## Tests

The `nix eval` above.

## Rollback

Revert the squash commit and rebuild.

## Deviations

- Diff review (Codex): the routing table and the `codex review` section
  still sent branch diffs to `codex review --base`, which drops the
  contract; both now route them to herdr-team `ask` / `codex exec`. The
  verify command's quoting is fixed.
