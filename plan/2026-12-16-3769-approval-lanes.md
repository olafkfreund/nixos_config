---
status: approved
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
  - modules/programs/claude-coder-guard.sh  # first stderr line (step 4)
  - modules/programs/claude-coder-guard.test.sh
  - modules/programs/agy-guard-adapter.test.sh  # deny, timeout and error through the wrapped guard (step 5)
  - modules/programs/agy-host-guard-adapter.test.sh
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
  `program` is the basename of the command's first word only when it matches `^[A-Za-z0-9._+-]{1,64}$` (an
  assignment, a quoted string or anything else is logged as `?`), `cmd_sha256` hashes the full command, `reason` is
  the guard's first stderr line cut to 160 characters with token shapes replaced by `[redacted]` (`gh[pousr]_…`,
  `github_pat_…`, `sk-…`, `xox[abp]-…`, any run of 32 or more base64 or hex characters, and `NAME=value` where the
  name contains `TOKEN`, `SECRET`, `KEY`, `PASS` or `AUTH`), and `project` is the basename of
  `CLAUDE_PROJECT_DIR`. The command text and the environment are never written, and a failed append never fails
  the command.
- **A guard's first stderr line is its own text.** Redaction is a second layer, not the guarantee: every guard that
  hook-log wraps puts only guard-owned text (the rule, a fixed program name) on its first stderr line and any
  caller-supplied text (arguments, recipe names, a nested guard's message) on later lines, which the user still
  sees but the log never stores. Today three guards break this: the shared-checkout guard (`deny("git checkout " +
  …)`, `claude-code-managed.nix` lines 478-528), the coder guard's `just $recipe` message
  (`claude-coder-guard.sh` line 94) and the ctx adapter, which appends the refusing guard's stderr (line 72).
- **Which guards fail closed** (owner decision): p510 deploy guard, shared-checkout guard, context-mode adapter and
  coder guard stay `closed`. The bus-announce guard is `open`: by its own comment, "a prompt, not a wall".
- **Every registration of a guard is wrapped, for every provider (O4).** One wrapped script per guard,
  `logged <name> <mode> <limit> <script>` (a `writeShellScript` that `exec`s hook-log), replaces the bare script
  wherever a hook runs it: Claude Code's settings, the Claude coder agent's embedded hook (`coderAgent`'s `@guard@`,
  line 446), the three coder-guard `/etc` sources (lines 1221, 1225, 1311), Codex's host-guard `/etc` sources (line
  1226 on), and the guard paths substituted into the two agy adapters (`agyGuardScript`'s `@guard@`, line 433, and
  `agyHostGuardScript`'s `@guards@`, line 441). agy denies with exit 0 and a JSON body (`agy-guard-adapter.sh`
  line 31), so hook-log never wraps an adapter: it wraps the guards *inside* it, which speak exit 2, and the adapter
  still translates their result into agy's JSON.
- **Limits.** The three `guardOn` guards: hook `timeout` 5 → 10, wrapper limit 8. The context-mode adapter already
  has hook `timeout = 15` (`claude-code-managed.nix` line 706, not 5 as the spec assumed): wrapper limit 13, hook
  timeout unchanged. The coder guard's installers use `timeout = 10` (Codex line 1243, agy
  `antigravity-config.nix`): wrapper limit 8. Inside the agy host adapter, which runs up to three guards in turn
  under one 10 s hook, each wrapped guard gets limit 3.
- **The one-week review (O5).** `hook-log report [--since 7d]` prints counts by hook, outcome and reason and the ten
  most-blocked `cmd_sha256` with their `program`. Seven days after each host's own deploy, the manager runs it on
  that host and posts one row per blocking rule on #3769; the owner decides fix, remove or keep. O5 is ticked only
  when every row is either kept by the owner or its fix or removal has merged (linked PR), as the intent requires.
- **The context-mode contradiction is fixed now.** context-mode tells agents to use `ctx_execute` with `file`, and
  `ctx-guard-adapter.sh` refuses any `file`. The adapter accepts `file` when it is an absolute path whose real path
  (symlinks resolved) lies inside the run root it already resolves. A relative path is refused with "use an
  absolute path": the hook's working directory is not the executor's, so a relative path cannot be checked against
  the object the executor opens. `file` outside the root, a path that fails to resolve, and any language but shell
  stay refused. The policy says so in one line.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 light and standard tasks have one file and one approval; heavy tasks keep three | `python3 -I scripts/test_check_plan_evidence.py` single-lane cases (step 1); policy and skill text (step 2) | pre-merge |
| O2 both lanes keep the cross-provider plan and diff reviews; the checker accepts the one-file form and still enforces three files for heavy | step 1 heavy-tier and `spec:` fixtures fail; step 2 eval shows the review rules unchanged | pre-merge |
| O3 one session per batch, with a handoff note command | `bash modules/programs/session-note.test.sh` (step 3); the skill in the home build | pre-merge |
| O4 every hook block is logged; a timed-out guard denies unless it is the bus-announce guard | `bash modules/programs/hook-log.test.sh` incl. the leak test (step 4); step 5 builds of every registration for Claude Code, Codex and agy, and the agy adapter tests | pre-merge |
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
     `--pr-body` on a single-lane plan; and an existing three-file plan fixture unchanged. Each negative fixture
     asserts its own diagnostic text (the heavy-tier message, "refuse spec:", the missing-section message, the
     issue-number message, the unknown-lane message), not only a non-zero exit, because the old checker already
     fails every plan without `spec:` (line 350) for a different reason.
   → verify by `python3 -I scripts/test_check_plan_evidence.py` (all pass).
   Red: `git stash` is denied here, so copy the unmodified script aside first
   (`git show HEAD:scripts/check_plan_evidence.py > /tmp/claude-1000/cpe-old.py`) and run the fixtures against it:
   the valid single-lane fixture fails there with "missing spec: field" (the red that matters), and each negative
   fixture fails there without its new diagnostic, so its message assertion fails.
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
   → verify by building all three generated policies, with `c=.#nixosConfigurations.p620.config` and the dotted
   names shell-quoted: `nix build --no-link --print-out-paths "$c"'.environment.etc."claude-code/CLAUDE.md".source'`,
   then `"$c"'.home-manager.users.olafkfreund.home.file.".codex/AGENTS.md".source'` and `".gemini/AGENTS.md"`.
   In each: `grep -c 'lane: single'` ≥ 1; `grep -F` finds the session-per-batch bullet and the ctx shell-only line
   (Codex and agy files included, which proves they sit before the mechanics heading); and `grep -F` finds the
   plan-review sentence and the diff-review sentence word for word as at `HEAD` (copied from `git show HEAD:…`
   into the check), not a count. The build itself runs the `agent-rules.nix` asserts.
   Deps: 1 (the skill cites the checker's rules)
   Traps: the two `agent-rules.nix` markers (the mechanics heading and the "Load it" sentence) must stay exact, or
   evaluation fails by design. `agent-rules.nix` line 64 refuses a Codex `AGENTS.md` over 32 KiB: the added text
   must fit, so state each rule in a line and leave the template in the skill. The "Working style" section sits
   after the mechanics heading and is Claude-only, so the session rule goes in Team policy.
   markdownlint MD013 ≤120; wrap `<slug>` and `<n>` in backticks (MD033).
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
   printed, one 8 days old is not, none prints nothing with exit 0, and `path` creates a 0700 folder. Then the
   installed parts: `nix eval '.#nixosConfigurations.p620.config.home-manager.users.olafkfreund.home.file'
   --apply builtins.attrNames` lists `.claude/skills/session-note/SKILL.md` and
   `.agents/skills/session-note/SKILL.md`, and `jq` on the built `managed-settings.json` (step 5's build) finds a
   `session-note latest` command in the `SessionStart` entry whose matcher is `startup|resume`.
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
   - The guards' first stderr lines (summary above): the shared-checkout guard's `deny(what)` prints a fixed rule
     line ("BLOCKED by managed-settings shared-checkout guard: a branch change in the shared checkout") and `what`
     on the next line; the coder guard's `just` case prints "a just recipe that deploys a host" with the recipe on
     the next line; the ctx adapter's refusal line ends at `refused by <guard> (exit <rc>)` with the guard's own
     stderr on the following lines.
   - `modules/programs/hook-log.test.sh` (new) with stub guards, and a line in the Justfile `test-guards` recipe:
     allow writes no line; deny writes a `deny` line and exits 2; a `sleep 20` guard with limit 2 denies in `closed`
     and allows in `open`, both writing `timeout`; a reason holding `ghp_` plus 36 characters is logged as
     `[redacted]`; a first word of `TOKEN=x`, of a quoted string and of a 200-character word each logs `program`
     as `?`; no line contains the command text; the log file is mode 0600; an unwritable log still returns the
     guard's decision. Payloads come in each provider's shape: Claude Code's, Codex's and the agy adapters'
     translated payload.
   - A leak test over the real guards, in the same file: each closed guard is driven with a command that trips it
     and carries a short synthetic marker (`ZQXV7` plus a digit, nothing shaped like a token, so redaction cannot
     be what removes it) in its arguments, recipe name or nested message. The marker must appear nowhere in
     `blocks.jsonl` nor in `hook-log report` output.
   → verify by `bash modules/programs/hook-log.test.sh`.
   Red: delete the redaction `sed` from a copy of `hook-log.sh` and point the test at it
   (`HOOK_LOG=/tmp/claude-1000/hook-log-nored.sh bash modules/programs/hook-log.test.sh`): the token case fails.
   Then the same with `open` treated as `closed`: the open-mode case fails. Then the unmodified shared-checkout
   guard and ctx adapter (copied aside with `git show HEAD:…`): the leak test fails, naming the marker.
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
   - `logged = name: mode: limit: script: pkgs.writeShellScript "logged-${name}" "exec ${hookLog}/bin/hook-log
     ${name} ${mode} ${toString limit} ${script}"`, and every registration uses it (summary above): `coderAgent`'s
     `@guard@`; the coder-guard `/etc` sources at lines 1221 and 1225 (`logged "coder" "closed" 8 …` of
     `coderGuardScript` and `codexGuardScript`); Codex's host-guard `/etc` sources from line 1226 on; and inside
     the agy adapters, `agyGuardScript`'s `@guard@` (limit 8) and `hostGuards`'s three paths as passed to
     `agyHostGuardScript`'s `@guards@` (limit 3 each). Line 1311 keeps sourcing the agy adapter itself, unwrapped.
     First confirm each installer's hook timeout is at least 10 (Codex line 1243 and agy `antigravity-config.nix`
     show 10; read `agent-run.nix` and `agent-mcp.nix` for the Claude worker and record what they use in Evidence).
     If any is below 10, stop and record a deviation instead of wrapping it.
   → verify by building each effective registration, with the dotted names shell-quoted:
     - `nix build --no-link --print-out-paths "$c"'.environment.etc."claude-code/managed-settings.json".source'`
       (`c` as in step 2), then `jq`
       asserting the exact set of PreToolUse commands: `hook-log bus-announce open 8 …`,
       `hook-log shared-checkout closed 8 …`, `hook-log p510-deploy closed 8 …` (each with `timeout` 10 and
       `onFailure` "block") and `hook-log ctx-adapter closed 13 …` (`timeout` 15), and no guard command without
       `hook-log`. A destructive guard wired `open` fails this, which a count would not.
     - The built `coder.md` (`etc."claude-code/.claude/agents/coder.md".source`): its hook command is a
       `logged-coder` script. `cat` each `/etc` coder-guard and Codex host-guard source: each `exec`s hook-log
       with the expected name, mode and limit.
     - The built agy adapters: `grep -c 'logged-'` on `agy-coder-guard` = 1 and on `agy-host-guard` = 3.
     - Then `just test-guards`, which drives the real agy adapters with a deny, a timeout and a guard error and
       asserts each one's JSON decision and a logged line.
   Red: the same builds and `jq` on the unmodified tree (`git show HEAD:…` copied into a scratch worktree made
   with `git worktree add --detach`): the command-set assertion fails naming the unwrapped guards, and the agy
   `grep -c` prints 0.
   Deps: 4
   Traps: a guard's own exit 2 must still deny (the wrapper passes it through); `onFailure = "block"` stays so a
   broken wrapper blocks. Never wrap an agy adapter itself: it denies with exit 0 and JSON, which hook-log would
   read as an allow and log nothing.
   Skills: nixos-standards

6. `ctx-guard-adapter.sh`: accept `file` inside the run root.
   - Lines 21-30: drop `(.tool_input | has("file") | not)` from the shape check; after the run root is resolved
     (line 52), if `.tool_input.file` is set: deny a relative path ("use an absolute path"); resolve an absolute
     one with `realpath -e` (symlinks followed, must exist) and deny on failure; deny unless the result equals the
     root or starts with `"$root/"`. `language` must still be `shell`.
   - `modules/programs/ctx-guard-adapter.test.sh`, run with the test's working directory different from the run
     root: an absolute `file` inside the root (allowed); outside it, via a `..` path that leaves it, and via a
     symlink inside the root that points out of it (denied); a relative path (denied, even one that would resolve
     inside the root from the hook's directory); a path that does not exist (denied); `language: python`
     (denied).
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
3. Seven days after each host's own deploy (dates recorded in Evidence at deploy time), run
   `hook-log report --since 7d` on that host and post one row per blocking rule on #3769 for the owner to decide
   (O5). Tick O5 only when every row is kept by the owner or its fix or removal has merged, each linked.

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

- codex-plan r1: 8 findings
- codex-plan r1 F1 [blocker] step 5 wraps the agy adapter, which denies with exit 0 and JSON, so its denials would
  go unlogged => fixed (summary "Every registration of a guard is wrapped"; step 5 wraps the guards inside the agy
  adapters and tests deny, timeout and error through them)
- codex-plan r1 F2 [blocker] the log can keep caller text: `program` is an unfiltered first word and guard reasons
  carry caller arguments => fixed (summary "A guard's first stderr line is its own text" and the `program` rule;
  step 4 moves caller text off three guards' first lines and adds a leak test with a synthetic marker)
- codex-plan r1 F3 [blocker] the coder agent's embedded hook, Codex's host guards and the agy host adapter bypass the
  wrapper => fixed (step 5 wraps every registration and verifies each one built)
- codex-plan r1 F4 [blocker] relative `file` paths resolve against the hook's directory, not the executor's =>
  fixed (summary and step 6: relative paths refused, `realpath -e`, tests with a different working directory, an
  outward symlink and a missing path)
- codex-plan r1 F5 [blocker] step 5 queries `.text` of a `.source` file, unquoted, and a count of four passes a
  destructive guard wired open => fixed (step 5 builds the `.source` with shell quoting and asserts the exact
  command set with name, mode, limit, timeout and onFailure)
- codex-plan r1 F6 the old checker already fails every negative fixture, so the stated red cannot happen => fixed
  (step 1 asserts each diagnostic; the red is the valid single-lane fixture failing on the old checker)
- codex-plan r1 F7 steps 2 and 3 do not check the generated Codex and agy policies or the installed skill and hook =>
  fixed (step 2 builds all three policies and greps the exact review sentences; step 3 checks the home files and
  the SessionStart registration)
- codex-plan r1 F8 O5 could close on decisions before any fix, on a date fixed before deployment => fixed (summary
  and Post-merge 3: seven days after each host's deploy; ticked only when each row is kept or its fix merged)
