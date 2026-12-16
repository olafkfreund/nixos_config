---
status: draft
issue: 3769
spec: spec/2026-12-16-3769-approval-lanes.md
coders:
  3: "claude — independent: no Deps, and session-note.test.sh checks it alone while steps 1, 4 and 5 run"
tiers:
  1: "heavy — changes the plan-evidence CI gate that decides which plans may merge"
  2: "standard — policy and skill text across three files and over 40 lines, checked by evaluation and a fixture"
  3: "standard — new local script, skill and SessionStart hook, with a shell regression test"
  4: "heavy — new wrapper that decides allow or deny for every guard, and writes a log that must hold no secrets"
  5: "heavy — rewires the host guards, the context-mode adapter and the coder guard through the wrapper"
  6: "heavy — loosens the context-mode guard to accept file inside the run root"
reviewers:
  - "codex (plan) — agent-team plan review: steps 1, 4, 5 and 6 are heavy"
  - "codex (diff) — agent-team diff review by a fresh run, given only the plan, the diff and the reviewer contract"
files:
  - plan/2026-12-16-3769-approval-lanes.md
  - scripts/check_plan_evidence.py
  - scripts/test_check_plan_evidence.py
  - modules/programs/claude-code-managed-claude.md
  - home/development/claude-code-skills/artifact-workflow/SKILL.md
  - home/development/claude-code-skills/session-note/SKILL.md
  - home/development/claude-code-skills/default.nix
  - modules/programs/session-note.sh
  - modules/programs/session-note.test.sh
  - modules/programs/hook-log.sh
  - modules/programs/hook-log.test.sh
  - modules/programs/claude-code-managed.nix
  - modules/programs/ctx-guard-adapter.sh
  - modules/programs/ctx-guard-adapter.test.sh
  - Justfile
dependencies: []
---

# Plan: two approval lanes, one session per batch, and hooks that log instead of failing closed on a timeout

Approved decisions, carried from the intent and spec so this plan stands alone:

- **Two lanes.** A task whose steps are all `light` or `standard` writes one file, `plan/<slug>.md`, with
  `lane: single` in its frontmatter and three extra sections, `## Problem`, `## Proposed outcome` (`- **O1.**` …
  numbered from 1, the intent grammar) and `## Design` (the change, alternatives rejected in a line each, risks).
  It has no `spec:` field and no `intent/` or `spec/` file. It is committed as `docs(plan): draft <slug> (#<n>)`
  and approved by one commit, `docs(plan): approve <slug> (#<n>)`, which the existing approval lock already
  matches. Any `heavy` step, or a tier that is unclear before anything is written, means intent, spec and plan as
  today. The manager may propose dropping a heavy task to the single lane in its intent; only the owner decides,
  and the single-file plan then cites the intent. A single-lane plan that gains a heavy step fails CI.
- **Reviews stay.** The plan review runs unless every step is `light` with a check, the diff review always runs,
  and intent and spec drafts get no external review. "Never self-approve" is unchanged.
- **Old plans stay valid.** No `lane:` field means today's path. `lane:` on a plan for an issue below 3769 fails.
- **One session per batch.** A session covers the tasks the owner started together, until merged or handed back,
  with a day as the outer limit. At the end it writes a handoff note with the `session-note` skill (not named
  `handoff`, which already means "delegate a plan step"): at most 60 lines, in this order — what merged (PR
  numbers); what is open (branch, worktree, next gate and whose approval it waits on); runs and watchers still
  going, by id; owner decisions not yet in a committed file; traps not yet written back. No secret values, no
  environment, no transcript excerpts. It lives in `~/.local/state/session-notes/<repo>/<YYYY-MM-DD-HHMM>.md`
  (`<repo>` is the git top level's basename), is never committed, and the `startup|resume` SessionStart hook prints
  its path when a note under seven days old exists (timeout 5 s, fails open). No hook counts session age.
- **Hook blocks are logged.** A wrapper, `hook-log <name> <mode> <limit> <guard>`, runs a guard on the hook payload
  under `timeout <limit>`. Exit 0 allows and writes nothing. Exit 2 denies, passes stderr through, and logs `deny`.
  A timeout (124) or any other status logs `timeout` or `error`; in `closed` mode it denies with stderr
  `guard <name> timed out; blocked`, in `open` mode it allows with one stderr line saying the command ran unchecked.
  The log is `${XDG_STATE_HOME:-$HOME/.local/state}/claude-hooks/blocks.jsonl`, appended under `flock`, mode 0600,
  one `jq -nc` object per line: `{ts, host, hook, mode, outcome, exit, ms, program, cmd_sha256, reason, project}`.
  `program` is the command's first word, `cmd_sha256` hashes the full command, `reason` is the guard's first stderr
  line cut to 160 characters with token shapes replaced by `[redacted]` (`gh[pousr]_…`, `github_pat_…`, `sk-…`,
  `xox[abp]-…`, any run of 32 or more base64 or hex characters, and `NAME=value` where the name contains `TOKEN`,
  `SECRET`, `KEY`, `PASS` or `AUTH`), and `project` is the basename of `CLAUDE_PROJECT_DIR`. The command text and
  the environment are never written, and a failed append never fails the command.
- **Which guards fail closed** (owner decision): p510 deploy guard, shared-checkout guard, context-mode adapter and
  coder guard stay `closed`. The bus-announce guard is `open`: by its own comment, "a prompt, not a wall".
- **Limits.** The three `guardOn` guards: hook `timeout` 5 → 10, wrapper limit 8. The context-mode adapter already
  has hook `timeout = 15` (`claude-code-managed.nix` line 706, not 5 as the spec assumed): wrapper limit 13, hook
  timeout unchanged. The coder guard's installers use `timeout = 10` (Codex line 1243, agy
  `antigravity-config.nix`): wrapper limit 8.
- **The one-week review (O5).** `hook-log report [--since 7d]` prints counts by hook, outcome and reason and the ten
  most-blocked `cmd_sha256` with their `program`. Seven days after the deploy, the manager runs it on p620 and razer
  and posts one row per blocking rule on #3769; the owner decides fix, remove or keep, and fixes are a follow-up.
- **The context-mode contradiction is fixed now.** context-mode tells agents to use `ctx_execute` with `file`, and
  `ctx-guard-adapter.sh` refuses any `file`. The adapter accepts `file` when its real path lies inside the run root
  it already resolves; `file` outside the root, and any language but shell, stay refused. The policy says so in one
  line.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 light and standard tasks have one file and one approval; heavy tasks keep three | `python3 -I scripts/test_check_plan_evidence.py` single-lane cases (step 1); policy and skill text (step 2) | pre-merge |
| O2 both lanes keep the cross-provider plan and diff reviews; the checker accepts the one-file form and still enforces three files for heavy | step 1 heavy-tier and `spec:` fixtures fail; step 2 eval shows the review rules unchanged | pre-merge |
| O3 one session per batch, with a handoff note command | `bash modules/programs/session-note.test.sh` (step 3); the skill in the home build | pre-merge |
| O4 every hook block is logged; a timed-out guard denies unless it is the bus-announce guard | `bash modules/programs/hook-log.test.sh` (step 4); step 5 eval of the wired hooks | pre-merge |
| O5 after a week of the log, wrong blocks are fixed or removed, and the context-mode rules agree | `bash modules/programs/ctx-guard-adapter.test.sh` (step 6); `hook-log report --since 7d` on p620 and razer, decided on #3769 | post-merge |

## Steps

1. `scripts/check_plan_evidence.py`: the single-file lane.
   - `intent_ids` (line 348): move its `## Proposed outcome` parser into `outcome_ids(text)`; `intent_ids` keeps
     the spec → intent lookup and calls it. For `lane: single`, call `outcome_ids` on the plan's own text, with the
     same messages for a missing section or ids that are not O1..On.
   - `main` (line 662, where the frontmatter is validated): when `lane: single`, require `## Problem` and
     `## Design`, refuse a `spec:` field, refuse any `heavy` entry in `tiers:` with "a heavy step needs the intent,
     spec and plan lane", and refuse `lane:` when the issue number is below 3769. Any `lane:` value other than
     `single` fails.
   - `render` (line 597): for `lane: single`, link only `[Plan]` in the PR-body block.
   - `approval_commit` (line 123) and the undeclared-files rule are unchanged.
   - `scripts/test_check_plan_evidence.py`: fixtures for a passing single-lane plan (own outcomes, Done when,
     evidence); a heavy tier; a `spec:` field; no `## Proposed outcome`; `lane: single` on issue 3700; `lane: other`;
     `--pr-body` on a single-lane plan; and an existing three-file plan fixture unchanged.
   → verify by `python3 -I scripts/test_check_plan_evidence.py` (all pass).
   Red: `git stash` is denied here, so copy the unmodified script aside first
   (`git show HEAD:scripts/check_plan_evidence.py > /tmp/claude-1000/cpe-old.py`) and run the new failing-case
   fixtures against it: each of them passes there (wrongly), and the passing single-lane fixture fails there.
   Deps: none
   Traps: the approval lock reads the subject `docs(plan): approve <slug> (#<n>)`; do not change it. `git stash`
   is denied by hook. typos and markdownlint run on pre-push (MD013 ≤120, MD033 bare tags) for any `.md` fixture.
   Skills: artifact-workflow

2. Policy, skill and agent rules: describe both lanes.
   - `modules/programs/claude-code-managed-claude.md` lines 3-31 ("Artifact workflow"): the two lanes, the lane
     rule (any heavy or unclear tier: three files), the owner-decides drop, and the single-file form. Keep the
     exemption line, "Gates — never skip one, never self-approve", line 91's review rule and "Intent and spec drafts
     get no external review". Keep the sentence "The procedure and templates are in the `artifact-workflow` skill.
     Load it before writing any of these files." word for word (an `agent-rules.nix` marker, line 39).
   - The same file, in the part before `## Claude Code mechanics (Claude Code only)` (so Codex and agy get it): one
     bullet in "Team policy" that a session covers one batch with a day as the outer limit and ends with a
     `session-note`; and one line that context-mode's `ctx_execute` and `ctx_batch` run shell only, with `file`
     allowed inside the run root.
   - `home/development/claude-code-skills/artifact-workflow/SKILL.md`: the Stages table and rules (lines 18-30)
     describe both lanes; a "Single-file plan template" follows the plan template (after line 197), with the
     frontmatter and section order above; the Covered-plans list gains the `lane:` rules from step 1.
   → verify by `nix eval --raw .#nixosConfigurations.p620.config.environment.etc."claude-code/CLAUDE.md".source`
   then `grep -c 'lane: single'` on the result (≥ 1) and `grep -c 'diff review'` (unchanged from `HEAD`); and
   `nix eval .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.home.file --apply builtins.attrNames`
   evaluates (the `agent-rules.nix` asserts run there).
   Deps: 1 (the skill cites the checker's rules)
   Traps: the two `agent-rules.nix` markers (the mechanics heading and the "Load it" sentence) must stay exact, or
   evaluation fails by design. The "Working style" section sits after the mechanics heading and is Claude-only, so
   the session rule goes in Team policy. markdownlint MD013 ≤120; wrap `<slug>` and `<n>` in backticks (MD033).
   Skills: artifact-workflow

3. The handoff note: `session-note` script, skill and SessionStart hook.
   - `modules/programs/session-note.sh` (new): `session-note path [dir]` prints
     `${XDG_STATE_HOME:-$HOME/.local/state}/session-notes/<repo>/<YYYY-MM-DD-HHMM>.md` (creating the folder, mode
     0700); `session-note latest [dir]` prints the newest note's path if it is under seven days old, else nothing,
     always exit 0. `<repo>` is `basename "$(git -C "$dir" rev-parse --show-toplevel)"`, falling back to the dir's
     basename.
   - `modules/programs/claude-code-managed.nix`: `sessionNoteScript = pkgs.writeShellScriptBin "session-note" …`,
     added to `environment.systemPackages`; the `startup|resume` SessionStart entry (lines 819-823) gains a second
     hook `{ type = "command"; command = "${sessionNoteScript}/bin/session-note latest \"$CLAUDE_PROJECT_DIR\"";
     timeout = 5; }`.
   - `home/development/claude-code-skills/session-note/SKILL.md` (new): when to write a note (batch merged, a day
     passed), the five sections in order, the 60-line cap, the never-write list, and "get the path from
     `session-note path`".
   - `home/development/claude-code-skills/default.nix` near line 85:
     `session-note = { src = ./session-note; to = everyAgent; };`.
   - `modules/programs/session-note.test.sh` (new) and a line in the Justfile `test-guards` recipe (lines 175-190).
   → verify by `bash modules/programs/session-note.test.sh` in a temporary `XDG_STATE_HOME`: a note 4 days old is
   printed, one 8 days old is not, none prints nothing with exit 0, and `path` creates a 0700 folder.
   Deps: none
   Traps: the note holds private paths and is never committed. The hook must exit 0 on any error. typos spell check
   on the skill text.
   Skills: none

4. `hook-log`: the wrapper and its report.
   - `modules/programs/hook-log.sh` (new), behaviour exactly as in the summary above, plus
     `hook-log report [--since Nd]` reading only the log (counts by hook, outcome and reason; top ten `cmd_sha256`
     with `program`). The payload is read once from stdin and fed to the guard; `program` and `cmd_sha256` come from
     `.tool_input.command` (or the ctx unit's code) with `jq`. Redaction is one `sed -E` with the shapes listed
     above, applied before `jq -nc` writes the line.
   - `modules/programs/claude-code-managed.nix`: `hookLog = pkgs.writeShellScriptBin "hook-log"` with `jq`,
     `coreutils` and `util-linux` (`flock`) substituted the way `ctxGuardAdapter` substitutes `@jq@`; add to
     `environment.systemPackages` so the owner can run `hook-log report`.
   - `modules/programs/hook-log.test.sh` (new) with stub guards, and a line in the Justfile `test-guards` recipe:
     allow writes no line; deny writes a `deny` line and exits 2; a `sleep 20` guard with limit 2 denies in `closed`
     and allows in `open`, both writing `timeout`; a reason holding `ghp_` plus 36 characters is logged as
     `[redacted]`; no line contains the command text; the log file is mode 0600; an unwritable log still returns the
     guard's decision.
   → verify by `bash modules/programs/hook-log.test.sh`.
   Red: delete the redaction `sed` from a copy of `hook-log.sh` and point the test at it
   (`HOOK_LOG=/tmp/claude-1000/hook-log-nored.sh bash modules/programs/hook-log.test.sh`): the token case fails.
   Then the same with `open` treated as `closed`: the open-mode case fails.
   Deps: none
   Traps: the test writes payloads from a file, never as a typed command line: the bus guard matches words in
   command text. Never print the environment, even in a failing test. `writeShellScript` text: `''${` escapes only.
   Skills: none

5. Wire the guards through `hook-log`.
   - `guardOn` (`claude-code-managed.nix` line 684) takes `name`, `mode` and `script`; its hook becomes
     `command = "${hookLog}/bin/hook-log ${name} ${mode} 8 ${script}"; timeout = 10;`, `onFailure = "block"` kept.
     Callers (lines 713, 717, 721): `guardOn "bus-announce" "open" busAnnounceScript`,
     `guardOn "shared-checkout" "closed" sharedCheckoutGuardScript`, `guardOn "p510-deploy" "closed"
     deployGuardScript`.
   - `ctxGuardHooks` (line 701): `command = "${hookLog}/bin/hook-log ctx-adapter closed 13 ${ctxGuardAdapter}"`,
     `timeout = 15` kept.
   - The coder guard: the three `environment.etc."…/hooks/coder-guard".source` lines (1221, 1225, 1311) point at a
     `writeShellScript` that `exec`s `hook-log coder closed 8 <guard>`. First confirm each installer's hook timeout
     is at least 10 (Codex line 1243 and agy `antigravity-config.nix` show 10; read `agent-run.nix` and
     `agent-mcp.nix` for the Claude worker and record what they use in Evidence). If any is below 10, stop and
     record a deviation instead of wrapping it.
   → verify by
   `nix eval --raw .#nixosConfigurations.p620.config.environment.etc."claude-code/managed-settings.json".text`
   piped to `jq '[.hooks.PreToolUse[].hooks[].command | select(test("hook-log"))] | length'` = 4 (three guards and
   the ctx adapter, with every guard enabled on p620), then `just test-guards`.
   Red: the same `nix eval` and `jq` on the unmodified tree (`git show HEAD:…` copied into a scratch worktree made
   with `git worktree add --detach`) prints 0.
   Deps: 4
   Traps: a guard's own exit 2 must still deny (the wrapper passes it through); `onFailure = "block"` stays so a
   broken wrapper blocks. Codex and agy run the same host guards through their own hook files (line 1245 on): they
   are not rewired here.
   Skills: nixos-standards

6. `ctx-guard-adapter.sh`: accept `file` inside the run root.
   - Lines 21-30: drop `(.tool_input | has("file") | not)` from the shape check; after the run root is resolved
     (line 52), if `.tool_input.file` is set, resolve it with `realpath -m` and deny unless it equals the root or
     starts with `"$root/"`. `language` must still be `shell`.
   - `modules/programs/ctx-guard-adapter.test.sh`: cases for `file` inside the root (allowed), outside it and via a
     `..` path that leaves it (denied), and `language: python` (denied).
   → verify by `bash modules/programs/ctx-guard-adapter.test.sh`.
   Red: the new inside-the-root case run against the unmodified adapter (copied aside with `git show HEAD:…`) is
   denied.
   Deps: none
   Traps: a symlink inside the root pointing out of it must be denied: resolve before comparing. The test builds
   the real guards from p620's configuration unless `CTX_GUARD_*` are set (slow): set them.
   Skills: none

## Post-merge

1. Deploy to p620, then razer: only with no busy self-hosted runner and nothing queued
   (`gh api repos/olafkfreund/nixarchy/actions/runners`), and after an announcement on the agent bus. p510 is not
   deployed without the owner's OK.
2. On each host: `hook-log report` runs and prints nothing or real rows; a new Claude session in a repository with
   a fresh note prints its path.
3. On 2026-12-24 (seven days after the deploy), run `hook-log report --since 7d` on p620 and razer and post one row
   per blocking rule on #3769 for the owner to decide (O5). Tick O5 when every row is decided.

## Tests

- `python3 -I scripts/test_check_plan_evidence.py` → all pass (CI: `plan-gates.yml`).
- `just test-guards` → all pass, including `hook-log.test.sh`, `session-note.test.sh` and
  `ctx-guard-adapter.test.sh` (CI: `guard-tests.yml`).
- `nix eval` of p620's `claude-code/CLAUDE.md` and `managed-settings.json` as in steps 2 and 5.
- `nix build .#nixosConfigurations.p620.config.system.build.toplevel` and the same for razer, under the §6 gates.

## Rollback

Revert the merge commit and deploy. Plans written with `lane: single` in the meantime fail the reverted checker:
re-file them as three files, or keep the revert out until they merge. The log and notes are local state files and
can be deleted.

## Deviations

None yet.

## Evidence

## Review triage
