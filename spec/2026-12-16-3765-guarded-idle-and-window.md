---
status: approved
issue: 3765
intent: intent/2026-12-16-3765-guarded-idle-and-window.md
---

# Spec: guarded upgrade works overnight while the owner stays logged in

## Design

### 1. Idle report: read inhibits from the shell, stop the name race

`modules/nix/guarded-upgrade.nix`:

- `idleConf` gets `ignore_dbus_inhibit = true` in `general`. With it, hypridle
  never registers `org.freedesktop.ScreenSaver` (hypridle `setupDBUS()` skips
  the service), so the race with the shell disappears. It keeps its 15-minute
  Wayland idle timer, which still honours Wayland idle inhibitors
  (`ignore_wayland_inhibit` stays at its default of 0).
- `guarded-idle-beat` writes the report only when all of these hold:
  1. The owner of `org.freedesktop.ScreenSaver` (`busctl --user status`) is the
     shell's helper: its NUL-separated cmdline contains an argument matching
     `^/nix/store/[^/]+-nixarchy-omarchy-tree/shell/plugins/services/idle/screensaver\.py$`
     (checked with `grep -qzE`).
  2. `omarchy-shell idle status` exits 0, and `jq -e '.appInhibitors == []'`
     accepts its output. The call runs the per-user profile's
     `omarchy-shell` with
     `PATH=/etc/profiles/per-user/<user>/bin:/run/current-system/sw/bin`,
     because it needs `md5sum` and `qs`, which the unit's own `path` lacks.
     Tested on razer from a user unit: it returns the JSON, and with no PATH it
     fails ("cannot resolve the running Omarchy shell").
  3. Otherwise the beat removes the report, as today.
- The beat no longer parses hypridle's journal for `Inhibit locks` and
  `found N rules`: hypridle no longer owns the name, so that count would
  always be 0. `pkgs.jq` joins the beat's `path`; `gnused` stays for the
  `busctl` PID parse.
- Stay-awake (`stayAwake` in the same JSON) is ignored, as the owner decided.

The gate in `scripts/guarded_upgrade.py` (`gate()`, `idle_safe()`,
`load_idle_report()`) is unchanged: the report format stays the same.

### 2. Window: p620 waits for runners; razer runs after p620

- `scripts/guarded_upgrade.py`: the default `WINDOW` changes from `"4-5"` to
  `"4-7"` (local hours, end excluded).
- A new `wait_for_runners(clock=datetime.now, sleep=time.sleep)` replaces the
  bare `runner_gate()` call at the start of p620 staging (in `main()`, before
  `build_candidate`). It calls `runner_gate()`. On `RuntimeError` it re-raises
  if the current hour is outside `WINDOW`, and otherwise logs the reason (only
  when it changes) and sleeps 60 s. The unit holds only its own state lock
  while waiting, never `deploy_lock()`. Network errors from the GitHub API
  propagate as before. `gate()`'s own `runner_gate()` and the drain logic are
  untouched.
- `modules/nix/guarded-upgrade.nix`, in the razer block:
  `system.autoUpgrade.dates = lib.mkForce "06:00"` and
  `randomizedDelaySec = lib.mkForce "15min"`. p620 keeps 04:00 with 45 min
  from `modules/nix/nix.nix`. On the observed nights, nightly CI ends by about
  04:57, then p620 stages, switches and verifies. Razer then starts at
  06:00–06:15 and requires p620's verified canary, as today. If p620 has not
  verified by then, razer defers that night, as it does now.

### 3. Docs

`docs/applications/guarded-upgrade.md` describes the new idle source
(shell status, fail closed), the 04:00–07:00 window, p620's wait for runners
and razer's 06:00 start.

## Alternatives rejected

- **Disable the shell's ScreenSaver helper** so hypridle owns the name again.
  This removes the shell's own handling of video and call inhibits (screensaver
  and lock), and a nixarchy update could bring the race back.
- **Start our hypridle before the shell.** Unit ordering cannot hold across a
  switch that restarts only one of them, which is exactly the 12-15 failure.
- **Use the shell's `idle` flag instead of hypridle's timer.** The shell's
  first timeout is 150 s and `enabled` is false under stay-awake, so the flag
  does not mean "15 minutes without input".
- **Only move the timers, no wait.** It breaks again whenever nightly CI runs
  longer.
- **Move nixarchy's nightly earlier.** That is another repository's schedule
  and still leaves a race.

## Risks

- **A nixarchy update renames the helper path or drops the `idle status` IPC.**
  The beat fails closed (no report), so upgrades defer but nothing unsafe
  happens. The doc names the dependency.
- **The per-user profile path.** Users without `omarchy-shell` in
  `/etc/profiles/per-user/<user>/bin` get no report. Only the owner runs the
  desktop on these hosts.
- **p620 waiting holds the unit for up to about an hour.** That is fine for a
  oneshot with no start timeout. A manual deploy in the meantime is still
  refused by the existing deploy-conflict checks at `gate()`.
- **Razer runs before p620 has verified** on a slow night. Razer defers as it
  does today: no regression.
- **A same-user process could fake the helper's cmdline or the shell's IPC.**
  The trust boundary is unchanged: today a same-user process can already
  write the report file directly.

## Verification

- O1: a Python test (`scripts/test_guarded_upgrade.py` style) is not possible
  for the shell script, so the beat is checked by evaluating the built unit
  (`nix eval` of the beat's script contains `ignore_dbus_inhibit`, the regex
  and `appInhibitors`). After the deploy, on razer: restart
  `guarded-idle-report`, let the host sit idle for 15 minutes, then
  `/run/guarded-upgrade-idle/1000` exists with a fresh `at` (post-merge).
- O2: on razer after the deploy, with a browser video playing (a ScreenSaver
  inhibit shown in `omarchy-shell idle status`), no report exists after 15
  minutes idle (post-merge, owner-assisted).
- O3: new unit tests for `wait_for_runners`: busy then free inside the window
  returns; busy outside the window re-raises; busy at the window's end
  re-raises. Run with `cd scripts && python3 -m unittest test_guarded_upgrade` (92 tests pass today).
  After the deploy, p620's journal shows `waiting: runners busy` and then a
  stage in the same run (post-merge).
- O4: `nix eval` of razer's `systemd.timers.nixos-upgrade.timerConfig` shows
  `OnCalendar=06:00` and `RandomizedDelaySec=15min` (pre-merge). The first
  night both hosts sit idle with the owner logged in, both
  `readlink /run/current-system` match the staged closures (post-merge).
