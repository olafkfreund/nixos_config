---
status: draft
issue: 3516
spec: spec/2026-12-09-3516-deploy-hold-stale-lock.md
tiers:
  1: "standard — new and rewritten regression tests in one Python test file, checked by unittest"
  2: "heavy — changes the deploy lock (concurrency and deployment); a wrong age check or watcher would let two switches run at once"
  3: "light — lint, build and the real process-group check on p620; no repo files except this plan's Evidence"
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

- **Heartbeat.** Each run has its own beat file, `$(dirname "$lock")/$unit.beat` (`/run/lock/<unit>.beat` in production). The lock path is `${DEPLOY_HOLD_LOCK:-/run/lock/nixos-deploy.lock}`; the TTL is `${DEPLOY_HOLD_TTL:-300}`; tick = TTL/20, at least 1 (15 s at the default). The two variables exist only for tests.
- **Holder.** The transient unit still runs `flock -n LOCK`, but holds a bash loop instead of `sleep infinity`: create the beat, then every tick compare its mtime with the one seen at the last tick: changed resets a missed-tick count, unchanged adds one; exit 0 (removing the beat) after TTL/tick missed ticks in a row, when the beat is missing, and on SIGTERM. Counting ticks, not comparing timestamps, makes a wall-clock jump harmless. Unit flags add `--expand-environment=no` (systemd 262 expands `$VAR` in arguments by default) and `-p Environment=PATH=$bin`. `RuntimeMaxSec=12h` stays as the outer cap.
- **The heartbeat follows the deploy command, not the wrapper.** The watch loop moves into a background **supervisor** subshell, and the supervisor itself starts the command as its own child, so the command never runs without one (if the wrapper dies before the supervisor starts, the command never started). While the command lives, the supervisor refreshes the beat each tick; when it ends, the supervisor exits with its code. A `kill -9` of the wrapper alone leaves supervisor and command running, so the lock is held as long as the command runs. A process-group kill (closed pane) stops all, and the lock ends within the TTL.
- **Stopping stops the whole tree.** On a lost hold (in the supervisor) and on INT/TERM/HUP (in the wrapper), the command's descendants are signalled too, via `tree_of PID` (the PID and its descendants, recursing over `pgrep -P`). The wrapper's `release` takes every descendant of `$$` (so it also catches a supervisor whose PID was not yet recorded), sends TERM, keeps refreshing the beat once a tick while any is alive for up to 30 s, then sends SIGKILL to the rest, and stops the unit only when none is alive; a process that outlives SIGKILL by 5 s is left unrefreshed (its hold ends within the TTL) with a warning. Today only the direct child is signalled; the razer recipe's direct child is `sync-remote-checkout.sh`, which runs `nixos-rebuild` as its child.
- **Outage tolerance.** A remote `on_host` call runs under `timeout 30`, so one round is at most tick + 30 s (45 s). A drop of up to TTL minus one round (255 s at the default) keeps the hold.
- **One refresh per round, failures counted.** `hold_state` makes one `on_host` call: `sudo touch -c BEAT && test -e BEAT || exit 3; systemctl is-active --quiet UNIT`. Exit 0 = held; 3 or 4 = gone (missing beat, failed touch on a reachable host, inactive unit); anything else (ssh 255) = cannot tell. On "gone" the watcher stops the command, as today.
- **Recheck before start.** After the runner-drain checks, `hold_state` must return 0 right before the command starts; otherwise exit 1 without starting it.
- **Message.** The "lock is held" refusal gains: `a hold whose deploy has gone ends by itself within N minutes.`
- Rejected: an ssh-session hold (dies on a network restart), a PID watch from the target (local only), a shorter cap (cuts long deploys), clearing at the next start (the old PID lives on another machine).

## Done when

| Intent outcome | Proven by | When |
|---|---|---|
| A hold whose deploy has gone ends by itself within a few minutes | Test `test_lock_freed_after_the_command_ends_when_the_wrapper_is_killed`; the p620 process-group check (step 3) | pre-merge |
| A running deploy keeps its lock for its whole run, including a network drop | Tests `test_lock_held_for_the_whole_command`, `test_lock_freed_after_the_command_ends_when_the_wrapper_is_killed` (held past several TTLs) and `test_remote_short_drop_keeps_the_hold` | pre-merge |
| Everything else stays the same (shared lock, stop on lost hold, drain refusal, release on exit) | The existing drain test on the new fakes, `test_lock_held_for_the_whole_command` (released at exit), `test_remote_long_drop_stops_the_command_tree` and `test_slow_drain_check_never_starts_the_command` | pre-merge |

## Steps

1. `scripts/test_guarded_upgrade.py`, class `DeployHold` (around L1432): rewrite the fakes and add the regression tests → verify by `python3 -m unittest scripts.test_guarded_upgrade.DeployHold -v`, where the new cases fail against the current script (red) and the drain case passes.
   - **Fakes** (a temp dir **whose path contains a space**, first on PATH):
     - `hostname`: `echo testhost` (so `on_host` runs locally), or `echo elsewhere` for the remote tests.
     - `ssh` (remote tests only): if `$tmp/down` exists → exit 255; else run the last argument with `bash -c`, so the remote command goes through the same second shell parse as real ssh.
     - `sudo`: `[ "$1" = test ]` → keep today's rule (`[ "$1 $4" = "test $present" ] && exit 1`), optionally `sleep $SLOW_DRAIN` first, else exit 0; any other command → `exec "$@"`.
     - `systemd-run`: read `--unit=NAME`, skip options (`-p X` takes two words, other `-…` one), map each remaining word starting with `/run/current-system/sw/bin/` to its basename, replace the exact word `/run/lock/nixos-deploy.lock` with `$DEPLOY_HOLD_LOCK` (so the red run against today's script, which ignores that variable, still never locks the real file), and refuse (exit 1) if any remaining word starts with `/run/lock/`; start it with `setsid … &` and write its PID to `$tmp/units/NAME`.
     - `systemctl`: `is-active --quiet NAME` → exit 0 if `kill -0` of the PID file's PID succeeds, else 3; `stop NAME` → `kill -TERM -- -PID` (its session), then exit 0.
     - The run gets `DEPLOY_HOLD_LOCK=$tmp/lock` and `DEPLOY_HOLD_TTL=4` (tick 1).
   - **Holder tests**, running only `hold_loop` via `bash -c 'source <(sed -n "/^hold_loop()/,/^}/p" scripts/deploy-hold.sh); hold_loop "$@"' _ BEAT TTL TICK`:
     - `test_holder_ends_when_the_beat_stops`: TTL 2, tick 1, untouched → exits 0 within 6 s, beat gone.
     - `test_holder_ends_when_the_beat_is_removed`: TTL 30, tick 1, removed after 1 s → exits within 4 s.
     - `test_holder_ends_on_sigterm`: TTL 30, tick 1, SIGTERM to its process group after 1 s → exits within 3 s, beat gone.
   - **Whole-script tests** (real holder under real `flock` on the temp lock):
     - `test_lock_held_for_the_whole_command`: command `sleep 12`; every second while it runs, `flock -n $tmp/lock true` fails; after the script exits, it succeeds within 2 s; exit code 0.
     - `test_lock_freed_after_the_command_ends_when_the_wrapper_is_killed`: command `sh -c 'touch "$M"; sleep 12'` with a marker path `M`; wait for the marker, then SIGKILL only the wrapper's PID; check the `sleep` is still alive; 8 s later (two TTLs) `flock -n` still fails; after the `sleep` ends, it succeeds within TTL + 3 s.
     - `test_remote_short_drop_keeps_the_hold`: remote fakes, command `sleep 10`; create `$tmp/down` for 2 s (under TTL minus one tick, 3 s) mid-run → exit 0, `flock -n` failed throughout the run.
     - `test_remote_long_drop_stops_the_command_tree`: remote fakes, command `sh -c 'sleep 30 & echo $! > "$P"; wait'` (a descendant); create `$tmp/down` for 7 s → the wrapper exits 1 with the "hold … ended" message, and the descendant PID in `P` is gone within 5 s of the exit.
     - `test_interrupt_waits_for_a_slow_descendant`: command `sh -c 'sh -c "trap \"sleep 5; exit 0\" TERM; touch \"$M\"; while :; do sleep 1; done" & wait'`; after the marker, SIGTERM the wrapper; `flock -n` keeps failing while the descendant is still in its 5 s TERM handler, and succeeds within 3 s after it exits.
     - `test_holder_ignores_a_clock_jump`: run `hold_loop` (TTL 3, tick 1) while touching the beat every 0.5 s with `touch -d '+1 hour'` and then `touch -d '-1 hour'` alternately for 6 s → still running.
     - `test_remote_slow_drop_near_the_limit_keeps_the_hold`: remote fakes where `ssh` sleeps 2 s and then exits 255 while `$tmp/down` exists; `DEPLOY_HOLD_TTL=8` (tick 1, so one failed round lasts 3 s); drop for 4 s (under 8 − 3) → exit 0 and the lock held throughout.
     - `test_slow_drain_check_never_starts_the_command`: `SLOW_DRAIN=6` (over the TTL), command `touch ran` → exit 1, `ran` absent, stderr names the lost hold.
     - The existing drain refusal test keeps its assertions on the new fakes.
   - Every test kills any process it started (`os.killpg`) in a `finally`/`addCleanup`.
   Deps: none
   Traps: the tests must never touch the real `/run/lock/nixos-deploy.lock` (p620 is a live host): every lock and beat lives in the temp dir, and the fake `systemd-run` keeps real units out. This file has no CI job; it runs locally.

2. `scripts/deploy-hold.sh`: the heartbeat → verify by all `DeployHold` tests passing and `shellcheck scripts/deploy-hold.sh` clean.
   - Top: `lock=${DEPLOY_HOLD_LOCK:-/run/lock/nixos-deploy.lock}`, `ttl=${DEPLOY_HOLD_TTL:-300}`, `tick=$(( ttl / 20 > 0 ? ttl / 20 : 1 ))`, `beat=$(dirname "$lock")/$unit.beat` (after `unit=`).
   - A top-level function, defined before any use:
     `hold_loop() { local beat=$1 ttl=$2 tick=$3 seen now missed=0; touch "$beat"; trap "rm -f $(printf %q "$beat")" EXIT; trap 'exit 0' TERM; seen=$(stat -c %Y.%y "$beat"); while sleep "$tick"; do now=$(stat -c %Y.%y "$beat" 2>/dev/null) || exit 0; if [ "$now" = "$seen" ]; then missed=$((missed + 1)); else missed=0; seen=$now; fi; [ $((missed * tick)) -lt "$ttl" ] || exit 0; done; }`
     The beat path is expanded when the trap is set, so cleanup works however the loop ends. `%y` adds sub-second precision, so two touches in the same second still count as a change.
   - The `systemd-run` line: add `--expand-environment=no -p Environment=PATH=$bin`; quote the lock with `printf %q`; replace `$bin/sleep infinity` with `$(printf '%q ' "$bin/bash" -c "$(declare -f hold_loop); hold_loop $(printf %q "$beat") $ttl $tick")`, so the function text survives `on_host`'s `bash -c` and ssh.
   - `hold_state`: with `qb=$(printf %q "$beat")` set once at the top, `on_host "sudo touch -c $qb && test -e $qb || exit 3; systemctl is-active --quiet $unit"`; the 0 / 3,4 / other mapping is unchanged.
   - `on_host`'s ssh branch runs under `timeout 30` (exit 124 maps to "cannot tell" like 255).
   - `tree_of() { local p; echo "$1"; for p in $(pgrep -P "$1" 2>/dev/null); do tree_of "$p"; done; }` and `stop_pids SIG PID...` (`kill -SIG` each, ignoring errors).
   - After the drain checks: `hold_state || { echo "deploy-hold: the hold on $host was lost before the deploy started" >&2; exit 1; }`.
   - Start the supervisor, which starts the command itself: `( "$@" & child=$!; while kill -0 "$child" 2>/dev/null; do sleep "$tick"; kill -0 "$child" 2>/dev/null || break; state=0; hold_state || state=$?; if [ "$state" = 1 ]; then echo "deploy-hold: the hold on $host ended while the deploy was running; stopping it" >&2; stop_pids TERM $(tree_of "$child"); wait "$child" 2>/dev/null || true; exit 1; fi; done; rc=0; wait "$child" || rc=$?; exit "$rc" ) &`, `super=$!`; then `rc=0; wait "$super" || rc=$?; super=; exit "$rc"`. Every `wait` is guarded (`|| true` / `|| rc=$?`) because `set -e` would otherwise end the supervisor with 143 before `exit 1` (checked by a bash probe). The supervisor's exit code is the command's, or 1 on a lost hold. A background subshell does not inherit the EXIT trap, so it never runs `release`.
   - `release` (replacing the `child=` logic): `pids=$(for p in $(pgrep -P $$); do tree_of "$p"; done)`; if any, `stop_pids TERM $pids`, then once a tick for up to 30 s: stop when no PID in `$pids` is alive, else `hold_state || true` (keeps the beat fresh); then `stop_pids KILL` the survivors and wait up to 5 s; if any is still alive, print `deploy-hold: <pids> did not exit; the hold on $host ends within N minutes` and return without stopping the unit; otherwise stop the unit as today.
   - The refusal message gains `a hold whose deploy has gone ends by itself within $(( (ttl + 59) / 60 )) minutes.`
   - The header comment: the hold is a heartbeat-watching loop; the supervisor starts and follows the command; stopping stops its whole tree; a dead deploy's hold ends within the TTL.
   Deps: 1
   Traps: `set -euo pipefail` is on (use `|| state=$?`, never bare failing commands). The holder runs under systemd with only `$bin` on PATH: use no tool outside `/run/current-system/sw/bin` (`bash`, `flock`, `touch`, `date`, `stat`, `rm`, `sleep` are there). `scripts/runner-drain-test/run-test.py` copies this script into a NixOS VM and runs `deploy-hold.sh p620 -- true` with real systemd; keep that path working (no new required arguments).

3. Lint, build and the real check → verify by:
   - `python3 -m unittest scripts/test_guarded_upgrade.py` → OK.
   - `shellcheck scripts/deploy-hold.sh`, `just check-syntax`, `just validate` → pass.
   - On p620, red with the script from `origin/main`, green with the new one: `setsid ./scripts/deploy-hold.sh p620 -- sleep 900 &`, wait 20 s, SIGKILL its whole process group, wait 6 minutes, then `systemctl list-units 'deploy-hold-*'` and `sudo flock -n /run/lock/nixos-deploy.lock true`. Red: the unit is still active and flock fails. Green: no unit and flock succeeds.
   Deps: 2
   Traps: this takes p620's real deploy lock for about 6 minutes per run, so `read_new` and `post` on `#agents:freundcloud.org.uk` first, rerun with `AGENT_BUS_ANNOUNCED=1`, and check no `nhs` or deploy is running. Stop the red run's unit by hand afterwards (`sudo systemctl stop deploy-hold-…`). The bus guard matches words in command text: put the check in a script file.

## Post-merge

1. Nothing to deploy: the script runs from the checkout. When no `nhs` is running, `git -C ~/.config/nixos pull` on main makes the next deploy use it; razer's checkout follows through `sync-remote-checkout.sh` on its next deploy.

## Tests

- `python3 -m unittest scripts/test_guarded_upgrade.py` → OK, with the eleven new `DeployHold` cases and the rewritten drain case.
- `shellcheck scripts/deploy-hold.sh` → no output.
- The p620 process-group check in step 3 → no hold left after 6 minutes.

## Rollback

Revert the PR. The old `sleep infinity` hold comes back; a beat file left in `/run/lock` is harmless and cleared on boot.

## Deviations

None yet.

## Evidence

## Review triage

- codex-plan r1: 6 findings
- codex-plan r1 F1 [blocker] killing only the wrapper leaves the deploy running while the heartbeat stops, so the lock is released mid-switch => fixed (spec/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r1 F2 a drain check slower than the TTL could start the deploy on an expired hold => fixed (spec/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r1 F3 a failed or missing-file touch is masked by the following is-active => fixed (spec/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r1 F4 the tests use fakes that never start the real holder, so they cannot show the lock is held => fixed (spec/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r1 F5 the holder's EXIT trap reads $1 when it runs, not when it is set => fixed (plan/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r1 F6 systemd expands $VAR in the holder's arguments unless --expand-environment=no => fixed (spec/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r2: 5 findings
- codex-plan r2 F1 [blocker] the red run's fake systemd-run passes today's hardcoded production lock path to real flock => fixed (plan/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r2 F2 [blocker] the wrapper can die after starting the command but before starting the watcher, and the test could kill it before the command starts => fixed (spec/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r2 F3 stopping the direct child leaves descendants such as nixos-rebuild running, and release does not wait => fixed (spec/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r2 F4 an outage shorter than the TTL can still expire the hold, and no test covers a drop => fixed (spec/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r2 F5 the beat path is unquoted in hold_state => fixed (plan/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r3: 5 findings
- codex-plan r3 F1 [blocker] release waits only for the supervisor, so the lock can be stopped while a descendant is still handling TERM => fixed (spec/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r3 F2 a handled signal between forking the supervisor and recording its PID makes release miss it => fixed (plan/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r3 F3 the outage tolerance has no bound on a slow ssh attempt => fixed (spec/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r3 F4 a forward wall-clock jump on the target can expire a healthy hold => fixed (spec/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r3 F5 under set -e a bare wait ends the supervisor with 143 instead of 1 => fixed (plan/2026-12-09-3516-deploy-hold-stale-lock.md)
