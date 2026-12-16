---
status: approved
issue: 3767
intent: intent/2026-12-16-3767-lighter-process.md
---

# Spec: one approval per task, and a host lease instead of the bus guard

## Design

### A. One approval per routine task (O1–O4)

**The single document is the plan.** A routine task commits one file,
`plan/<slug>.md`, and gets one approval. That answers open question 1: CI
already reads `plan/`, and the plan is the file a worker needs anyway.

A single-file plan:

- has no `spec:` frontmatter field. Its absence is what marks the plan as
  single-file.
- starts with two sections above today's plan sections:
  - `## Why`: the problem, then `## Proposed outcome` bullets `- **O<n>.**`,
    using the same grammar the intent uses today;
  - `## Design`: the design, the alternatives rejected and the risks.
- keeps everything else unchanged: `tiers:`, `files:`, `## Done when`,
  `## Steps`, `## Evidence`, `## Review triage`, and the lock that freezes the
  plan after its approval commit (#3522).

**The three-gate path stays for `heavy`.** If any step in `tiers:` is
`heavy`, the task writes the intent, spec and plan, each approved, exactly as
today (O2). The manager decides the tier when drafting. CI rejects a
single-file plan that has a `heavy` step.

**One approval commit is kept, not dropped.** This answers open question 2,
and differs from what I suggested earlier.
`docs(plan): approve <slug> (#n)` is what the plan lock (#3522) checks
against. It is a mechanical commit the manager makes after the owner says
"approved", so the owner types the same as with no commit. Dropping it would
mean writing a new lock that reads GitHub PR reviews, which is more code for
the same result. The two draft and two approval commits for the intent and
spec go away for routine work.

**Changes to `scripts/check_plan_evidence.py`** (all behind `issue >= 3767`,
so older plans are checked exactly as before, O4):

- `intent_ids()`: with no `spec:` field, read the outcome ids from the plan's
  own `## Proposed outcome` under `## Why`.
- A new check: a plan without `spec:` whose `tiers:` names `heavy` fails with
  "heavy plan needs intent and spec".
- A new check: a plan without `spec:` that has no `## Why` or no outcome
  ids fails.
- `render()`: link only the intent and spec files that exist on the branch.
- Tests in `scripts/test_check_plan_evidence.py` for:
  - a single-file plan that passes;
  - a single-file plan with a `heavy` step, which fails;
  - a single-file plan with no `## Why`, which fails;
  - an old three-file plan, unchanged.

**The rule text** changes in four places to say the same thing (O4):

- `modules/programs/claude-code-managed-claude.md` (it becomes
  `/etc/claude-code/CLAUDE.md`): the gates list. Routine work is one draft
  plan, then stop for approval. `heavy` work keeps the three gates.
- `home/development/claude-code-skills/artifact-workflow/SKILL.md`: the
  stages table, and a single-file plan template.
- `AGENTS.md`: wherever it names intent, spec and plan.
- The docs page for the workflow, found with
  `grep -rl "intent/" docs/`, in both `mkdocs.yml` navs if a page is added.

Other readers of `intent/` and `spec/` (for example the herdr plan-progress
mod) are found with `grep -rn "intent/\|spec/"`. Each one either handles a
missing file or gets a one-line guard.

### B. A host lease instead of the text guard (O5–O7)

**The lease already exists.** `scripts/deploy-hold.sh HOST -- CMD` holds
`/run/lock/nixos-deploy.lock` on the target host with `flock -n`, inside a
transient unit kept alive by a heartbeat. A run that dies lets go within the
TTL of 300 seconds (#3516), and the guarded upgrade takes the same lock. That
answers open question 4: no new lease and no new TTL.

`deploy`, `update`, `update-commit-deploy`, `razer`, `p620`,
`deploy-local-build` and `deploy-via-p620` already wrap their switch in it.
What is missing:

1. **Recipes not yet wrapped** get `./scripts/deploy-hold.sh <host> --` in
   front of their disruptive command: `p510`, `quick-deploy`, `gc`,
   `cleanup`, `boot-space-clean`, `fix-agenix-remote` and
   `p510-clear-sessions`. p510's owner-OK guard (a separate hook) is
   unchanged (O7).
2. **The holder is recorded.** deploy-hold writes `<lock dir>/<unit>.who`:
   user, agent name (`AGENT_BUS_NAME`, or the user and host), recipe or
   command, and start time. It deletes the file on exit. A refused run prints
   the newest live `.who` (O5).
3. **The lease posts to the bus itself.** A new
   `agent-bus-mcp --post ROOM TEXT` CLI mode sits next to `--peek` and
   reuses the existing `post()`. deploy-hold calls it, best-effort with a
   5-second timeout, when it takes the lock (`start: <cmd> on <host>`) and
   when it releases it (`end: <cmd> on <host>, exit <rc>`). If posting fails,
   it prints a warning and carries on: the lock is what excludes, and the
   post is only for information.

**The hook stops guessing from text.** In `busAnnounceScript`
(`modules/programs/claude-code-managed.nix`, about lines 555–605):

- `just <recipe>`, `nhs` and `update-commit-deploy.sh` are no longer matched.
  They coordinate through deploy-hold (O6).
- A raw disruptive command run outside `just` (`nixos-rebuild switch`,
  `nh os switch`, `systemctl restart|stop`, `nix-collect-garbage`, `reboot`
  and the like) is checked against the **local** lease:
  - If the lease is held, the command is blocked with the holder's `.who`.
  - If it is free, the hook posts `raw: <command>` to the bus in the
    background, at most 5 seconds and never fatal, and allows the command.

  That answers open question 3 with "warn and post", plus a real check where
  one is possible.
- `AGENT_BUS_ANNOUNCED=1` is still accepted, so older prompts and other
  agents keep working, but nothing asks for it any more.
- Prose: the commands are matched after `guard_prepare` has stripped quoted
  strings and here-docs. `scripts/test-bus-guard.py` gains cases for a commit
  message, an issue body and a PR body that name "deploy", "reboot" and
  `just p620`, all allowed (O6).

**AGENTS.md rule 6** is rewritten. Run disruptive work through the `just`
recipes, which hold the host lease and announce themselves. A raw command is
checked against the local lease and announced by the hook (Claude), or by
the agent itself (Codex, agy). If the lease is held, wait or ask. The p510
owner-OK rule stays word for word.

## Alternatives rejected

- **Keep the intent in the issue body (open question 1, b).** CI cannot lock
  an issue body to an approval, and workers read files, not issues.
- **Drop the approval commit and rely on PR approval.** That needs a new
  GitHub-API lock in CI to keep #3522's protection. It is more code, and the
  owner types the same.
- **Remove the bus hook entirely.** Raw `systemctl restart` and
  `nixos-rebuild` by an agent would then be unchecked. The local lease check
  is cheap and real.
- **A new lease with its own TTL.** deploy-hold already solves expiry and is
  shared with the guarded upgrade. A second lock could let the two overlap.
- **A remote lease check for raw `ssh host nixos-rebuild`.** The hook would
  have to parse ssh targets. Remote work goes through the recipes.

## Risks

- **Bus posting from a recipe** needs the Matrix credentials the MCP server
  gets (`MATRIX_REGISTRATION_TOKEN_FILE` and the state directory). In a plain
  owner shell they may be missing. The post is best-effort, so the worst case
  is no announcement, with the lease still enforced.
- **Wrapping `gc` and `cleanup` in deploy-hold** means a GC refuses while a
  deploy holds the lock, and the other way round. That is intended, but a
  long GC now blocks the guarded upgrade on that host until it finishes.
- **Hook latency:** the hook already timed out 27 times. The lease check is
  one `flock -n` and the post is backgrounded, so latency should not grow.
  A test asserts the hook returns in under 1 second with the bus unreachable.
- **The managed config ships to all three hosts.** Deploying it on p510 needs
  the owner's OK. Until then, p510 runs the old hook, which still works.
- **Readers that assume an intent file exists** could break on a single-file
  plan. The grep in Design A finds them.

## Verification

- O1: `python3 -I scripts/test_check_plan_evidence.py` passes the new
  single-file case. This task's follow-ups can use the single-file form.
- O2: The same test fails a single-file plan with a `heavy` step, with
  "heavy plan needs intent and spec".
- O3: `plan-gates.yml` passes on a fixture branch holding one approved
  single-file plan. It still fails a missing approval commit and a changed
  file not listed in `files:`.
- O4: The old-plan fixtures in the test file still pass. A grep shows the
  managed CLAUDE.md, `AGENTS.md`, `SKILL.md` and the docs page all state
  "routine: one plan, one approval; heavy: three gates".
- O5: `scripts/test_guarded_upgrade.py` and a new deploy-hold test, using the
  existing `DEPLOY_HOLD_LOCK` and `DEPLOY_HOLD_TTL` overrides, show:
  - a second run is refused and prints the first run's `.who`;
  - the lease ends within the TTL after `kill -9`;
  - start and end posts are attempted, using a stub `agent-bus-mcp` on PATH.
  `just --dry-run gc`, `cleanup` and the rest show deploy-hold in front.
- O6: `scripts/test-bus-guard.py`:
  - `just p620`, `just gc` and `nhs` are allowed;
  - prose in `git commit -m`, `gh issue create --body` and `gh pr create
    --body` is allowed;
  - a raw `systemctl restart x` is allowed and posted when the lease is free,
    and blocked when it is held.

  `just test-guards` passes.
- O7: `scripts/test-p510-deploy-guard.py` and the checkout guard tests pass
  unchanged. `just p510` still requires the owner's OK.
