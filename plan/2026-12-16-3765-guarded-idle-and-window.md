---
status: draft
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
| O2 no idle report while an app inhibits, while another process owns ScreenSaver, or when `omarchy-shell idle status` fails | on razer after deploy: browser video playing, idle 15 min, no report file | post-merge |
| O3 p620 waits for busy runners inside its window and stages in the same run | `wait_for_runners` unit tests in `scripts/test_guarded_upgrade.py`; p620 journal shows `waiting: runners busy` then staging | pre-merge |
| O4 razer runs after p620's chance to stage, and both hosts reach the new closure on an idle night while logged in | razer timer eval shows 06:00 and 15min pre-merge; both hosts on the staged closures the next idle night | post-merge |

## Steps

1. `scripts/guarded_upgrade.py`: the runner wait and the window.
   - Line 45: change the `WINDOW` default `"4-5"` to `"4-7"`.
   - After `runner_gate()` (ends line 260), add `wait_for_runners(clock=datetime.now, sleep=time.sleep)`:
     - Loop: `try: runner_gate(); return`.
     - `except RuntimeError as error`: compute `start, end = map(int, WINDOW.split("-"))`. If
       `not start <= clock().hour < end`, re-raise.
     - Otherwise, when `str(error)` differs from the previous one, `log(f"waiting: {error}")`, then `sleep(60)`.
     - The one-line docstring says why: nightly CI holds the runners into the window.
   - `main()` line 1045: replace the bare `runner_gate()` with `wait_for_runners()`. Leave the `runner_gate()`
     inside `gate()` (line 369) alone.
   - `scripts/test_guarded_upgrade.py`: add a `RunnerWait(unittest.TestCase)` class. Patch `gu.runner_gate`
     and `gu.log`, and use a fake clock and sleep, to cover three cases:
     1. busy twice, then free, at 04:30: returns, with 2 sleeps and 1 log line;
     2. busy at 07:00: raises with no sleep;
     3. busy at 06:59, then the clock reads 07:00: raises after 1 sleep.

   Verify by `cd scripts && python3 -m unittest test_guarded_upgrade` (95 tests, OK).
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
       - `status=$(PATH=/etc/profiles/per-user/$(id -un)/bin:/run/current-system/sw/bin omarchy-shell idle status 2>/dev/null || true)`.
       - Write the report when `[ -n "$pid" ] && grep -qszE '<regex>' "/proc/$pid/cmdline" && jq -e '.appInhibitors == []' >/dev/null 2>&1 <<< "$status"`.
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
   - Add a short "Window" section: 04:00–07:00, p620 waits for runners, razer at 06:00 after p620's canary.

   Verify by `markdownlint-cli2 docs/applications/guarded-upgrade.md` (0 errors).
   Deps: 1, 2.
   Traps: pre-push markdownlint lints whole files; no nav change, so `mkdocs.yml` and `mkdocs-full.yml` stay
   as they are.
   Skills: none.

## Post-merge

1. Deploy p620 (`just p620`) and razer (`just deploy-via-p620 razer`), each after the agent bus announcement.
   p510 is not touched.
2. On razer: `systemctl --user restart guarded-idle-report`, leave the machine idle for 15 minutes, check for
   the report (O1). Then play a video, idle for 15 minutes, check that there is no report (O2).
3. The next morning: check p620's and razer's `nixos-upgrade` journals and `readlink /run/current-system`
   (O3, O4). Tick O3 of issue 3744 if razer's switch built the Citrix closure.

## Tests

- `cd scripts && python3 -m unittest test_guarded_upgrade` → OK, 95 tests.
- `just check-syntax` → passes.
- The `nix eval` commands of step 2 → the expected values, and both toplevel drvPaths evaluate.

## Rollback

Revert the merge commit and redeploy p620 and razer. The report format did not change, so the old beat and
the gate work against each other's files.

## Deviations

None yet.

## Evidence

## Review triage
