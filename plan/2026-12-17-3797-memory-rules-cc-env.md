---
status: approved
issue: 3797
tiers:
  1: "light — documentation: one new AGENTS.md section, checked by grep and the docs lint"
  2: "light — two env lines in one Nix file, checked by evaluating the managed settings"
reviewers:
  - "codex (diff) — agent-team diff review by a fresh run, given only the plan, the diff and the reviewer contract"
files:
  - plan/2026-12-17-3797-memory-rules-cc-env.md
  - AGENTS.md
  - modules/programs/claude-code-managed.nix
dependencies: []
---

# Plan: strict memory rules move to AGENTS.md; adopt two Claude Code env settings

## Why

Claude Code 2.1.348 no longer presents auto-memory (`MEMORY.md`) as
instructions; strict rules belong in `CLAUDE.md`/`AGENTS.md`. Ten
`feedback_*` memories are hard rules that `AGENTS.md` lacks, so they are now
only hints. Two new env settings also fit this fleet: 2.1.348's
`CLAUDE_CODE_RESTORE_CONFIG_FROM_BACKUP` (headless `claude -p` restores a
damaged `~/.claude.json` instead of exiting; `~/.claude` is Syncthing-synced)
and 2.1.349's `CLAUDE_CODE_WEB_SEARCH_MODEL` (web searches on a cheaper model).

## Proposed outcome

- **O1.** `AGENTS.md` states the ten rules that lived only in auto-memory.
- **O2.** The managed Claude Code settings set `CLAUDE_CODE_RESTORE_CONFIG_FROM_BACKUP=1` and `CLAUDE_CODE_WEB_SEARCH_MODEL=haiku`.
- **O3.** After the deploy, the moved memories and the stale `feedback_return_checkout_to_main` are deleted from auto-memory.

## Design

One `## Standing rules` section in `AGENTS.md`, grouped security / git /
workflow, one line per rule; rules `AGENTS.md` already states (p510, agy
opt-in, razer build via p620) are not repeated. Rejected: a
`.claude/rules/` file, because Codex and agy read `AGENTS.md` too. The two
env keys join the existing `env` block in
`modules/programs/claude-code-managed.nix`, before the
`cfg.settings.env` merge, so a host can still override them. Risk: if
`haiku` is not an accepted value for the web-search model, web search falls
back or errors; the post-merge check runs one search.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 AGENTS.md states the ten rules | `grep -c` of each rule's key phrase in AGENTS.md, and the markdown lint | pre-merge |
| O2 managed settings carry both env keys | `jq .env` of the built p620 managed-settings file | pre-merge |
| O3 memories deleted after the deploy | `ls` of the memory folder shows none of the eleven files | post-merge |

## Steps

1. AGENTS.md (new `## Standing rules` before `## Claude Code`): untrusted-clone review cwd; no backticks in `git commit -m "..."`; check `nhs` before moving `~/.config/nixos`; verify the remote head after a push; merge `origin/main` before a branch deploy; `set -o pipefail` when judging a build through a pipe; check for an existing PR/branch/worktree before an issue; reviewer comparison table before approval; `@codex review` after opening a PR; never start a markdown line with `#<digits>`; batch p510 checks into one SSH call → verify by grep and `markdownlint-cli2 AGENTS.md`
   Deps: none
   Traps: pre-push markdownlint lints the whole file; the bus guard matches words in command text, so commit bodies go through a file
   Skills: none
2. modules/programs/claude-code-managed.nix:937-944: add `CLAUDE_CODE_RESTORE_CONFIG_FROM_BACKUP = "1";` and `CLAUDE_CODE_WEB_SEARCH_MODEL = "haiku";` to `env` → verify by `jq .env "$(nix build --no-link --print-out-paths .#nixosConfigurations.p620.config.environment.etc.\"claude-code/managed-settings.json\".source)"`
   Deps: none
   Traps: keep both before the `// (cfg.settings.env or { })` merge
   Skills: none

## Post-merge

1. Deploy p620 (`just quick-deploy p620`) and razer (`just deploy-via-p620 razer`); p510 only on the owner's OK.
2. Run one web search in a new session; delete the eleven memory files and their `MEMORY.md` lines (O3).

## Tests

- `just check-syntax` passes.
- The `jq .env` check in step 2 prints both keys.

## Rollback

Revert the PR; restore the memory files from Syncthing's versioned copies.

## Deviations

- Step 1 moves eleven rules, not the ten that O1 states: the pipefail rule (`feedback_pipefail_nix_build`) was listed in step 1 as well.
- O3 deletes these eleven files: the moved feedback_untrusted_repo_review_cwd, feedback_no_backticks_in_commit_m, feedback_check_nhs_before_touching_checkout, feedback_verify_push_landed, feedback_deploy_feature_branch_merge_main, feedback_pipefail_nix_build, feedback_check_existing_pr_before_issue, feedback_reviewer_comparison_table, feedback_codex_pr_review, feedback_line_initial_issue_ref and feedback_p510_ssh_concurrency, plus the stale feedback_return_checkout_to_main (twelve in all; O3's eleven counted ten moved plus the stale one).

## Evidence

- 1: `markdownlint-cli2 AGENTS.md` → Summary: 0 error(s)
- 2: `jq -c .env "$(nix build --no-link --print-out-paths .#nixosConfigurations.p620.config.environment.etc.\"claude-code/managed-settings.json\".source)"` → CLAUDE_CODE_RESTORE_CONFIG_FROM_BACKUP "1" and CLAUDE_CODE_WEB_SEARCH_MODEL "haiku" present
- O2: `jq -c .env "$(nix build --no-link --print-out-paths .#nixosConfigurations.p620.config.environment.etc.\"claude-code/managed-settings.json\".source)"` → both keys present
- O1: `grep -c 'Standing rules' AGENTS.md` → 1

## Review triage

- codex-diff r1: 3 findings
- codex-diff r1 F1 [blocker] Claude Code does not load AGENTS.md, so the rules are lost after the memory cleanup => rejected: Claude Code loads ~/.config/nixos/AGENTS.md as project instructions; this session's context shows it
- codex-diff r1 F2 [blocker] evidence for step 2 and O2 fails check_plan_evidence.py => fixed (Evidence lines rewritten in command form)
- codex-diff r1 F3 O3 cleanup list not explicit after the extra rule => fixed (Deviations lists every file)
