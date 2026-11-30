---
status: approved
issue: 3294
author: olafkfreund
---

# Intent: reviewer contract, digest approvals and declared plan scope in the agent config

## Problem

Factory now has three process rules that the agent config in this repo does not carry. These files are the
skills and managed rules every Claude, Codex and agy session reads:

- **Reviewer contract (Factory#3952).** Factory has a shared contract for every agent review
  (`olafkfreund/Factory standards/reviewer-contract.md`):
  - claims are testimony;
  - the verdict starts at NOT READY;
  - findings are routed by cause.
  Our `second-opinion` skill builds review prompts without it. Its preferred path for branch diffs,
  `codex review --base`, cannot take a custom prompt at all, so the contract could never reach that reviewer. The
  managed `CLAUDE.md` diff-review rule gives the reviewer only the plan path and `git diff`.
- **Digest approvals (Factory#3948).** In Factory, approval is recorded by
  `scripts/check_artifact_approvals.py --approve`. That writes a digest, so an artifact edited after approval no
  longer counts as approved. Our `artifact-workflow` skill still says to flip `status: approved` by hand. It also
  doesn't mention a `## Deviations` section, the one part of a plan the digest ignores.
- **Declared plan scope (Factory#3950).** Factory plans may declare `files:` and `dependencies:` in their
  frontmatter, so a PR's scope can be checked against them. Our plan template has neither field.

Factory#3949 (the PR gate) needs nothing here; it lives in the Factory repo.

## Proposed outcome

- Every review run through the `second-opinion` skill starts with the reviewer contract, copied verbatim with its
  source named.
- A branch diff reviewed under the contract uses a path that takes a prompt.
- The manager reports the reviewer's claims-checked list and still checks each claim itself.
- Both diff-review rules in the managed `CLAUDE.md` give the reviewer the reviewer contract along with the plan
  path and `git diff`.
- The `artifact-workflow` skill tells an agent:
  - to approve with `python3 -I scripts/check_artifact_approvals.py --approve <file>`;
  - to run its check mode before asking for approval;
  - to record plan deviations in a `## Deviations` section;
  - that the plan template carries `files:` and `dependencies:`.
- All of this reaches Claude, Codex and agy through the existing generated files.

## Affected users and systems

- `home/development/claude-code-skills/second-opinion/` (Claude only).
- `home/development/claude-code-skills/artifact-workflow/SKILL.md`, which is installed for every agent and
  inlined into `~/.codex/AGENTS.md` and `~/.gemini/AGENTS.md` (`home/development/agent-rules.nix`).
- `modules/programs/claude-code-managed-claude.md`, which becomes `/etc/claude-code/CLAUDE.md`. Its team policy
  is shared into the Codex and agy rules.
- Hosts: p620 and razer when the owner rebuilds. p510 only on the owner's OK.

## Constraints

- Keep the eval-time assertions passing:
  - `claude-code-skills/default.nix`: both Codex commands keep `-p review`, and both agy commands keep the
    reviewer model;
  - `agent-rules.nix`: the skill sentence marker, the stripped frontmatter, and the 32 KiB `AGENTS.md` cap.
- Don't break repos that lack `scripts/check_artifact_approvals.py`, including this one.
- The contract text stays verbatim with Factory's. Its source is named, so drift can be seen.
- Docs only: no service, package or host behaviour changes.
- The owner merges and rebuilds. No agent runs `nixos-rebuild`.

## Open questions

None. The owner pre-approved the intent, spec and plan for this issue (2026-11-30).
