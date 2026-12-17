---
status: draft
issue: 3769
spec: spec/2026-12-16-3769-approval-lanes.md
tiers:
  1: "standard — new local script, skill and SessionStart hook, with a shell regression test"
  2: "heavy — new wrapper that decides allow or deny for every guard, and writes a log that must hold no secrets"
  3: "heavy — rewires the host guards, the context-mode adapter and the coder guard through the wrapper"
  4: "heavy — loosens the context-mode guard to accept file inside the run root"
reviewers:
  - "codex (plan) — agent-team plan review: steps 2, 3 and 4 are heavy"
  - "codex (diff) — agent-team diff review by a fresh run, given only the plan, the diff and the reviewer contract"
files:
  - plan/2026-12-16-3769-approval-lanes.md
  - modules/programs/claude-code-managed-claude.md  # one line: ctx_execute takes file inside the run root (step 4)
  - home/development/claude-code-skills/session-note/SKILL.md
  - home/development/claude-code-skills/default.nix
  - modules/programs/session-note.sh
  - modules/programs/session-note.test.sh
  - modules/programs/hook-log.sh
  - modules/programs/hook-log.test.sh
  - modules/programs/claude-code-managed.nix
  - modules/programs/ctx-guard-adapter.sh
  - modules/programs/ctx-guard-adapter.test.sh
  - modules/programs/claude-coder-guard.sh  # first stderr line (step 2)
  - modules/programs/claude-coder-guard.test.sh
  - modules/programs/agy-guard-adapter.test.sh  # deny, timeout and error through the wrapped guard (step 3)
  - modules/programs/agy-host-guard-adapter.test.sh
  - Justfile
dependencies: []
---

# Plan: one session per batch, and hooks that log instead of failing closed on a timeout (re-scoped)

This revision replaces the plan approved on 2026-12-16 (`4dc4cc2d3`). #3770 (from #3767, merged as `b22297a33`)
landed first: it gave every routine task one plan file and one approval (the old steps 1 and 2, outcomes O1 and O2)
and replaced the bus-announce guard's text matching with a host-lease check. What is left is the old steps 3 to 6,
renumbered 1 to 4 and re-targeted at today's `main`. Their first versions exist as tested, uncommitted work in
`/mnt/data/vmtest/nc-3769` and the patches `/mnt/data/vmtest/3769-step3.patch` and
`/mnt/data/vmtest/3769-steps-1-2-4-5-6.patch` (against `4dc4cc2d3`); the steps below say what changes on the way.

Approved decisions, carried from the intent and spec so this plan stands alone:

- **One session per batch.** A session covers the tasks the owner started together, until merged or handed back,
  with a day as the outer limit. At the end it writes a handoff note with the `session-note` skill (not named
  `handoff`, which already means "delegate a plan step"): at most 60 lines, in this order — what merged (PR
  numbers); what is open (branch, worktree, next gate and whose approval it waits on); runs and watchers still
  going, by id; owner decisions not yet in a committed file; traps not yet written back. No secret values, no
  environment, no transcript excerpts. It lives in `~/.local/state/session-notes/<repo>/<YYYY-MM-DD-HHMM>.md`, is
  never committed, and the `startup|resume` SessionStart hook prints its path when a note under seven days old
  exists (timeout 5 s, fails open). No hook counts session age.
- **Change from the first version:** `<repo>` is the basename of the parent of `git rev-parse --git-common-dir`
  (made absolute), not of `--show-toplevel`. A worktree's top level is `nixos-3769`, so a note written from a
  worktree would never be found from the main checkout or another worktree; the common git dir is shared by all.
  Outside a git repository, `<repo>` is the directory's basename.
- **Hook blocks are logged.** A wrapper, `hook-log <name> <mode> <limit> <guard>`, runs a guard on the hook payload
  under `timeout <limit>`. Exit 0 allows and writes nothing. Exit 2 denies, passes stderr through, and logs `deny`.
  A timeout (124) or any other status logs `timeout` or `error`; in `closed` mode it denies with stderr
  `guard <name> timed out; blocked`, in `open` mode it allows with one stderr line saying the command ran unchecked.
  The log is `${XDG_STATE_HOME:-$HOME/.local/state}/claude-hooks/blocks.jsonl`, appended under `flock`, mode 0600,
  one `jq -nc` object per line: `{ts, host, hook, mode, outcome, exit, ms, program, cmd_sha256, reason, project}`.
  `program` is the basename of the command's first word only when it matches `^[A-Za-z0-9._+-]{1,64}$` (else `?`),
  `cmd_sha256` hashes the full command, `reason` is the guard's first stderr line cut to 160 characters with token
  shapes replaced by `[redacted]` (`gh[pousr]_…`, `github_pat_…`, `sk-…`, `xox[abp]-…`, any run of 32 or more
  base64 or hex characters, and `NAME=value` where the name contains `TOKEN`, `SECRET`, `KEY`, `PASS` or `AUTH`),
  and `project` is the basename of `CLAUDE_PROJECT_DIR`. The command text and the environment are never written,
  and a failed append never fails the command.
- **A guard's first stderr line is its own text.** Redaction is a second layer, not the guarantee: every wrapped
  guard puts only guard-owned text on its first stderr line and caller-supplied text (arguments, recipe names, a
  nested guard's message) on later lines, which the user still sees but the log never stores. Three guards break
  this today: the shared-checkout guard's `deny(what)` (`claude-code-managed.nix` lines 478-528), the coder guard's
  `just $recipe` message (`claude-coder-guard.sh` around line 88) and the ctx adapter, which appends the refusing
  guard's stderr.
- **Which guards fail closed.** p510 deploy guard, shared-checkout guard, context-mode adapter and coder guard:
  `closed` (owner decision, 2026-12-16).
- **Proposed change to an owner decision — the owner decides by approving or editing this line:** the owner chose
  `open` for the bus-announce guard because it was "a prompt, not a wall". Since #3770 the same script
  (`busAnnounceScript`, lines 532 on) is a wall: it denies a raw disruptive command while another agent holds the
  host lease. This plan wires it `closed`, named `host-lease`: a lease guard that lets a command through on a
  timeout would let a deploy run into another agent's. Its work is one `flock -n` and a background post, so a
  timeout is rare, and every one is logged for the week's review.
- **Every registration of a guard is wrapped, for every provider (O4)**, through one wrapped script per guard,
  `logged <name> <mode> <limit> <script>` (a `writeShellScript` that `exec`s hook-log), wherever a hook runs it:
  Claude Code's settings (`guardOn`), the Claude coder agent's embedded hook (`coderAgent`'s `@guard@`, line 446),
  Codex's coder-guard and host-guard `/etc` sources (lines 1267-1276), and the guard paths substituted into the two
  agy adapters (`agyGuardScript`'s `@guard@`, line 433, and `agyHostGuardScript`'s `@guards@`, line 441). agy
  denies with exit 0 and a JSON body, so hook-log never wraps an adapter, only the guards inside it.
- **One registration stays unwrapped:** `/etc/claude-code/hooks/coder-guard` (line 1263), which herdr-team members
  run with a 5 s hook timeout, below hook-log's 8 s limit. Wrapping it would let Claude Code's own timeout fire
  first and lose the log line. It keeps today's behaviour.
- **Limits.** The three `guardOn` guards: hook `timeout` 5 → 10, wrapper limit 8. The context-mode adapter keeps
  hook `timeout = 15` (line 744): wrapper limit 13. Codex and agy installers use `timeout = 10`: wrapper limit 8 for
  the coder guard; inside the agy host adapter, which runs up to three guards in turn under one 10 s hook, each
  wrapped guard gets limit 3.
- **The one-week review (O5).** `hook-log report [--since 7d]` prints counts by hook, outcome and reason and the ten
  most-blocked `cmd_sha256` with their `program`. Seven days after each host's own deploy, the manager runs it on
  that host and posts one row per blocking rule on #3769; the owner decides fix, remove or keep. O5 is ticked only
  when every row is kept by the owner or its fix or removal has merged.
- **The context-mode contradiction is fixed now.** context-mode tells agents to use `ctx_execute` with `file`, and
  `ctx-guard-adapter.sh` refuses any `file`. The adapter accepts `file` when it is an absolute path whose real path
  (symlinks resolved) lies inside the run root it already resolves. A relative path is refused ("use an absolute
  path"), as are `file` outside the root, a path that fails to resolve, and any language but shell. The policy says
  so in one line.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 light and standard tasks have one file and one approval; heavy tasks keep three | delivered by #3770 (`b22297a33`) | pre-merge |
| O2 both lanes keep the cross-provider plan and diff reviews | delivered by #3770 (`b22297a33`) | pre-merge |
| O3 one session per batch, with a handoff note command | `bash modules/programs/session-note.test.sh` (step 1); the skill in the home build | pre-merge |
| O4 every hook block is logged; a timed-out guard denies (all wired guards are closed) | `bash modules/programs/hook-log.test.sh` incl. the leak test (step 2); step 3 builds of every registration, and the agy adapter tests | pre-merge |
| O5 after a week of the log, wrong blocks are fixed or removed, and the context-mode rules agree | `bash modules/programs/ctx-guard-adapter.test.sh` (step 4); `hook-log report --since 7d` on p620 and razer, decided on #3769 | post-merge |

## Steps

1. The handoff note: `session-note` script, skill and SessionStart hook.
   - Take `session-note.sh`, `session-note.test.sh`, `session-note/SKILL.md` and the `default.nix` line from
     `/mnt/data/vmtest/3769-step3.patch`.
   - `modules/programs/session-note.sh`: `session-note path [dir]` prints
     `${XDG_STATE_HOME:-$HOME/.local/state}/session-notes/<repo>/<YYYY-MM-DD-HHMM>.md` (creating the folder, mode
     0700); `session-note latest [dir]` prints the newest note's path if it is under seven days old, else nothing,
     always exit 0. `<repo>` as in the summary: the common git dir's parent, not the top level.
   - `modules/programs/claude-code-managed.nix`: `sessionNoteScript = pkgs.writeShellScriptBin "session-note" …`,
     added to `environment.systemPackages` (line 1246); the `startup|resume` SessionStart entry (around line 859)
     gains `{ type = "command"; command = "${sessionNoteScript}/bin/session-note latest \"$CLAUDE_PROJECT_DIR\"";
     timeout = 5; }`.
   - `home/development/claude-code-skills/default.nix` after line 85:
     `session-note = { src = ./session-note; to = everyAgent; };`.
   - `session-note.test.sh` gains a worktree case: a note written from a `git worktree add` checkout is found by
     `latest` from the main checkout, and the other way round. Add it to the Justfile `test-guards` recipe
     (lines 175-194).
   → verify by `bash modules/programs/session-note.test.sh`: a 4-day note is printed, an 8-day one is not, none prints
   nothing with exit 0, `path` makes a 0700 folder, and the worktree case passes. Red: the worktree case run against
   the patch's `--show-toplevel` version fails. Then `nix eval` of p620's home files lists
   `.claude/skills/session-note/SKILL.md`, and `jq` on the built `managed-settings.json` finds the
   `session-note latest` command under the `startup|resume` matcher.
   Deps: none
   Traps: the note holds private paths and is never committed. The hook must exit 0 on any error.
   Skills: none

2. `hook-log`: the wrapper, its report, and guard-owned first lines.
   - Take `hook-log.sh` and `hook-log.test.sh` from `/mnt/data/vmtest/nc-3769/modules/programs/` (22 cases,
     3 red proofs there), and the first-stderr-line changes to the shared-checkout guard, `claude-coder-guard.sh`
     and the ctx adapter from `3769-steps-1-2-4-5-6.patch`, applied to today's lines.
   - `modules/programs/claude-code-managed.nix`: `hookLog = pkgs.writeShellScriptBin "hook-log"` with `jq`,
     `coreutils`, `gnused` and `util-linux` (`flock`) substituted as `@jq@` etc.; add it to
     `environment.systemPackages`.
   - The leak test: drive each closed guard with a command that trips it and carries the marker `ZQXV7` plus a digit
     in its arguments, recipe name or nested message; the marker appears nowhere in `blocks.jsonl` nor in
     `hook-log report`. The test includes the `host-lease` guard with a held lease (a test lock file).
   → verify by `bash modules/programs/hook-log.test.sh`. Red: with the redaction `sed` removed from a copy
   (`HOOK_LOG=<copy> bash modules/programs/hook-log.test.sh`), the token case fails; with `open` treated as
   `closed`, the open-mode case fails; against the unmodified shared-checkout guard and ctx adapter, the leak test
   fails naming the marker.
   Deps: none
   Traps: test payloads come from files, never typed command lines (the lease guard reads command words). Never
   print the environment, even in a failing test. `writeShellScript` text: `''${` escapes only.
   Skills: none

3. Wire the guards through `hook-log`.
   - `guardOn` (line 722) takes `name`, `mode` and `script`; its hook becomes
     `command = "${hookLog}/bin/hook-log ${name} ${mode} 8 ${script}"; timeout = 10;`, `onFailure = "block"` kept.
     Callers (lines 751, 755, 759): `guardOn "host-lease" "closed" busAnnounceScript`,
     `guardOn "shared-checkout" "closed" sharedCheckoutGuardScript`,
     `guardOn "p510-deploy" "closed" deployGuardScript`.
   - `ctxGuardHooks` (line 738): `command = "${hookLog}/bin/hook-log ctx-adapter closed 13 ${ctxGuardAdapter}"`,
     `timeout = 15` kept.
   - `logged = name: mode: limit: script: …` and its uses: `coderAgent`'s `@guard@` (`logged "coder" "closed" 8`);
     `etc."codex/hooks/coder-guard"` and the three Codex host-guard sources (lines 1267-1276, limit 8);
     `agyGuardScript`'s `@guard@` (limit 8); a new `agyHostGuards` list, the three host guards each
     `logged … 3`, passed to `agyHostGuardScript`'s `@guards@` (line 441). `hostGuards` itself stays as it is for
     the ctx adapter (line 736), which runs the bare guards under its own wrapper. Line 1263 stays unwrapped.
   - First confirm the Codex hook timeouts (around line 1286) and agy's (`antigravity-config.nix`) are at least 10,
     and record them in Evidence; if any is below 10, stop and record a deviation instead of wrapping it.
   → verify by building each registration for p620 and asserting with `jq` on the built `managed-settings.json` the
   exact PreToolUse command set: `hook-log host-lease closed 8 …`, `hook-log shared-checkout closed 8 …`,
   `hook-log p510-deploy closed 8 …` (each `timeout` 10, `onFailure` "block") and `hook-log ctx-adapter closed 13 …`
   (`timeout` 15), and no guard command without `hook-log`. The built `coder.md` hook is a `logged-coder` script;
   each Codex `/etc` source `exec`s hook-log with the expected name, mode and limit; `grep -c 'logged-'` is 1 on
   `agy-coder-guard` and 3 on `agy-host-guard`. Then `just test-guards`, whose agy adapter tests drive a deny, a
   timeout and a guard error through the wrapped guards and assert each JSON decision and a logged line. Red: the
   same assertions on today's `main` fail naming the unwrapped guards, and the agy `grep -c` prints 0.
   Deps: 2
   Traps: a guard's own exit 2 must still deny; `onFailure = "block"` stays so a broken wrapper blocks. Never wrap an
   agy adapter itself. The lease guard posts to the bus in the background: wrapping must not wait for that post.
   Skills: nixos-standards

4. `ctx-guard-adapter.sh`: accept `file` inside the run root.
   - Lines 21-30: drop `(.tool_input | has("file") | not)` from the shape check; after the run root is resolved
     (line 53 on), if `.tool_input.file` is set: deny a relative path ("use an absolute path"); resolve an absolute
     one with `realpath -e` and deny on failure; deny unless the result equals the root or starts with `"$root/"`.
     `language` must still be `shell`.
   - `modules/programs/claude-code-managed-claude.md`: one line saying `ctx_execute` takes an absolute `file` inside
     the project and only `shell`.
   - `ctx-guard-adapter.test.sh` (31 cases in the saved work), run with a working directory other than the run root:
     an absolute `file` inside the root (allowed); outside it, via `..`, and via a symlink in the root pointing out
     (denied); a relative path (denied); a missing path (denied); `language: python` (denied).
   → verify by `bash modules/programs/ctx-guard-adapter.test.sh`. Red: the inside-the-root case against today's
   adapter (`git show origin/main:modules/programs/ctx-guard-adapter.sh` copied aside) is denied; the saved work never
   ran this red proof.
   Deps: none
   Traps: resolve before comparing, so a symlink out of the root is denied. Set the `CTX_GUARD_*` variables, or the
   test builds the real guards from p620's configuration (slow).
   Skills: none

## Post-merge

1. Deploy with `just quick-deploy p620`, then `just deploy-via-p620 razer`. p510 is not deployed without the owner's
   OK.
2. On each host: `hook-log report` runs and prints nothing or real rows; a new Claude session in a repository with a
   fresh note prints its path, from the main checkout and from a worktree.
3. Seven days after each host's own deploy (dates recorded in Evidence), run `hook-log report --since 7d` there and
   post one row per blocking rule on #3769 for the owner (O5). Tick O5 only when every row is kept or its fix or
   removal has merged, each linked.

## Tests

- `just test-guards` → all pass, including `hook-log.test.sh`, `session-note.test.sh` and
  `ctx-guard-adapter.test.sh` (CI: `guard-tests.yml`).
- The `jq` assertions on p620's built `managed-settings.json`, `coder.md` and adapters, as in step 3.
- `just test-host p620` and `just test-host razer` → exit 0.

## Rollback

Revert the merge commit and deploy. The log and notes are local state files and can be deleted.

## Deviations

None yet.

## Evidence

## Review triage
