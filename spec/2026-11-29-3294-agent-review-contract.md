---
status: approved
issue: 3294
intent: intent/2026-11-29-3294-agent-review-contract.md
---

# Spec: agent config for the reviewer contract and artifact gates

## Design

The design is fixed by the approved Factory specs; this repo only carries it:

- `second-opinion` SKILL.md: "Build the prompt" step 0 pastes the contract,
  held as a verbatim copy under "### Reviewer contract" naming its Factory
  source; branch diffs under the contract use herdr-team `ask` or
  `codex exec` on `git diff <base>...HEAD`, never `codex review --base`;
  "Handle the result" reports the claims-checked list and keeps the
  manager's own check (Factory spec 2026-11-29-3952-reviewer-contract).
- Managed CLAUDE.md: both diff-review bullets add "and the reviewer contract".
- `artifact-workflow` SKILL.md: approve with
  `check_artifact_approvals.py --approve` in repos that have it; deviations
  as bullets under `## Deviations`; plan template gains commented `files:`
  and `dependencies:` and a `## Deviations` section (Factory specs
  2026-11-29-3948, 2026-11-29-3950).

## Alternatives rejected

Reading the contract from the Factory checkout at a machine path: breaks on
hosts without the checkout. A verbatim copy with its source named is simpler.

## Risks

The copy drifts from Factory's file. Mitigation: the skill says where to
recopy from; the contract changes rarely.

## Verification

`nix eval` of the generated `.codex/AGENTS.md` succeeds (runs the
agent-rules assertions) and the second-opinion assertion in
`claude-code-skills/default.nix` holds.
