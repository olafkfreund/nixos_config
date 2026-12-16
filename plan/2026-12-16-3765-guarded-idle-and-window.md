---
status: approved
issue: 3765
spec: spec/2026-12-16-3765-guarded-idle-and-window.md
tiers:
  1: "heavy — deployment gate change (runner wait, activation window) in the guarded upgrade"
  2: "heavy — idle gate input and timer for unattended activation; no automated check of the runtime invariant"
  3: "light — documentation only, markdownlint check"
reviewers:
  - "codex (plan) — agent-team plan review (steps 1 and 2 are heavy)"
  - "codex (diff) — agent-team diff review by a fresh run, given only the plan, the diff and the reviewer contract"
files:
  - plan/2026-12-16-3765-guarded-idle-and-window.md
  - scripts/guarded_upgrade.py
  - scripts/test_guarded_upgrade.py
  - modules/nix/guarded-upgrade.nix
  - docs/applications/guarded-upgrade.md
dependencies: []
---

# Plan: guarded upgrade works overnight while the owner stays logged in

Two faults stop the guarded upgrade (issue 3765):

- **Idle report.** The Omarchy shell's `screensaver.py` and our `guarded-idle-report` hypridle race for
  `org.freedesktop.ScreenSaver`. When the shell wins (for example after a switch restarts only our unit),
  `guarded-idle-beat` writes no report. **Fix:** hypridle sets `ignore_dbus_inhibit = true` and so never claims
  the name. The beat reports idle only when the name's owner is the shell's `screensaver.py` (its cmdline has an
  argument matching
  `^/nix/store/[^/]+-nixarchy-omarchy-tree/shell/plugins/services/idle/screensaver\.py$`) and
  `omarchy-shell idle status` succeeds with `appInhibitors == []`. Otherwise it removes the report. Stay-awake
  is ignored (owner decision). The `omarchy-shell` call runs with
  `PATH=/etc/profiles/per-user/<user>/bin:/run/current-system/sw/bin`, because it needs `md5sum` and `qs`. The
  report format and the Python gate stay unchanged.
- **Window.** nixarchy's nightly CI holds p620's runners from 03:08 to about 04:57, which covers the whole
  04:00–05:00 window. **Fix:** the default `WINDOW` becomes `"4-7"`. At the start of staging, p620 calls a new
  `wait_for_runners()`, which retries `runner_gate()` every 60 s while inside the window and re-raises once
  outside it. Razer's timer moves to 06:00 with a 15-minute random delay. Razer still needs p620's verified
  canary, and defers if it is missing, as today.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 with the owner logged in, idle 15 min, no app inhibit and stay-awake on, a fresh idle report exists, also after `guarded-idle-report` restarts | on razer after deploy: restart `guarded-idle-report`, idle 15 min, then `/run/guarded-upgrade-idle/1000` has a fresh `at` | post-merge |
| O2 no idle report while an app inhibits, while another process owns ScreenSaver, or when `omarchy-shell idle status` fails | pre-merge: the step 2 stub run of the beat predicate (a failing producer that prints valid JSON removes the report); on razer after deploy, with the beat active and a fresh report: start a browser video and see the report removed within 2 minutes | post-merge |
| O3 p620 waits for busy runners inside its window and stages in the same run | `wait_for_runners` unit tests and a `main("p620", ...)` test (busy then free: both closures built in the same call) in `scripts/test_guarded_upgrade.py`; the live p620 journal is extra post-merge evidence | pre-merge |
| O4 razer runs after p620's chance to stage, and both hosts reach the new closure on an idle night while logged in | razer timer eval shows 06:00 and 15min pre-merge; both hosts on the staged closures the next idle night | post-merge |

## Steps

1. `scripts/guarded_upgrade.py`: the runner wait and the window.
   - Line 45: change the `WINDOW` default `"4-5"` to `"4-7"`.
   - After `runner_gate()` (ends line 260), add `wait_for_runners(clock=datetime.now, sleep=time.sleep)`:
     - Loop: `try: runner_gate(); return`.
     - `except RuntimeError as error`: compute `start, end = map(int, WINDOW.split("-"))`. If
       `not start <= clock().hour < end`, re-raise.
     - Otherwise, when `str(error)` differs from the previous one, `log(f"waiting: {error}")`, then `sleep(60)`.
     - After the sleep, if the clock has left the window, re-raise the last error before retrying, so a
       retry never starts staging outside the window. The first `runner_gate()` call keeps today's behaviour
       when it passes, inside or outside the window.
     - The one-line docstring says why: nightly CI holds the runners into the window.
   - `main()` line 1045: replace the bare `runner_gate()` with `wait_for_runners()`. Leave the `runner_gate()`
     inside `gate()` (line 369) alone.
   - `scripts/test_guarded_upgrade.py`: add a `RunnerWait(unittest.TestCase)` class. Patch `gu.runner_gate`
     and `gu.log`, and use a fake clock and sleep, to cover three cases:
     1. busy twice, then free, at 04:30: returns, with 2 sleeps and 1 log line;
     2. busy at 07:00: raises with no sleep;
     3. busy at 06:59, then the clock reads 07:00: raises after 1 sleep and never calls `runner_gate()` again.
   - Add one `main("p620", True)` test, using the existing main-test fixtures: `runner_gate` is busy once and
     then free. Both `build_candidate` calls run in the same call, after the wait.

   Verify by `cd scripts && python3 -m unittest test_guarded_upgrade` (96 tests, OK).
   Deps: none.
   Traps: never hold `deploy_lock()` while waiting; GitHub API errors (`URLError`) must still propagate; the
   minimal-comments rule.
   Skills: none.
2. `modules/nix/guarded-upgrade.nix`: idle source and razer timer.
   - `idleConf` (lines 21–31): add `ignore_dbus_inhibit = 1` in `general`, with a one-line comment that the
     shell owns ScreenSaver (issue 3765).
   - `guarded-idle-beat` (lines 110–142):
     - `path` becomes `[ pkgs.systemd pkgs.coreutils pkgs.gnused pkgs.gnugrep pkgs.jq ]`.
     - The loop body becomes:
       - `pid` from `busctl --user status org.freedesktop.ScreenSaver`, as today.
       - Write the report only when all of these hold, in one `if`:
         - `[ -n "$pid" ]`;
         - `grep -qszE '<regex>' "/proc/$pid/cmdline"`;
         - `status=$(PATH=/etc/profiles/per-user/$(id -un)/bin:/run/current-system/sw/bin omarchy-shell idle status 2>/dev/null)`,
           so a failed query fails the `if` even when it printed JSON;
         - `jq -e 'type == "object" and .appInhibitors == []' >/dev/null 2>&1 <<< "$status"`.
       - Otherwise `rm -f "$f"`.
     - Drop the `inv`/`lines`/`locks` journal parsing.
     - Comments shrink to the two whys: the shell owns ScreenSaver, and an unreadable state reports nothing.
   - In the `lib.mkIf (host == "razer")` block (line 144 on), add
     `system.autoUpgrade.dates = lib.mkForce "06:00";` and
     `system.autoUpgrade.randomizedDelaySec = lib.mkForce "15min";`, with a one-line comment: after p620 has
     staged and verified.

   Verify by:
   - `just check-syntax`;
   - `nix eval .#nixosConfigurations.razer.config.systemd.timers.nixos-upgrade.timerConfig --json` (shows
     `06:00` and `15min`);
   - `nix eval --raw .#nixosConfigurations.razer.config.systemd.user.services.guarded-idle-beat.script`
     containing `appInhibitors` and `screensaver`;
   - `bash -n` on the generated script;
   - a scratch stub run of the same predicate, with a producer that prints `{"appInhibitors":[]}` and exits 1,
     against an existing report file: the report is removed;
   - `nix eval --raw` of the p620 and razer `system.build.toplevel.drvPath`.

   Deps: none.
   Traps:
   - `modules/nix/nix.nix` sets `dates` and `randomizedDelaySec` at normal priority, so `lib.mkForce` is
     required.
   - `''${` escaping in Nix indented strings.
   - No `builtins.readFile` of secrets.
   - p510 is untouched.
   Skills: nixos-standards.
3. `docs/applications/guarded-upgrade.md`:
   - Lines 3–17: rewrite "The idle report" bullets for the new source (shell status, the helper path check,
     fail closed, stay-awake ignored, nixarchy dependency).
   - Add a short "Window" section:
     - the window is 04:00–07:00, and p620 waits for its runners;
     - razer's 06:00 start is a chance, not a guarantee, to come after p620;
     - the matching-SHA canary check is the real ordering guarantee;
     - with `persistent = true`, a missed run catches up at the next boot or wake, defers outside the window,
       and inside it still needs the canary.

   Verify by `markdownlint-cli2 docs/applications/guarded-upgrade.md` (0 errors).
   Deps: 1, 2.
   Traps: pre-push markdownlint lints whole files; no nav change, so `mkdocs.yml` and `mkdocs-full.yml` stay
   as they are.
   Skills: none.

## Post-merge

1. Deploy p620 (`just p620`) and razer (`just deploy-via-p620 razer`), each after the agent bus announcement.
   p510 is not touched.
2. On razer (O1):
   - confirm `omarchy-shell idle status` shows `stayAwake: true`;
   - restart `guarded-idle-report` (`systemctl --user`);
   - leave the machine idle for 15 minutes;
   - check that `/run/guarded-upgrade-idle/1000` exists with a fresh `at`, and again 2 minutes later.
3. On razer (O2), with the beat active and a fresh report:
   - start a browser video and see the report removed within 2 minutes;
   - stop the video and see it come back.
4. The next morning (O3, O4), record:
   - the target SHA;
   - p620's `waiting:` and staging lines;
   - both staged closure paths and p620's `verified` record;
   - `readlink /run/current-system` on both hosts.

   Tick O3 of issue 3744 if razer's switch built the Citrix closure.

## Tests

- `cd scripts && python3 -m unittest test_guarded_upgrade` → OK, 96 tests.
- `just check-syntax` → passes.
- The `nix eval` commands of step 2 → the expected values, and both toplevel drvPaths evaluate.

## Rollback

Revert the merge commit and redeploy p620 and razer. The report format did not change, so the old beat and
the gate work against each other's files.

## Deviations

- Step 1: `wait_for_runners()` takes no `clock`/`sleep` parameters. Defaults bound at definition time would
  escape the suite's existing `gu.time.sleep` patch, so it calls `time.sleep` and `datetime.now` (through a
  new `in_window()` helper), and the tests patch those module attributes. The existing default-window
  assertion in `Overrides.test_environment_overrides_and_defaults` moves from `"4-5"` to `"4-7"`, and there
  are 96 tests, not 95.
- Step 2: the beat's `jq` check is `jq -se 'length == 1 and (.[0] | type == "object" and .appInhibitors == [])'`
  instead of the plan's `jq -e 'type == "object" and .appInhibitors == []'`. `jq -e` decides on the last value
  of a stream, so a response of two objects ending in an empty list would have published (codex diff r1 F1).

## Evidence

- 1: `cd scripts && python3 -m unittest test_guarded_upgrade` → Ran 96 tests, OK
- 1 red: `python3 -m unittest test_guarded_upgrade.RunnerWait` (new tests against origin/main's guarded_upgrade.py) → FAILED (errors=4)
- 2: `nix eval .#nixosConfigurations.razer.config.systemd.timers.nixos-upgrade.timerConfig --json` → {"OnCalendar":["06:00"],"Persistent":true,"RandomizedDelaySec":"15min"}
- 2: `bash -n` on the evaluated guarded-idle-beat script → ok; `nix eval --raw` toplevel drvPath for p620 and razer → both evaluate; `just check-syntax` → All Nix files have valid syntax
- 2: `beat-stub.sh beat.sh <owner> <shell>` (one beat iteration, stubbed busctl and omarchy-shell, existing report) → helper/ok: report written; helper/inhibited, helper/fail-json (prints valid JSON, exits 1), helper/garbage, helper/stream (two objects, last one empty) and other-owner/ok: no report
- 2 red: `beat-stub.sh beat-old.sh helper ok` (main's beat, shell owns ScreenSaver, no inhibits) → no report
- 3: `markdownlint-cli2 docs/applications/guarded-upgrade.md` → Summary: 0 error(s)
- O2: `beat-stub.sh` fail-closed cases above → no report in every inhibited, failed or foreign-owner case (pre-merge part; live check stays post-merge)
- O3: `cd scripts && python3 -m unittest test_guarded_upgrade.RunnerWait` → Ran 4 tests, OK (includes test_p620_stages_in_the_same_run_once_the_runners_free_up)

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] the beat can publish after a failed status query (`|| true` discards the exit status) => fixed (status assignment moved into the `if`, object type required, stub check added to step 2)
- codex-plan r1 F2 O2 check can pass without exercising the beat; O1 should confirm stay-awake and freshness after a reporter restart => fixed (Post-merge 2 and 3 rewritten, pre-merge stub run added)
- codex-plan r1 F3 O3 marked pre-merge but proven only post-merge; wait tests do not show main() uses it => fixed (main("p620") test added to step 1)
- codex-plan r1 F4 the last retry can start staging outside the window => fixed (window rechecked after each sleep, test case 3 extended)
- codex-diff r1: 3 findings
- codex-diff r1 F1 [blocker] the beat publishes on a two-object status stream because `jq -e` uses the last result => fixed (`jq -se` with `length == 1`; stub stream case added, recorded under Deviations)
- codex-diff r1 F2 the new main() test passes False, the plan says main("p620", True) => fixed (test now passes True; 96 tests OK)
- codex-diff r1 F3 docs apply "still needs the canary" to both timers and blur staging and activation => fixed (catch-up sentence split by host)
- codex-plan r1 F5 06:00 is not guaranteed ordering; persistent catch-up undocumented => fixed (step 3 documents both, canary named as the guarantee)
