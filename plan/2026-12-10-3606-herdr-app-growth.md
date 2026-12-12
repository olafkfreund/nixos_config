---
status: approved
issue: 3606
spec: spec/2026-12-10-3606-herdr-app-growth.md
tiers:
  1: "light — one manual step, the upstream report draft as an issue comment; no file change"
  2: "light — reviewer's tracker interval 250 → 1000 ms, one line, herdr-app check"
  3: "standard — plan-progress and actions ticks to 2.5 s, checks every second tick; tests and herdr-app check"
  4: "heavy — a user timer that restarts the owner's app unattended; the guards are the critical invariant"
  5: "light — docs: herdr.md section and the AGENTS.md unit exception"
  6: "standard — a cancelled watch in plan-progress; proven by the slot probe, node test and herdr-app check"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review, a provider other than Claude, which implements every step"
files:
  - home/development/herdr-app/mods/reviewer/main.js
  - home/development/herdr-app/mods/plan-progress/main.js
  - home/development/herdr-app/mods/plan-progress/NIXOS.md
  - home/development/herdr-app/mods/actions/main.js
  - home/development/herdr-app/mods/actions/NIXOS.md
  - home/development/herdr-app.nix
  - home/development/herdr-app/trim.sh
  - home/development/herdr-app/trim-test.sh
  - spec/2026-12-10-3606-herdr-app-growth.md   # amended after the plan review (idle source, tick), re-approved
  - docs/applications/herdr.md
  - AGENTS.md
  - plan/2026-12-10-3606-herdr-app-growth.md
dependencies: []
---

# Plan: stop herdr-app slowing down as it runs

Approved decisions, carried from the spec:

- **D1. Cause (O1).** herdr-app 0.1.21's script timer runtime leaks. A bare 250 ms `cx.timer.every` that only counts
  grows a window about 15 MB a minute at about 6% CPU. With no timer mods, a window stays flat at about 2% CPU. A mod
  hot reload also strands old timers (`herdr-app check` warns of it). Upstream mods are not edited.
- **D2. Upstream report.** A draft report goes on the issue as a comment:
  - the two probe `main.js` files;
  - the layout change that loads the probe;
  - the measurement table;
  - the version;
  - the stranded-timer warning.

  The owner sends it with `herdr-app feedback` and discards the stray `--help` draft.
- **D3. Fewer ticks in our mods.**
  - `reviewer`'s turn tracker: 250 → 1000 ms.
  - `plan-progress` and `actions`: their 1 s ticks become 2.5 s (`TICK = 2500`). The 5 s checks become every
    second tick (`% 2`), so they stay at 5 s:
    - plan-progress: a refresh every 5 s, and a focus change caught within 2.5 s;
    - actions: a branch read every 5 s, the time-based 10, 60 and 300 s intervals unchanged, and focus and opening
      caught within 2.5 s.

    The #3605 run viewer's own 1 s tick, only while its dialog is open, is not changed.
- **D4. Guarded restart (the stopgap).**
  - Options in `home/development/herdr-app.nix`, declared at module scope as `options.programs.herdrApp.trim`:
    - `enable`, default true; it applies only where `programs.herdrSkill.enable` is set;
    - `maxRssMB`, default 400;
    - `interval`, default `"5min"`.

    There is no idle-time option: the idle source is fixed at 15 minutes.
  - The script is `home/development/herdr-app/trim.sh`, packaged with `pkgs.writeShellApplication` (`text` from the
    file) as `herdr-app-trim`. A oneshot user service `herdr-app-trim` runs it. The timer has `Timer.OnBootSec` and
    `Timer.OnUnitActiveSec` = `interval`, and `Install.WantedBy = [ "timers.target" ]`. These are Home Manager
    `Unit`/`Service`/`Timer`/`Install` sections, as in `home/shell/gogcli/default.nix:186`.
  - Inputs, each overridable by an environment variable so the test can point them at fixtures:
    - `TRIM_HOME`, default `$HOME/.config/herdr-app`;
    - `TRIM_IDLE_DIR`, default `/run/guarded-upgrade-idle`;
    - `TRIM_PROC`, default `/proc`;
    - `TRIM_MAX_MB`, default from the option.

    Every `herdr-app` call runs with `HERDR_APP_HOME="$TRIM_HOME"` under `timeout 5`.
  - The guards, in order. A failed guard logs one `skip: <reason>` line and exits 0:
    1. **Window.** Exactly one pid listens on `$TRIM_HOME/herdr-app.sock` (`ss -xlpH`). None or several:
       `skip: no single herdr-app window`.
    2. **Size.** `VmRSS` in `$TRIM_PROC/<pid>/status` is over `TRIM_MAX_MB`. Otherwise: `skip: rss <n> MB`.
    3. **Idle.** All of these hold, else `skip: not idle (<why>)`:
       - `$TRIM_IDLE_DIR/<uid>` exists and parses with `jq`;
       - its `status` is `idle`;
       - `now - at <= 120`;
       - its `session` equals `reported_session` and the owner's current graphical session
         (`loginctl show-user <uid> -p Display --value`).
    4. **No overlay.** `herdr-app status` exits 0 within 5 s, and `jq -e '.overlays == []'` succeeds. Anything else:
       `skip: overlay open or status unknown`.
    1b. **Broken window.** If `herdr-app status` exits 0 within 5 s and
       `jq -e '[.errors[]? | strings | select(test("outstanding host task limit"))] | length > 0'` succeeds, skip
       guards 2-4: the window is already failing (#3606, 2026-12-11). Guard 5 checks only the pid, and the log line
       is `restart: host task limit pid <pid>`.
    5. **Same window, still idle.** The listener pid is unchanged, and guard 3 still holds, just before the restart.
       Otherwise: `skip: changed before restart`.
  - All clear: it logs `restart: rss <n> MB pid <pid>` and runs `herdr-app do app.restart` (same `HERDR_APP_HOME`),
    unless `--dry-run`, which logs `would restart: rss <n> MB pid <pid>` instead. Terminals keep running.
  - The option description says it is a stopgap until upstream fixes the timer leak, and names #3606.
- **D5. Limit, stated in the docs.** Long active use with no 15-minute idle gap can pass 400 MB. Only the upstream fix
  removes that case.
- **D6. Unit exception.** `herdr-app-trim` is a user unit that must act on the owner's own app, like
  `hc-core-ensure`. AGENTS.md rule 2 gets it in the exception list, pointing at `docs/applications/herdr.md`.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the code that makes herdr-app grow is identified, with measurements per mod | step 1 issue comment with the table and probe | pre-merge |
| O2 under 20% CPU and 400 MB after 2 hours of normal use, no steady upward trend | Post-merge 2: 2 h of samples plus the trim journal | post-merge |
| O3 no noticeable typing lag after 2 hours (owner's check) | the owner's report | post-merge |
| O4 the fix is on p620 and razer, and on p510 with the owner's go | builds, deploys, list-timers per host | post-merge |

## Steps

1. Issue #3606 comment: the D2 report draft, with the probe sources and the measurement table, written to a file and
   posted with `gh issue comment 3606 --body-file`. No repo file changes.
   - Verify: the URL `gh issue comment` prints is the evidence. Then
     `gh api <that comment's API URL> --jq .body | grep -c 'cx.timer.every(250'` → 2 (both probe sources are
     present), and the same body has the measurement table header.
   - After the owner sends the upstream report, its link goes on the issue (a post-merge item).
   Deps: none
   Traps: the bus guard matches prose, so post with `--body-file`.
2. `home/development/herdr-app/mods/reviewer/main.js:181`: `cx.timer.every(250, …)` becomes `cx.timer.every(1000, …)`.
   The comment above it says why (#3606).
   - Verify: `herdr-app check home/development/herdr-app/mods/reviewer` → check passed.
   Deps: none
   Traps: the turn edge tracker only compares states between ticks, so no other change is needed.
3. Slower ticks in plan-progress and actions:
   - `plan-progress/main.js:24-30`: `cx.timer.every(2500, …)`, and `onTick` refreshes on a focus change or when
     `++this.tick % 2 === 0` (was `% 5`). Update the comment ("every 2.5 s … every second tick, 5 s") and state the
     tick in `plan-progress/NIXOS.md`.
   - `actions/main.js:37-48`: `cx.timer.every(2500, …)` and the branch check on `++this.tick % 2 === 0` (was `% 5`).
     The interval rule stays time-based. Update the comment and the polling text in `actions/NIXOS.md` (focus caught
     within 2.5 s).
   - Verify:
     - `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok;
     - `node home/development/herdr-app/mods/actions/test.mjs` → ok;
     - `herdr-app check` on both mod folders → check passed.
   Deps: none
   Traps:
   - #3605 also edits `actions/main.js` (init and render). Whichever merges second resolves the conflict by keeping
     both changes; the run viewer's own 1 s timer stays.
   - The `% 2` cadence is a tick count, so a refresh that resets `this.tick` (actions `refresh`, plan-progress on a
     new focus key) restarts the 5 s count, as `% 5` did before.
4. The trim, per D4:
   - `home/development/herdr-app/trim.sh` (new): the script.
   - `home/development/herdr-app/trim-test.sh` (new): a bash test. It builds fixtures in a temp dir and runs
     `trim.sh` with `PATH` stubs: `ss` prints a chosen listener line, `loginctl` prints a chosen session, and
     `herdr-app` prints a chosen status or records `do` calls to a file. It points `TRIM_PROC` and `TRIM_IDLE_DIR` at
     fixture files. Cases, each asserting the log line and the number of recorded `do app.restart` calls:
     - no listener, and two listeners → `skip: no single`, 0 calls;
     - RSS at the threshold, and below it → `skip: rss`, 0;
     - no idle report, a stale one (`at` 121 s old), a `status` other than `idle`, and another session →
       `skip: not idle`, 0;
     - a status with an open overlay, `{}`, `{"overlays":null}`, a failing status, and a malformed status →
       `skip: overlay`, 0;
     - the listener pid changes between guard 1 and guard 5 → `skip: changed`, 0;
     - all clear with `--dry-run` → `would restart`, 0;
     - all clear → `restart:`, exactly 1 call, made with `HERDR_APP_HOME` set to the fixture home;
     - a status listing the host-task-limit error, while not idle, with an open overlay and RSS under the
       threshold → `restart: host task limit`, exactly 1 call; the same with `--dry-run` → 0 calls.

     It prints `ok`.
   - `home/development/herdr-app.nix`:
     - the `options.programs.herdrApp.trim` options at module scope;
     - inside `config`, `lib.mkMerge` of the existing `lib.mkIf cfg.enable { … }` and
       `lib.mkIf (cfg.enable && trimCfg.enable) { … }`, holding the package (also in `home.packages`) and the
       `systemd.user.services.herdr-app-trim` and `systemd.user.timers.herdr-app-trim` sections per D4.
   - Verify:
     - `bash home/development/herdr-app/trim-test.sh` → ok;
     - `nix build .#nixosConfigurations.p620.config.system.build.toplevel --no-link` succeeds, and the same for razer;
     - `python3 -I scripts/nix-query.py value home-manager.users.olafkfreund.systemd.user.timers.herdr-app-trim --host p620`
       shows `Timer.OnUnitActiveSec = "5min"` and `Install.WantedBy = [ "timers.target" ]`;
     - with `programs.herdrApp.trim.enable = false`, `nix eval` of `systemd.user.timers` has no `herdr-app-trim`;
     - the built script with `--dry-run` against the live window prints one `skip:` or `would restart:` line and
       makes no restart.
   - Red: `bash home/development/herdr-app/trim-test.sh` fails before `trim.sh` exists.
   Deps: none
   Traps:
   - Home Manager is a flake module: no `home-manager switch`.
   - Run the live script only with `--dry-run`.
   - `writeShellApplication` runs shellcheck and has no `compgen`.
   - The test never calls the real `herdr-app`: `PATH` puts the stubs first, and the test checks that.

5. Docs:
   - `docs/applications/herdr.md`: a "#### Memory growth and herdr-app-trim" paragraph after the Actions panel
     paragraph. It covers the D1 cause in one sentence, the trim and its guards, the options, the D5 limit, and the
     dry run.
   - `AGENTS.md` rule 2: add "the `herdr-app-trim` user unit, which restarts the owner's own herdr-app window when it
     has grown, see `docs/applications/herdr.md`" after the `hc-core-ensure` entry.
   - Verify: `npx -y markdownlint-cli2 docs/applications/herdr.md AGENTS.md` → 0 issues.
   Deps: 4
   Traps: line-initial `#3606` turns into a heading in Markdown; keep issue numbers mid-line.

6. `home/development/herdr-app/mods/plan-progress/main.js` `watch()` (about line 85): cancel the previous
   `watchFolder` before starting the next (`this.pending?.cancel()`, as the upstream `files` mod does), and clear
   `this.watched` in the catch only when it is still this root. Found 2026-12-11: every focus change to another task
   left the old watch waiting forever, holding a host task slot; after about 13 hours the app hit its 1024 limit, and
   every mod failed (issues stuck on "Syncing", RangeErrors in actions and agent-plans).
   - Verify:
     - `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok;
     - `herdr-app check home/development/herdr-app/mods/plan-progress` → check passed;
     - the slot probe (a mod that counts free host task slots) in a separate window with the full layout, over 40
       `agent.next` focus changes: 0 slots lost (44 before the fix; plan-progress alone 52 before, 4 after).
   Deps: none
   Traps: the plan-progress mod alone is changed; upstream mods are not edited.

## Post-merge

1. Deploy p620 and razer after a bus announcement (`just p620`, `just deploy-via-p620 razer`). On each, check that
   `systemctl --user list-timers herdr-app-trim.timer` shows the timer (O4).
2. O2 on p620, for 2 hours of normal use:
   - Every 10 minutes, look up the window's pid afresh from the socket listener, so a trim restart is followed.
     Record its RSS (`VmRSS`), and its UI-thread CPU: the main thread's `utime+stime` from
     `/proc/<pid>/task/<pid>/stat`, over a 10 s window.
   - Pass if:
     - every CPU sample is under 20%;
     - every RSS sample is under 400 MB, or over it only until the next 15-minute idle gap, after which
       `journalctl --user -u herdr-app-trim` shows a restart and RSS is back near 200 MB;
     - there is no steady upward trend: between restarts, the last hour's samples rise by under 50 MB.
   - A long active stretch that passes 400 MB with no idle gap is reported as the D5 limit, not a pass.
3. Upstream: once the owner has sent the report, record its link on the issue.
4. O3: ask the owner after 2 hours.
5. p510: only with the owner's go. The trim logs `skip: not idle` there (no guarded upgrade), so it never restarts.

## Tests

- `node home/development/herdr-app/mods/plan-progress/test.mjs` and `.../actions/test.mjs` → ok
- `herdr-app check` on reviewer, plan-progress and actions → check passed
- p620 and razer toplevel builds succeed
- `bash home/development/herdr-app/trim-test.sh` → ok
- `herdr-app-trim --dry-run` → one `skip:` or `would restart:` line, no restart

## Rollback

Set `programs.herdrApp.trim.enable = false`, or revert the merge commit, and deploy. The tick changes revert with
the merge commit.

## Deviations

- Post-merge 5 says p510 never restarts. It does at the host task limit, which needs no idle report (codex-diff r1
  claim). Only the size path needs idleness there; the docs say so.
- Step 4: the RSS threshold is baked into the package (`: "${TRIM_MAX_MB:=<maxRssMB>}"`) instead of the unit's
  `Environment`, so a manual `--dry-run` uses the option too (codex-diff r1).
- Step 4: the idle report must be owned by the session's user and not from the future, as `guarded_upgrade.py`
  checks; `listener` fails on a failed `ss` (codex-diff r1 F1, F3).
- Step 6: a watch carries its own token, and only the newest refresh (`seq`) replaces it (codex-diff r1 F2).
- Step 6, after O2 failed: plan-progress's `find` returns only each worktree's own task files
  (`-path '<worktree>/*/<date>-<n>-*.md'`, the root escaped), the files `pickTask` reads. From `main` it scanned
  every artifact in 42 worktrees every 5 s, 1.6 MB a time, and herdr-app never frees `exec` output
  (herdrdev/herdr-app#1953). This was the growth O2 measured; the timers alone are flat (bench in the issue,
  2026-12-11).

## Evidence

- 1: `gh issue view 3606 --json comments --jq '.comments[].url' | grep -c issuecomment-7602681364` → 1
- 1: `gh api repos/olafkfreund/nixos_config/issues/comments/7602681364 --jq .body | grep -c 'cx.timer.every(250'` → 2
- O1: `gh api repos/olafkfreund/nixos_config/issues/comments/7602681364 --jq .body | grep -c 'Instance | RSS'` → 1
- 2: `herdr-app check home/development/herdr-app/mods/reviewer` → check passed: reviewer
- 3: `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok
- 3: `node home/development/herdr-app/mods/actions/test.mjs` → ok
- 3: `herdr-app check home/development/herdr-app/mods/actions` → check passed
- 4: home/development/herdr-app/trim.sh
- 4: `bash home/development/herdr-app/trim-test.sh` → ok
- 4 red: `bash scratch/red/trim-test.sh` → trim.sh: No such file or directory, exit 127
- 4: `nix build .#nixosConfigurations.p620.config.home-manager.users.olafkfreund.home.activationPackage` → built
- 4: `nix-query.py value home-manager.users.olafkfreund.systemd.user.timers.herdr-app-trim --host p620` → 5min, timers.target
- 4: `herdr-app-trim --dry-run` → skip: not idle (no report)
- 5: `npx -y markdownlint-cli2 docs/applications/herdr.md AGENTS.md` → 0 issues
- 4: `bash scratch/mut/trim-test.sh` → 3 FAIL (future report, foreign owner, failing ss) against the pre-fix trim.sh
- 4: `nix eval --impure --expr <p620 extendModules, trim.enable = false>` → { service = false; timer = false; }
- 4: `nix build .#nixosConfigurations.p620.config.system.build.toplevel --no-link` → nixos-system-p620 built
- 4: `nix build .#nixosConfigurations.razer.config.system.build.toplevel --no-link` → nixos-system-razer built
- 6: `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok
- 6: `herdr-app check home/development/herdr-app/mods/plan-progress` → check passed
- 6: `bisect.sh <full layout>` → 0 slots lost over 40 agent.next focus changes (44 before the fix)
- O1: `bisect.sh plan-progress,workspace-chrome` → 52 slots lost before the fix, 4 after; other mods 0
- 6 red: `bench: plan-progress alone, origin/main main.js, 12 min` → RSS 181 → 541 MB; spaces, gitview, reviewer +3-4 MB
- 6: `node eq3606.mjs # old vs new find on the 43 real worktrees` → 1676179 → 4919 bytes, same pickTask result in all
- 6: `bench: plan-progress alone, fixed vs origin/main, 6 min` → fixed 166 → 169 MB, old 165 → 284 MB
- 6: `herdr-app check home/development/herdr-app/mods/plan-progress` → check passed
- 6: `node home/development/herdr-app/mods/plan-progress/test.mjs` → ok
- 6: `node glob3606.mjs # repo[1] root, a non-date name, 43 worktrees` → repo[1] plan found, non-date name skipped, 0 diffs

## Review triage

- codex-plan r1: 8 findings
- codex-plan r1 F1 [blocker] an active beat is not proof of idle; the report must be fresh => fixed (99b8a7b65)
- codex-plan r1 F2 [blocker] the overlay check accepts {} and null => fixed (99b8a7b65)
- codex-plan r1 F3 [blocker] RSS and restart can hit different windows => fixed (99b8a7b65)
- codex-plan r1 F4 [blocker] the dry run need not reach the safety guards => fixed (99b8a7b65)
- codex-plan r1 F5 the approved idle-time option cannot be honoured => fixed (99b8a7b65)
- codex-plan r1 F6 wrong Home Manager unit shape and option scope => fixed (99b8a7b65)
- codex-plan r1 F7 a 2 s tick turns 5 s checks into 6 s => fixed (99b8a7b65)
- codex-plan r1 F8 step 1 and O2 evidence too loose => fixed (99b8a7b65)
- codex-diff r1: 4 findings
- codex-diff r1 F1 [blocker] the idle report is not checked for owner or a future time => fixed (5261b36dd)
- codex-diff r1 F2 an older refresh can cancel the newest plan-progress watch => fixed (5261b36dd)
- codex-diff r1 F3 a failed ss with partial output can pass as one window => fixed (5261b36dd)
- codex-diff r1 F4 toplevel builds and the disabled-option eval were not recorded => fixed (48f402b63)
- codex-diff r2: 2 findings
- codex-diff r2 F1 A worktree path with [ * ? is read as a pattern, so its task is missed => fixed (home/development/herdr-app/mods/plan-progress/main.js)
- codex-diff r2 F2 ???? matches non-digits that pickTask rejects => fixed (home/development/herdr-app/mods/plan-progress/main.js)
