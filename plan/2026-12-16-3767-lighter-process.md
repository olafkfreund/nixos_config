---
status: draft
issue: 3767
spec: spec/2026-12-16-3767-lighter-process.md
tiers:
  1: "standard — new branch in the plan checker, with a regression test file"
  2: "light — one function in a herdr mod, existing test.mjs"
  3: "light — documentation only (rule text), markdownlint check"
  4: "standard — new CLI mode in agent-bus-mcp, existing test file"
  5: "heavy — deploy lock and concurrency (deploy-hold.sh)"
  6: "heavy — wraps disruptive recipes in the deploy lock"
  7: "heavy — guard hook that gates disruptive commands on every host"
  8: "light — documentation only (AGENTS.md rule 6, hook option text)"
reviewers:
  - "codex (plan) — agent-team plan review (steps 5 to 7 are heavy)"
  - "codex (diff) — agent-team diff review by a fresh run, given only the plan, the diff and the reviewer contract"
files:
  - plan/2026-12-16-3767-lighter-process.md
  - scripts/check_plan_evidence.py
  - scripts/test_check_plan_evidence.py
  - home/development/herdr-app/mods/plan-progress/rows.js
  - home/development/herdr-app/mods/plan-progress/test.mjs
  - modules/programs/claude-code-managed-claude.md
  - home/development/claude-code-skills/artifact-workflow/SKILL.md
  - docs/ai/working-with-agents.md
  - pkgs/agent-bus-mcp/agent_bus_mcp.py
  - pkgs/agent-bus-mcp/test_agent_bus_mcp.py
  - scripts/deploy-hold.sh
  - scripts/test_guarded_upgrade.py   # the existing deploy-hold tests live here
  - Justfile
  - modules/programs/claude-code-managed.nix
  - scripts/test-bus-guard.py
  - AGENTS.md
dependencies: []
---

# Plan: one approval per task, and a host lease instead of the bus guard

Approved spec decisions, carried over:

- **Single-file plan for routine work.**
  - A plan with no `spec:` field is a single-file plan. It opens with `## Why`
    (the problem plus `## Proposed outcome` bullets `- **O<n>.**`) and
    `## Design` (design, alternatives rejected, risks), followed by today's
    plan sections.
  - One approval commit, `docs(plan): approve <slug> (#n)`, which the
    existing lock (#3522) reads.
  - A plan with any `heavy` tier keeps the intent, spec and plan, each
    approved.
  - The new checks apply only to plans with `issue >= 3767`; older plans are
    checked unchanged.
- **The lease is `scripts/deploy-hold.sh`.** It holds
  `/run/lock/nixos-deploy.lock` on the target host with a 300 s heartbeat TTL,
  and the guarded upgrade uses the same lock. No new lock and no new TTL.
  This plan adds three things:
  - a `.who` holder file, printed when a run is refused;
  - best-effort bus posts at start and end through a new
    `agent-bus-mcp --post` (5 s timeout, never fatal);
  - wrapping of the recipes that are not wrapped yet.
- **Bus hook.**
  - It no longer matches `just` recipes, `nhs` or `update-commit-deploy.sh`.
  - A raw disruptive command is blocked only while the local lease is held,
    and the block shows the holder.
  - Otherwise the hook posts `raw: <command>` in the background and allows
    the command.
  - `AGENT_BUS_ANNOUNCED=1` is still accepted.
  - The p510 owner-OK hook, the checkout guard and the coder guard are not
    touched.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a routine task needs one document and one approval | `python3 -I scripts/test_check_plan_evidence.py` single-file pass case | pre-merge |
| O2 a heavy task keeps intent, spec and plan approvals | the same test: single-file plan with a heavy tier fails | pre-merge |
| O3 plan-gates passes a single approved plan and still catches a missing approval or an undeclared file | the same test file: single-file cases for no approval commit and an undeclared path | pre-merge |
| O4 rule text agrees everywhere and old plans still pass | old-plan fixtures pass; `grep -c "single-file plan"` on the four rule files is at least 1 each | pre-merge |
| O5 disruptive recipes take the lease, announce themselves, refuse with the holder and expire after a kill | deploy-hold tests in `scripts/test_guarded_upgrade.py`; `just --dry-run` of each recipe shows deploy-hold | pre-merge |
| O6 a disruptive just recipe and prose never trip the bus hook | `python3 scripts/test-bus-guard.py` and `just test-guards` | pre-merge |
| O7 p510 owner OK and checkout guards unchanged | `python3 scripts/test-p510-deploy-guard.py` and `just test-guards` pass with no edit to their tests | pre-merge |

## Steps

1. `scripts/check_plan_evidence.py`: add single-file support for
   `issue >= 3767` (a new constant `SINGLE_FROM = 3767`).
   - `intent_ids()` (about line 348): with no `spec:` field, read the
     `- **O<n>.**` ids from the plan's own `## Proposed outcome`.
   - New errors when there is no `spec:`:
     - "heavy plan needs intent and spec" if any tier starts with `heavy`;
     - "single-file plan needs ## Why and ## Design" if either heading is
       missing.
   - `render()` (about line 596): link only the intent and spec files that
     exist at head.
   - `scripts/test_check_plan_evidence.py`: add fixtures for a single-file
     pass, a heavy fail, a missing `## Why`, a missing approval commit and an
     undeclared file. Old fixtures stay unchanged.

   → verify: `python3 -I scripts/test_check_plan_evidence.py`

   - Deps: none
   - Traps: the plan lock (LOCKED_FROM 3522) must still see
     `docs(plan): approve`. Never gate on `intent/` existing for issues
     below 3767.
   - Skills: none
2. `home/development/herdr-app/mods/plan-progress/rows.js` `stageOf()`
   (about line 83): when `st.plan` is set and both `st.intent` and `st.spec`
   are null, render only `plan <mark>`. Add a case to `test.mjs`.

   → verify: `node home/development/herdr-app/mods/plan-progress/test.mjs`

   - Deps: none
   - Traps: herdr-app reload. Mods load at app start; no deploy is needed
     for the test.
   - Skills: none
3. Rule text, saying "routine: one single-file plan, one approval; heavy:
   intent, spec and plan".
   - `modules/programs/claude-code-managed-claude.md`: the gates list in
     "Artifact workflow".
   - `home/development/claude-code-skills/artifact-workflow/SKILL.md`: the
     stages table, the rules, and a single-file plan template (`## Why`,
     `## Design`, then the existing sections).
   - `docs/ai/working-with-agents.md` (line 19 table).

   → verify: `markdownlint-cli2` on the three files, and
   `grep -c "single-file plan"` gives at least 1 per file.

   - Deps: 1
   - Traps: pre-push markdownlint lints the whole file. Put `<placeholders>`
     in backticks.
   - Skills: none
4. `pkgs/agent-bus-mcp/agent_bus_mcp.py` `__main__` (about line 577): add
   `--post ROOM TEXT`. It calls the existing `post()` and exits 0 on success
   and 1 on failure, with a one-line error. Add a test in
   `test_agent_bus_mcp.py` with `post` stubbed.

   → verify: `python3 -I pkgs/agent-bus-mcp/test_agent_bus_mcp.py`

   - Deps: none
   - Traps: never print the token. The existing `MATRIX_*_FILE` handling is
     reused unchanged.
   - Skills: none
5. `scripts/deploy-hold.sh`:
   - After taking the lock, write `<lockdir>/<unit>.who` holding `user`,
     `agent` (`AGENT_BUS_NAME` or `$USER@$(hostname)`), `cmd` and `since`.
     Remove it in the existing exit trap.
   - When refused, print the newest `.who` whose unit is still active.
   - Post `start: <cmd> on <host>` after taking the lock and
     `end: <cmd> on <host>, exit <rc>` on exit, through
     `timeout 5 agent-bus-mcp --post "#agents" …`. Run it in the background
     and never let it fail the script; if the command is missing, skip
     quietly.
   - Tests in `scripts/test_guarded_upgrade.py`, next to `DEPLOY_HOLD_FAKES`
     (about line 1471):
     - a held lock refuses and prints the holder;
     - `kill -9` frees the lock within the TTL (the existing test, kept);
     - a stub `agent-bus-mcp` on PATH records the start and end posts;
     - a failing stub does not change the exit code.

   → verify: `python3 -I scripts/test_guarded_upgrade.py`

   - Deps: 4
   - Traps:
     - The `.who` file must live on the **target** host (the `on_host`
       helper), like the beat file.
     - `set -euo pipefail` is on, so the post goes through `|| true`.
     - Tests set `DEPLOY_HOLD_LOCK` and `DEPLOY_HOLD_TTL`.
   - Skills: none
6. `Justfile`: put `./scripts/deploy-hold.sh <host> --` in front of the
   disruptive command of `p510` (line 311), `quick-deploy` (about line 408),
   `gc` (391), `cleanup` (365), `boot-space-clean` (153), `fix-agenix-remote`
   (442) and `p510-clear-sessions` (324). Use `$(hostname)` for the local
   recipes.

   → verify: `just --dry-run <recipe> ...` for each shows deploy-hold, and
   `just --fmt --check --unstable` passes.

   - Deps: 5
   - Traps:
     - p510: wrapping is fine, but never **run** it without the owner's OK.
     - The Claude hook matches `just p510` text, so test only with
       `--dry-run`.
     - The deploy recipes refuse a non-main branch, so do not run them from
       the worktree.
   - Skills: none
7. `modules/programs/claude-code-managed.nix` `busAnnounceScript` (lines
   555–605):
   - Drop the `$just…` and `nhs` and `update-commit-deploy.sh`
     alternatives.
   - For the remaining raw patterns: if `flock -n /run/lock/nixos-deploy.lock
     true` fails, block with the newest `.who`.
   - Otherwise, run
     `(timeout 5 agent-bus-mcp --post "#agents" "raw: …" >/dev/null 2>&1 &)`
     and `exit 0`.
   - Keep the `AGENT_BUS_ANNOUNCED=1` early exit. Update the comment block
     (lines 532–554) and the "Keep in sync with the Justfile" note.
   - `scripts/test-bus-guard.py`:
     - change the expectations for `just p620`, `just gc` and `nhs` to
       allowed;
     - add prose cases (`git commit -m`, `gh issue create --body`,
       `gh pr create --body` naming deploy, reboot and `just p620`): allowed;
     - add raw `systemctl restart x`: allowed when the lease is free, and
       blocked with the holder when a fake lock is held (lock path made
       overridable for the test, as in deploy-hold).

   → verify: `python3 scripts/test-bus-guard.py` and `just test-guards`

   - Deps: 4, 5
   - Traps:
     - The test harness base64-encodes commands so the live hook does not
       trip on them; keep that.
     - Hook timeouts happened 27 times in the window. Assert the hook returns
       in under 1 s with no `agent-bus-mcp` on PATH.
     - Do not touch the p510 or checkout guard scripts.
   - Skills: none
8. `AGENTS.md` rule 6, and the option text in `claude-code-managed.nix`
   (about line 1077):
   - Disruptive work goes through the `just` recipes, which hold the host
     lease and announce themselves.
   - A raw command is checked against the local lease and announced, by the
     hook for Claude, and by the agent itself for Codex and agy.
   - The p510 sentence stays word for word.

   → verify: `markdownlint-cli2 AGENTS.md`, `just check-syntax`

   - Deps: 7
   - Traps: AGENTS.md is read by every provider, so keep it short.
   - Skills: none

## Post-merge

1. Ask on the bus, then `just p620` (this runs through the new lease). Watch
   for the `start:` and `end:` posts in `#agents`.
2. `just deploy-via-p620 razer`.
3. p510: ask the owner before building or deploying. Until then, p510 runs
   the old hook, which still works.

## Tests

- `python3 -I scripts/test_check_plan_evidence.py`
- `node home/development/herdr-app/mods/plan-progress/test.mjs`
- `python3 -I pkgs/agent-bus-mcp/test_agent_bus_mcp.py`
- `python3 -I scripts/test_guarded_upgrade.py`
- `python3 scripts/test-bus-guard.py`
- `python3 scripts/test-p510-deploy-guard.py`
- `just test-guards`
- `just test-host p620`

All pass.

## Rollback

Revert the merge commit and redeploy. Plans written in the single-file form
in the meantime then fail CI, and need an intent and spec added or their
issue moved below the gate.

## Deviations

None yet.

## Evidence

## Review triage
