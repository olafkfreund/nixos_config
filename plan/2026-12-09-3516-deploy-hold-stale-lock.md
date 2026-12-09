---
status: draft
issue: 3516
spec: spec/2026-12-09-3516-deploy-hold-stale-lock.md
tiers:
  1: "standard — new regression tests in one Python test file, checked by unittest"
  2: "heavy — changes the deploy lock (concurrency and deployment); a wrong age check would let two switches run at once"
  3: "light — lint, build and the real kill -9 check on p620; no repo files except this plan's Evidence"
reviewers:
  - codex (plan)  # step 2 is heavy, so the plan review runs
  - codex (diff)  # a different provider from the implementer (Claude, the manager)
files:
  - plan/2026-12-09-3516-deploy-hold-stale-lock.md
  - scripts/deploy-hold.sh
  - scripts/test_guarded_upgrade.py
dependencies: []
---

<!-- markdownlint-disable MD013 -->

# Plan: a killed deploy must not hold the deploy lock

All steps are done by Claude (the manager) in this session: they are sequential and small.

## Decisions (from the approved spec)

- The hold gets a heartbeat. Each run has its own file on the target, `/run/lock/<unit>.beat`.
- The transient unit still takes the lock with `flock -n /run/lock/nixos-deploy.lock`, but runs a holder loop instead of `sleep infinity`: create the beat file, then every tick exit 0 (removing the file) once the file is missing or older than the TTL. The unit ending releases the lock. `RuntimeMaxSec=12h` stays as the outer cap. The unit gets `-p Environment=PATH=/run/current-system/sw/bin`.
- The deploy refreshes the beat with `sudo touch -c <beat>` inside the `on_host` call `hold_state` already makes, so no extra ssh connection. `-c` never creates the file.
- TTL 300 s, from `DEPLOY_HOLD_TTL` (default 300; the variable exists only for tests). Tick = TTL/20, at least 1 s: 15 s at the default, so today's 15 s watch interval is unchanged. Both the holder loop and the watch loop use the tick.
- A target unreachable for over the TTL loses the hold; when it answers again, the watch loop sees the hold gone and stops the deploy (today's rule, reached sooner).
- The "lock is held" refusal gains one line: a hold whose deploy has gone ends by itself within 5 minutes.
- Rejected: an ssh-session hold (dies on a network restart), a PID watch (local only), a shorter cap (cuts long deploys), clearing at the next start (the old PID lives on another machine).

## Steps

1. `scripts/test_guarded_upgrade.py`, class `DeployHold` (around L1432): add the regression tests first → verify by `python3 -m unittest scripts.test_guarded_upgrade.DeployHold -v` failing on the new cases only (red; the old two cases pass).
   - A helper that runs `hold_loop` alone: `bash -c 'source <(sed -n "/^hold_loop()/,/^}/p" scripts/deploy-hold.sh); hold_loop "$@"' _ BEAT TTL TICK` against a temp file.
   - `test_hold_ends_when_the_beat_stops`: TTL 2, tick 1, nobody touches the file → the loop exits 0 within 6 s and the file is gone.
   - `test_hold_ends_when_the_beat_is_removed`: TTL 30, tick 1, the test removes the file after 1 s → exits within 4 s.
   - `test_hold_stays_while_the_beat_is_touched`: TTL 2, tick 1, the test touches the file every 0.5 s for 8 s (four TTLs) → the loop is still running; then the test stops touching and it exits within 5 s.
   - `test_deploy_refreshes_the_beat`: run the whole script with the existing fakes, `DEPLOY_HOLD_TTL=4` (tick 1) and a command `sleep 5`; the fake `sudo` appends its arguments to a log → the log has at least 3 `touch -c /run/lock/deploy-hold-…beat` lines, and the run exits 0.
   Deps: none
   Traps: the tests must never touch the real `/run/lock/nixos-deploy.lock` (p620 is a live host): `hold_loop` gets only a temp file, and the whole-script test keeps the fake `sudo`, so `systemd-run` never runs. The existing `deploy()` fake `sudo` matches `"$1 $4"`; keep that working.

2. `scripts/deploy-hold.sh`: the heartbeat → verify by the step 1 tests passing, the two old `DeployHold` cases still passing, and `shellcheck scripts/deploy-hold.sh` clean.
   - After `bin=`: `ttl=${DEPLOY_HOLD_TTL:-300}`, `tick=$(( ttl / 20 > 0 ? ttl / 20 : 1 ))`, `beat=/run/lock/$unit.beat`.
   - A top-level function `hold_loop BEAT TTL TICK`: `touch "$1"`, `trap 'rm -f "$1"' EXIT` (expand the name at definition so the trap works after the function returns), then `while sleep "$3"; do` exit 0 unless the file exists and `$(( $(date +%s) - $(stat -c %Y "$1") )) -lt $2`; `done`.
   - The `systemd-run` line: add `-p Environment=PATH=$bin`, and replace `$bin/sleep infinity` with `$bin/bash -c <quoted>` where `<quoted>` is `printf '%q'` of `"$(declare -f hold_loop); hold_loop $beat $ttl $tick"`, so it survives `on_host`'s `bash -c` and ssh.
   - `hold_state`: the call becomes `on_host "sudo touch -c $beat; systemctl is-active --quiet $unit"`; its exit code mapping (0 / 3,4 / other) is unchanged because the last command decides it.
   - The watch loop: `sleep 15` becomes `sleep "$tick"`.
   - The refusal message gains: `a hold whose deploy has gone ends by itself within $((ttl / 60)) minutes.`
   - The header comment: replace the `sleep` description with the heartbeat in two lines.
   Deps: 1
   Traps: `set -euo pipefail` is on; the holder runs under systemd with only `$bin` on PATH, so use no tool outside `/run/current-system/sw/bin`. `scripts/runner-drain-test/run-test.py` copies this script into a NixOS VM and runs `deploy-hold.sh p620 -- true` with real `systemd-run`; nothing there may change. Release on exit (`systemctl stop $unit`) is unchanged and still works: stopping the unit kills the holder, whose EXIT trap removes the file.

3. Lint, build and the real check → verify by:
   - `python3 -m unittest scripts/test_guarded_upgrade.py` → OK.
   - `shellcheck scripts/deploy-hold.sh`, `just check-syntax`, `just validate` → pass.
   - On p620, red with the script from `origin/main` and green with the new one: run `./scripts/deploy-hold.sh p620 -- sleep 900` in the background, `kill -9` the script, then `systemctl list-units 'deploy-hold-*'` after 6 minutes and `sudo flock -n /run/lock/nixos-deploy.lock true`. Red: the unit is still active and flock fails. Green: the unit is gone and flock succeeds.
   Deps: 2
   Traps: this takes p620's real deploy lock for up to about 6 minutes each run, so `read_new` and `post` on `#agents:freundcloud.org.uk` first and run with `AGENT_BUS_ANNOUNCED=1`. Make sure no `nhs` or deploy is running. Stop the red run's unit by hand afterwards (`sudo systemctl stop deploy-hold-…`).

## Post-merge

1. Nothing to deploy: the script runs from the checkout. After merge, `git -C ~/.config/nixos pull` on main (when no `nhs` is running) makes the next `nhs` use it; razer's checkout updates through `sync-remote-checkout.sh` on its next deploy.

## Tests

- `python3 -m unittest scripts/test_guarded_upgrade.py` → OK, with the four new `DeployHold` cases.
- `shellcheck scripts/deploy-hold.sh` → no output.
- The p620 kill -9 check in step 3 → the hold is gone within about 5 minutes.

## Rollback

Revert the PR. The old `sleep infinity` hold comes back; any beat file left in `/run/lock` is harmless and cleared on boot.

## Deviations

None yet.

## Evidence

## Review triage
