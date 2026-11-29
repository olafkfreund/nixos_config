---
status: approved
issue: 3294
author: olafkfreund
---

# Intent: carry Factory's reviewer contract and artifact gates into agent config

## Problem

Factory now has a reviewer contract (`standards/reviewer-contract.md`,
Factory#3952), digest-bound artifact approvals (`check_artifact_approvals.py`,
Factory#3948) and declared plan scope (Factory#3950). The skills and managed
rules generated from this repo still tell agents to review with an ad-hoc
prompt, to approve by flipping `status` by hand, and have no place for a
plan's file list.

## Proposed outcome

Every review the `second-opinion` skill builds starts with the contract and
reaches the reviewer through a path that takes a prompt; the managed diff-review
rule names the contract; the `artifact-workflow` skill approves through the
checker where it exists, keeps deviations in `## Deviations`, and its plan
template has `files:` and `dependencies:`.

## Affected users and systems

All Claude Code, Codex and agy sessions on hosts built from this repo
(generated `~/.claude/skills/*`, `/etc/claude-code/CLAUDE.md`, AGENTS.md).

## Constraints

AGENTS.md stays under Codex's 32 KiB cap; existing `agent-rules.nix` and
`claude-code-skills/default.nix` assertions keep passing. No rebuild by an
agent: the owner merges and rebuilds.

## Open questions

None: decided in the approved Factory plans (Factory#3952 step 5,
Factory#3948 and Factory#3950), owner bulk approval 2026-11-28.
