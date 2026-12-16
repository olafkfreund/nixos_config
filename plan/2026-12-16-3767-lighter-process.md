---
status: approved
issue: 3767
spec: spec/2026-12-16-3767-lighter-process.md
tiers:
  1: "heavy — changes which artifacts authorize implementation (permission gate), with git-fixture tests"
  2: "light — one function in a herdr mod, existing test.mjs"
  3: "standard — rule text in four files that every agent follows, checked by an exact-sentence test"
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
  - scripts/test-justfile-leases.py   # new: every disruptive recipe takes exactly one lease
  - scripts/test-rule-text.py         # new: the four rule files carry the same sentence
  - modules/programs/claude-code-managed.nix
  - scripts/test-bus-guard.py
  - AGENTS.md
  - modules/programs/ctx-guard-adapter.test.sh  # step 7: its bus case asserted the old recipe block (owner, 2026-12-16)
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
  This plan adds four things:
  - a `.who` holder file, printed when a run is refused;
  - best-effort bus posts at start and end through a new
    `agent-bus-mcp --post` (5 s timeout, never fatal);
  - re-entry: a run nested inside a live hold on the same host passes
    through instead of refusing itself;
  - wrapping of the recipes that are not wrapped yet, one lease per
    execution path.
- **Disclosure.** Posts and `.who` carry a label (the recipe name, or the
  matched verb such as `systemctl restart`) and the host. They never carry
  the full command line or its arguments.
- **`files:` enforcement.** For plans from #3767 on, CI fails on a changed
  file that the plan does not declare. Until now it was only reported.
- **Bus hook.**
  - It no longer matches `just` recipes, `nhs` or `update-commit-deploy.sh`.
  - A raw disruptive command is blocked only while the local lease is held,
    and the block shows the holder.
  - Otherwise the hook posts `raw: <verb> on <host>` in the background and
    allows the command. A missing lock file counts as free; any other probe
    error allows the command and posts `raw (lease unknown): …`.
  - Segments whose command word is `git` or `gh` are not matched. Those
    carry the prose (commit, issue and PR bodies). Quoted remote commands
    such as `ssh host "sudo systemctl restart x"` are still matched.
  - A raw command is announced, not excluded. Two raw switches can still
    overlap; that is the approved spec's choice ("warn and post").
  - `AGENT_BUS_ANNOUNCED=1` is still accepted.
  - The p510 owner-OK hook, the checkout guard and the coder guard are not
    touched.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a routine task needs one document and one approval | `python3 -I scripts/test_check_plan_evidence.py` single-file pass case | pre-merge |
| O2 a heavy task keeps intent, spec and plan approvals | the same test: single-file plan with a heavy tier fails | pre-merge |
| O3 plan-gates passes a single approved plan and still catches a missing approval or an undeclared file | git-fixture tests through `--event`: approved single-file plan passes; no approval commit fails; an undeclared path fails; a pre-3767 fixture passes unchanged | pre-merge |
| O4 rule text agrees everywhere and old plans still pass | `python3 -I scripts/test-rule-text.py` (the same rule sentence in all four files); old-plan fixtures pass | pre-merge |
| O5 disruptive recipes take one lease each, announce themselves, refuse with the holder and expire after a kill | deploy-hold tests in `scripts/test_guarded_upgrade.py` (refusal with holder, re-entry, kill, posts, stdin); `python3 -I scripts/test-justfile-leases.py` | pre-merge |
| O6 a disruptive just recipe and prose never trip the bus hook | `python3 scripts/test-bus-guard.py` with the lease held and free, and `just test-guards` | pre-merge |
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
   - New error for `issue >= 3767` in `--event` mode: a changed file that
     is not covered by `files:` (the `undeclared` list, about line 497) is an
     error, not only a report line.
   - `render()` (about line 596): link only the intent and spec files that
     exist at head.
   - `scripts/test_check_plan_evidence.py`: git-fixture tests run through
     `--event`, like the existing `test_implementation`:
     - an approved single-file plan with code passes;
     - the same without the `docs(plan): approve` commit fails;
     - the same with an undeclared path fails;
     - a single-file plan with a `heavy` tier fails;
     - a single-file plan with no `## Why` fails;
     - a pre-3767 three-file fixture passes, and its PR block is unchanged.

   → verify: `python3 -I scripts/test_check_plan_evidence.py`, plus red
   evidence (the new undeclared-file case fails before the change).

   - Deps: none
   - Traps: the plan lock (LOCKED_FROM 3522) must still see
     `docs(plan): approve`. Never gate on `intent/` existing for issues
     below 3767. Undeclared-file enforcement applies from 3767 only, so
     older open branches are not newly broken.
   - Skills: none
2. `home/development/herdr-app/mods/plan-progress/rows.js` `stageOf()`
   (about line 83): when `st.plan` is set and both `st.intent` and `st.spec`
   are null, render only `plan <mark>`. Add a case to `test.mjs`.

   → verify: `node home/development/herdr-app/mods/plan-progress/test.mjs`

   - Deps: none
   - Traps: mods load at app start; no deploy is needed for the test.
   - Skills: none
3. Rule text. One identical sentence goes into four files: "Routine work:
   one single-file plan and one approval. Heavy work (a heavy tier):
   intent, spec and plan, each approved."
   - `modules/programs/claude-code-managed-claude.md`: the gates list in
     "Artifact workflow". Gate 1 becomes "routine task: write a single-file
     `plan/`, commit as draft, stop"; gates 1–3 apply to heavy tasks.
   - `home/development/claude-code-skills/artifact-workflow/SKILL.md`: the
     stages table, the rules, and a single-file plan template (`## Why`,
     `## Design`, then the existing sections).
   - `docs/ai/working-with-agents.md` (line 19 table).
   - `AGENTS.md` (line 108 area, where intent, spec and plan are named).
   - New `scripts/test-rule-text.py`: asserts the exact sentence is in all
     four files, and that none of them still says every issue-tracked task
     needs an intent first. It is added to `just test-guards`.

   → verify: `python3 -I scripts/test-rule-text.py`; `markdownlint-cli2` on
   the four files.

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
   - **Holder file.** `hold_loop` (about line 60, it runs on the target
     inside the transient unit) also writes `<lockdir>/<unit>.who` holding
     `user`, `agent`, `label` and `since`, with mode 0644. It removes the
     file in the same EXIT trap that removes the beat, so a SIGKILL of the
     caller cannot leave it behind.
     - `label` is `DEPLOY_HOLD_LABEL` (set by the recipes) or the basename
       of the first command word. Never the arguments.
     - The values are passed into `hold_loop` with `printf %q`, like the
       beat path.
   - **Refusal.** When `flock -n` fails, print the `.who` of the unit that
     is still active. If no `.who` matches, print "held without a holder
     file (guarded upgrade or agent-deploy)".
   - **Re-entry.** Export `DEPLOY_HOLD_UNIT=<unit>` and
     `DEPLOY_HOLD_HOST=<host>` to the child. A nested call for the same host
     whose `DEPLOY_HOLD_UNIT` still has a live beat and an active unit (the
     existing `hold_state`) runs the command directly, without a second
     lease. Any other nested call takes the lock as usual and so refuses.
   - **Stdin.** Hand the caller's stdin to the backgrounded child
     explicitly (`exec 3<&0` and `"$@" <&3 &`). Bash gives a background job
     `/dev/null` otherwise.
   - **Bus posts.** After taking the lock, post `start: <label> on <host>`,
     and on exit `end: <label> on <host>, exit <rc>`, through
     `timeout 5 agent-bus-mcp --post "#agents" …`. Run it in the background
     with `|| echo "deploy-hold: bus post failed" >&2`. If the command is
     missing, skip quietly.
   - **Tests** in `scripts/test_guarded_upgrade.py`, next to
     `DEPLOY_HOLD_FAKES` (about line 1471):
     - a held lock refuses and prints the holder's label;
     - a lock held with no `.who` prints the guarded-upgrade text;
     - a nested call with a live `DEPLOY_HOLD_UNIT` passes through, and one
       with a forged or stale unit refuses;
     - `kill -9` of the process group frees the lock within the TTL and
       leaves no `.who` (the existing test, extended);
     - stdin piped into the wrapper reaches the child;
     - a stub `agent-bus-mcp` records the start and end posts. A sentinel
       argument never appears in a post or a `.who`;
     - a failing stub prints the warning and keeps the child's exit status.

   → verify: `python3 -I scripts/test_guarded_upgrade.py`, plus red evidence
   (the refusal-with-holder and stdin cases fail before the change).

   - Deps: 4
   - Traps:
     - `set -euo pipefail` is on, so the post goes through `|| …`.
     - Tests set `DEPLOY_HOLD_LOCK` and `DEPLOY_HOLD_TTL`.
     - A wrapper-only kill (not its group) can still let the lease expire
       while the child runs. That gap already exists and is deferred to
       #3768.
   - Skills: none
6. `Justfile`: one lease per execution path.
   - **Single-command recipes** get `DEPLOY_HOLD_LABEL=<recipe>
     ./scripts/deploy-hold.sh <host> --` in front of their one command.
   - **Multi-line recipes** become bash shebang recipes. The first line
     re-executes the recipe under the lease:
     `[ -n "${DEPLOY_HOLD_UNIT:-}" ] || exec env DEPLOY_HOLD_LABEL=<recipe>
     ./scripts/deploy-hold.sh <host> -- just <recipe> <args>`.
     Nested `just` calls inside then pass through on re-entry (step 5).
     Recipe names are unchanged, so the media-server guard and the coder
     guard need no edit.
   - The recipes:
     - The media server's deploy recipe (line 309): shebang form, on that
       host. Its inner session-clearing call re-enters.
     - Its session-clearing recipe (line 324): shebang form, on that host.
       The heredoc into `ssh` is inside the recipe, so the caller's stdin is
       not involved.
     - `gc` (391), `cleanup` (365) and `boot-space-clean` (153):
       shebang form; host `$(hostname)`, or the HOST argument.
     - `fix-agenix-remote` (442): shebang form, so the stop, remove and
       start steps share one lease on HOST.
     - `quick-deploy` (408): **not wrapped**. Its change branch calls
       `just {{ HOST }}`, which takes the lease itself. Its no-change branch
       only syncs the checkout.
   - New `scripts/test-justfile-leases.py` parses the Justfile. It asserts:
     - every recipe on the disruptive list either starts with the re-exec
       line or has exactly one command that starts with `deploy-hold.sh`;
     - no recipe both re-executes and also calls deploy-hold directly;
     - `quick-deploy` only calls recipes that take their own lease.
     It is added to `just test-guards`.

   → verify: `python3 -I scripts/test-justfile-leases.py`, and
   `just --fmt --check --unstable`.

   - Deps: 5
   - Traps:
     - The media server: never **run** its recipes without the owner's OK.
       Test only through the parser and a dry run.
     - The deploy recipes refuse a non-main branch, so do not run them from
       the worktree.
     - `just` runs each recipe line in its own shell, which is why
       multi-line recipes use the shebang form.
     - Shell commands that name the media server's recipes trip its guard
       on text alone. Edit the Justfile with the file tools.
   - Skills: none
7. `modules/programs/claude-code-managed.nix` `busAnnounceScript` (lines
   555–605):
   - Drop the `$just…`, `nhs` and `update-commit-deploy.sh` alternatives.
   - Before matching, drop the segments that `guard_prepare` splits out
     whose first word is `git` or `gh`.
   - For a raw match:
     - Probe with `flock -n -E 75 /run/lock/nixos-deploy.lock true`
       (overridable with `BUS_GUARD_LOCK` for the tests).
     - Exit 75 (held): block, and print the newest active `.who`.
     - A missing lock file counts as free.
     - Any other non-zero result: allow, and post
       `raw (lease unknown): <verb> on <host>`.
     - Free: post `raw: <verb> on <host>` in the background with
       `timeout 5 agent-bus-mcp --post` (output discarded), then `exit 0`.
       `<verb>` is the matched pattern text, such as `systemctl restart`,
       and never the full command.
   - Keep the `AGENT_BUS_ANNOUNCED=1` early exit. Update the comment block
     (lines 532–554) and the "Keep in sync with the Justfile" note.
   - `scripts/test-bus-guard.py`. Rerun the whole existing matrix with the
     lease **held** (a fake lock in a temp directory) and with it **free**:
     - `just p620`, `just gc` and `nhs` are allowed in both states, with no
       post;
     - prose in `git commit -m`, `gh issue create --body` and
       `gh pr create --body` naming deploy, reboot and `just p620` is
       allowed in both states, with no post;
     - raw `systemctl restart x` and the quoted
       `ssh host "sudo systemctl restart x"` are blocked when the lease is
       held. When it is free, they are allowed and posted, and the post
       holds the verb but not a sentinel argument;
     - with a stub `agent-bus-mcp` that sleeps 10 s, the hook returns in
       under 1 s.

   → verify: `python3 scripts/test-bus-guard.py` and `just test-guards`,
   plus red evidence (the prose-with-lease-held case is blocked before the
   change).

   - Deps: 4, 5
   - Traps:
     - The test harness base64-encodes commands so the live hook does not
       trip on them; keep that.
     - Do not touch the media-server or checkout guard scripts.
   - Skills: none
8. `AGENTS.md` rule 6, and the option text in `claude-code-managed.nix`
   (about line 1077):
   - Disruptive work goes through the `just` recipes, which hold the host
     lease and announce themselves.
   - A raw command is checked against the local lease and announced: by the
     hook for Claude, and by the agent itself for Codex and agy.
   - The media-server sentence stays word for word.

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
- `python3 -I scripts/test-justfile-leases.py`
- `python3 -I scripts/test-rule-text.py`
- `just test-guards`
- `just test-host p620`

All pass.

## Rollback

Revert the merge commit and redeploy. Plans written in the single-file form
in the meantime then fail CI, and need an intent and spec added or their
issue moved below the gate.

## Deviations

- Step 5: `agent-bus-mcp` is not on PATH and needs the Matrix credentials the
  Stop hook sets up. A small `agent-bus-post` wrapper (same identity setup as
  `busPeekScript`) is added in `modules/programs/claude-code-managed.nix` and
  installed when `busPeekWake.enable` is on. deploy-hold and the bus hook call
  `agent-bus-post`, and skip quietly when it is missing.
- Step 6: `just --fmt --check --unstable` already fails on `main` (spacing in
  `{{HOST}}`, unrelated to this task), so it cannot verify the step. The check
  is `just --summary` (the Justfile parses) plus `test-justfile-leases.py`.
- Step 7: `modules/programs/ctx-guard-adapter.test.sh` asserted that the bus hook
  denies a `just` recipe inside a context-mode batch, which the approved design
  now allows. Its case 3 tests the same thing (an escape in one batch command
  does not clear another) with a raw service restart under a held test lease.
  The file was missing from `files:`.

## Evidence

- 1: `python3 -I scripts/test_check_plan_evidence.py` → Ran 41 tests, OK (Single: 5 new cases)
- 1 red: `python3 -I scripts/test_check_plan_evidence.py Single` → on the old checker: AssertionError: 2 != 1
- 2: `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok
- 3: `python3 -I scripts/test-rule-text.py` → ok: rule text agrees in 4 files
- 3: scripts/test-rule-text.py
- 4: `AGENT_BUS_MODULE=… <env>/bin/python pkgs/agent-bus-mcp/test_agent_bus_mcp.py` → self-check passed
- 5: `cd scripts && python3 test_guarded_upgrade.py` → Ran 103 tests, OK (DeployHold: 6 new cases)
- 5 red: `python3 test_guarded_upgrade.py DeployHold` → on the old script: 2 FAIL (holder, stdin)
- 6: `python3 -I scripts/test-justfile-leases.py` → ok: 13 disruptive recipes each take one lease
- 6 red: `python3 -I scripts/test-justfile-leases.py` → on the old Justfile: FAIL, 7 lines (gc, cleanup, …)
- 6: `just --summary` → parses
- 7: `python3 scripts/test-bus-guard.py` → ALL PASS (128 cases, lease held and free; 14 posts, labels only)
- 7 red: `python3 scripts/test-bus-guard.py` → against the old hook: 390 FAIL, prose among them
- 7: `just test-guards` → rc 0, all suites pass
- 8: `markdownlint-cli2 AGENTS.md` → 0 errors; `just check-syntax` → all Nix files valid
- 7: `python3 scripts/test-bus-guard.py` → ALL PASS with argument and substitution cases (18 posts, fixed labels)
- 6: `python3 -I scripts/test-justfile-leases.py` → ok; a garbage line before the re-exec FAILs it
- 5: `python3 test_guarded_upgrade.py DeployHold` → OK; interrupted-run end post FAILs on the old script
- 1: `python3 -I scripts/test_check_plan_evidence.py` → Ran 43 tests, OK; rename and two-plan cases FAIL on the old checker
- 7: `python3 scripts/test-bus-guard.py` → ALL PASS (20 posts); the backgrounded-git case FAILs on the previous hook
- O1: `python3 -I scripts/test_check_plan_evidence.py Single` → 5 tests OK
- O2: `python3 -I scripts/test_check_plan_evidence.py Single` → heavy plan needs intent and spec
- O3: `python3 -I scripts/test_check_plan_evidence.py` → 41 tests OK (approval, undeclared, pre-3767)
- O4: `python3 -I scripts/test-rule-text.py` → ok: rule text agrees in 4 files
- O5: `cd scripts && python3 test_guarded_upgrade.py` → 103 OK; `test-justfile-leases.py` → ok
- O6: `python3 scripts/test-bus-guard.py` → ALL PASS
- O7: `just test-guards` → rc 0 (media-server and coder guard suites unchanged and passing)

## Review triage

- codex-plan r1: 8 findings
- codex-plan r1 F1 [blocker] nested recipes refuse their own lease; one lease per path => fixed (492afabec)
- codex-plan r1 F2 [blocker] backgrounded child gets /dev/null stdin; an ssh heredoc would do nothing => fixed (492afabec)
- codex-plan r1 F3 [blocker] files: is only reported, never enforced, so O3 had no step => fixed (492afabec)
- codex-plan r1 F4 .who removed by the caller survives SIGKILL (wrapper-only kill gap: #3768) => fixed (492afabec)
- codex-plan r1 F5 a local lock probe cannot exclude two raw switches => rejected: spec chose announce, not exclude
- codex-plan r1 F6 quoted prose still matches; free-lock tests cannot tell allowed from matched => fixed (492afabec)
- codex-plan r1 F7 full command in bus posts and .who can disclose arguments => fixed (492afabec)
- codex-plan r1 F8 O4 names four files but three were edited; tiers of steps 1 and 3 too low => fixed (492afabec)
- codex-diff r1: 10 findings
- codex-diff r1 F1 [blocker] a recipe skips its lease on any nonempty DEPLOY_HOLD_UNIT => fixed (30e57d757)
- codex-diff r1 F2 [blocker] a live unit name of another holder re-enters => rejected: a same-user lease, not a wall
- codex-diff r1 F3 [blocker] a bus label can carry part of an argument => fixed (30e57d757)
- codex-diff r1 F4 [blocker] a git or gh segment drops its command substitution => fixed (30e57d757)
- codex-diff r1 F5 [blocker] ctx-guard-adapter.test.sh is not in files: => fixed (118385f29)
- codex-diff r1 F6 the files gate misses the source of a rename => fixed (30e57d757)
- codex-diff r1 F7 two plans in one PR are checked against each other's scope => fixed (30e57d757)
- codex-diff r1 F8 an interrupted run posts no end => fixed (30e57d757)
- codex-diff r1 F9 fix-agenix-remote no longer fails fast => fixed (30e57d757)
- codex-diff r1 F10 the lease test accepts a line before the re-exec => fixed (30e57d757)
- codex-diff r2: 1 findings (GitHub PR review)
- codex-diff r2 F1 [blocker] a single & before a disruptive command is dropped with a git segment => fixed (61fc07f82)
