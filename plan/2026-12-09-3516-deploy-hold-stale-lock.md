---
status: approved
issue: 3516
spec: spec/2026-12-09-3516-deploy-hold-stale-lock.md
tiers:
  1: "standard — new and rewritten regression tests in one Python test file, checked by unittest"
  2: "heavy — changes the deploy lock (concurrency and deployment); a wrong age check or supervisor would let two switches run at once"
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

- **Heartbeat.** Each run has its own beat file, `$(dirname "$lock")/$unit.beat` (`/run/lock/<unit>.beat` in production). Lock path `${DEPLOY_HOLD_LOCK:-/run/lock/nixos-deploy.lock}`, TTL `${DEPLOY_HOLD_TTL:-300}`, tick = TTL/20, at least 1 (15 s at the default). The two variables exist only for tests.
- **Holder.** The transient unit still runs `flock -n LOCK`, but holds a bash loop instead of `sleep infinity`. Every tick it compares the beat's mtime with the one seen at the last tick: changed resets a missed-tick count, unchanged adds one. It exits 0 (removing the beat) after TTL/tick missed ticks in a row, when the beat is missing, and on SIGTERM. Counting ticks, not comparing timestamps, makes a wall-clock jump harmless. Unit flags add `--expand-environment=no` and `-p Environment=PATH=$bin`; `RuntimeMaxSec=12h` stays.
- **The command runs in its own scope.** The wrapper starts it with `systemd-run --user --scope --quiet --unit=$unit-cmd -- "$@"` (no `--user` when `EUID` is 0). Every process the command starts, at any depth, is in the scope's cgroup and stays there when its parent exits. "The deploy is running" means "the scope is active".
- **Supervisor.** A background subshell, started before the command, refreshes the beat each tick while the scope is active (it waits up to 10 s for the scope to appear first, and stops if it never does). On a lost hold it writes `$lost` (a temp file), prints the "hold ended" message and stops the scope. It follows the scope, not the wrapper: a `kill -9` of the wrapper alone leaves supervisor and command running, so the lock stays held as long as the command runs.
- **Refresh.** `hold_state` makes one `on_host` call: `sudo touch -c BEAT && test -e BEAT || exit 3; systemctl is-active --quiet UNIT`. 0 = held; 3 or 4 = gone; anything else (ssh 255, `timeout` 124) = cannot tell. Remote calls run under `timeout 30`. A drop of up to TTL minus two rounds (210 s at the default) keeps the hold.
- **Recheck before start.** After the runner-drain checks, `hold_state` must return 0 right before the command starts; otherwise exit 1 without starting it.
- **Release** (on exit and on INT, TERM, HUP): stop the supervisor (`kill` its PID, and any direct child of `$$` that is a subshell); then, once a tick, stop the scope and refresh the beat, until the scope is inactive **and** `pgrep -P $$` finds no child (a command whose scope was still being registered is a direct child of the wrapper until it is). Give up after 120 s with a message and without stopping the hold unit (its hold ends within the TTL); otherwise stop the hold unit as today.
- **Message.** The "lock is held" refusal gains `a hold whose deploy has gone ends by itself within N minutes.`
- Rejected: an ssh-session hold, a PID watch from the target, a shorter cap, clearing at the next start (see the spec), and tracking descendants by PID (a snapshot misses processes started later; the scope does not).

## Done when

| Intent outcome | Proven by | When |
|---|---|---|
| A hold whose deploy has gone ends by itself within a few minutes | `test_lock_freed_after_the_command_ends_when_the_wrapper_is_killed`; the p620 process-group check (step 3) | pre-merge |
| A running deploy keeps its lock for its whole run, including a network drop | `test_lock_held_for_the_whole_command`, `test_lock_freed_after_the_command_ends_when_the_wrapper_is_killed`, `test_remote_drop_within_tolerance_keeps_the_hold` | pre-merge |
| Everything else stays the same (shared lock, stop on lost hold, drain refusal, release on exit) | the drain test on the new fakes, `test_lock_held_for_the_whole_command` (released at exit), `test_remote_long_drop_stops_the_whole_scope`, `test_slow_drain_check_never_starts_the_command`, `test_interrupt_waits_for_every_process_in_the_scope` | pre-merge |

## Steps

1. `scripts/test_guarded_upgrade.py`, class `DeployHold` (around L1432): rewrite the fakes and add the regression tests → verify by `python3 -m unittest scripts.test_guarded_upgrade.DeployHold -v`, where the new cases fail against the current script (red) and the drain case passes.
   - **Fakes** in a temp dir **whose path contains a space**, first on PATH:
     - `hostname`: `echo testhost` (local `on_host`), or `echo elsewhere` for the remote tests.
     - `ssh` (remote tests): while `$tmp/down` exists, sleep `$SSH_FAIL_DELAY` (default 0) and exit 255; else sleep `$SSH_OK_DELAY` (default 0) and run the last argument with `bash -c` (the same second parse as real ssh).
     - `sudo`: `[ "$1" = test ]` → today's rule (`[ "$1 $4" = "test $present" ] && exit 1`, after `sleep ${SLOW_DRAIN:-0}`), else exit 0; any other command → `exec "$@"`.
     - `systemd-run`: with `--scope` → `exec /run/current-system/sw/bin/systemd-run "$@"` (the real user scope; tests are skipped when `systemctl --user is-system-running` fails). Otherwise (the hold unit): read `--unit=NAME`, skip options (`-p X` two words, other `-…` one), map words starting with `/run/current-system/sw/bin/` to their basename, replace the exact word `/run/lock/nixos-deploy.lock` with `$DEPLOY_HOLD_LOCK` (so the red run against today's script never locks the real file), refuse (exit 1) any other word starting with `/run/lock/`, then `setsid … &` and write the PID to `$tmp/units/NAME`.
     - `systemctl`: with `--user` → `exec` the real `systemctl`; `is-active --quiet NAME` → 0 if the PID file's PID is alive, else 3; `stop NAME` → `kill -TERM -- -PID`, exit 0.
     - Runs get `DEPLOY_HOLD_LOCK=$tmp/lock` and `DEPLOY_HOLD_TTL=4` (tick 1) unless a test says otherwise.
   - **Holder tests**, running only `hold_loop` via `bash -c 'source <(sed -n "/^hold_loop()/,/^}/p" scripts/deploy-hold.sh); hold_loop "$@"' _ BEAT TTL TICK`:
     - `test_holder_ends_when_the_beat_stops`: TTL 2, tick 1, untouched → exits 0 within 6 s, beat gone.
     - `test_holder_ends_when_the_beat_is_removed`: TTL 30, tick 1, removed after 1 s → exits within 4 s.
     - `test_holder_ends_on_sigterm`: TTL 30, tick 1, SIGTERM after 1 s → exits within 3 s, beat gone.
     - `test_holder_ignores_a_clock_jump`: TTL 3, tick 1; touch the beat every 0.5 s alternately with `touch -d '+1 hour'` and `touch -d '-1 hour'` for 6 s → still running.
   - **Whole-script tests** (real holder under real `flock` on the temp lock; real user scope):
     - `test_lock_held_for_the_whole_command`: command `sleep 12`; every second `flock -n $tmp/lock true` fails; after exit it succeeds within 2 s; exit 0.
     - `test_lock_freed_after_the_command_ends_when_the_wrapper_is_killed`: command `sh -c 'touch "$M"; sleep 12'`; after the marker, SIGKILL only the wrapper's PID; the `sleep` is still alive; 8 s later `flock -n` still fails; after the `sleep` ends, it succeeds within TTL + 3 s.
     - `test_interrupt_waits_for_every_process_in_the_scope`: command `sh -c 'trap "sh -c \"sleep 5\" & exit 0" TERM; touch "$M"; while :; do sleep 1; done'` (its TERM handler starts a new process and exits); after the marker, SIGTERM the wrapper; `flock -n` keeps failing while that new `sleep 5` lives, and succeeds within 3 s after it ends.
     - `test_remote_drop_within_tolerance_keeps_the_hold`: remote fakes, `DEPLOY_HOLD_TTL=12` (tick 1), `SSH_FAIL_DELAY=1`, `SSH_OK_DELAY=1`, so one round ≤ 2 s and the tolerance is 12 − 2·2 = 8 s; command `sleep 16`; `$tmp/down` for 6 s mid-run → exit 0, `flock -n` failed throughout.
     - `test_remote_long_drop_stops_the_whole_scope`: remote fakes, command `sh -c 'sleep 30 & echo $! > "$P"; wait'`; `$tmp/down` for 7 s → exit 1 with the "hold … ended" message; the PID in `P` is gone within 5 s of the exit.
     - `test_slow_drain_check_never_starts_the_command`: `SLOW_DRAIN=6`, command `touch ran` → exit 1, `ran` absent, stderr names the lost hold.
     - The existing drain refusal test keeps its assertions on the new fakes.
   - Every test stops what it started (`os.killpg`, and `systemctl --user stop` of its scopes) in `addCleanup`.
   Deps: none
   Traps: the tests must never touch the real `/run/lock/nixos-deploy.lock` (p620 is a live host): locks and beats live in the temp dir, and the hold unit is always the fake. Scopes are user-level with unique names. This file has no CI job; it runs locally (p620, razer).

2. `scripts/deploy-hold.sh`: the heartbeat → verify by all `DeployHold` tests passing and `shellcheck scripts/deploy-hold.sh` clean.
   - Top: `lock=${DEPLOY_HOLD_LOCK:-/run/lock/nixos-deploy.lock}`, `ttl=${DEPLOY_HOLD_TTL:-300}`, `tick=$(( ttl / 20 > 0 ? ttl / 20 : 1 ))`; after `unit=`: `beat=$(dirname "$lock")/$unit.beat`, `qb=$(printf %q "$beat")`, `scope=$unit-cmd.scope`, `lost=$(mktemp -u)`; `user=(--user)`, emptied when `[ "$EUID" = 0 ]`.
   - `on_host`'s ssh branch runs under `timeout 30`.
   - `hold_loop() { local beat=$1 ttl=$2 tick=$3 seen now missed=0; touch "$beat"; trap "rm -f $(printf %q "$beat")" EXIT; trap 'exit 0' TERM; seen=$(stat -c %y "$beat"); while sleep "$tick"; do now=$(stat -c %y "$beat" 2>/dev/null) || exit 0; if [ "$now" = "$seen" ]; then missed=$((missed + 1)); else missed=0; seen=$now; fi; [ $((missed * tick)) -lt "$ttl" ] || exit 0; done; }` (`%y` has sub-second precision).
   - The hold's `systemd-run`: add `--expand-environment=no -p Environment=PATH=$bin`; quote the lock with `printf %q`; replace `$bin/sleep infinity` with `$(printf '%q ' "$bin/bash" -c "$(declare -f hold_loop); hold_loop $qb $ttl $tick")`.
   - `hold_state`: `on_host "sudo touch -c $qb && test -e $qb || exit 3; systemctl is-active --quiet $unit"`; 124 joins 255 as "cannot tell".
   - `scope_active() { systemctl "${user[@]}" is-active --quiet "$scope"; }`.
   - After the drain checks: `hold_state || { echo "deploy-hold: the hold on $host was lost before the deploy started" >&2; exit 1; }`.
   - Supervisor: `( for _ in $(seq 10); do scope_active && break; sleep 1; done; while scope_active; do sleep "$tick"; state=0; hold_state || state=$?; if [ "$state" = 1 ]; then echo "deploy-hold: the hold on $host ended while the deploy was running; stopping it" >&2; touch "$lost"; systemctl "${user[@]}" stop "$scope" 2>/dev/null || true; exit 0; fi; done ) &`, `super=$!`.
   - Command: `rc=0; systemd-run "${user[@]}" --scope --quiet --unit="${scope%.scope}" -- "$@" || rc=$?` (foreground: its exit code is the command's); then `[ -e "$lost" ] && exit 1; exit "$rc"`. `$lost` comes from `mktemp -u`, so it exists only once the supervisor touches it.
   - `release`: `trap - EXIT INT TERM HUP`; `[ -n "${super:-}" ] && kill "$super" 2>/dev/null`; then loop once a tick for up to 120 s: `systemctl "${user[@]}" stop "$scope" 2>/dev/null || true; hold_state || true; scope_active || [ -n "$(pgrep -P $$)" ] || break`; if it timed out, print `deploy-hold: the deploy on $host did not stop; its hold ends within N minutes` and return; otherwise stop the hold unit as today; `rm -f "$lost"`. `super=` is set before the traps are installed.
   - The refusal message gains `a hold whose deploy has gone ends by itself within $(( (ttl + 59) / 60 )) minutes.`
   - The header comment: heartbeat-watching hold; command in its own scope; supervisor follows the scope; stopping stops the whole scope; a dead deploy's hold ends within the TTL.
   Deps: 1
   Traps: `set -euo pipefail` is on (guard every `wait` and test with `|| …`). The holder runs under systemd with only `$bin` on PATH (`bash`, `flock`, `touch`, `stat`, `rm`, `sleep` are there). `scripts/runner-drain-test/run-test.py` runs `deploy-hold.sh p620 -- true` as root inside a NixOS VM: the system scope path must work there. `pgrep -P $$` in `release` also lists the supervisor until it exits, so kill it first and let the loop wait for it.

3. Lint, build and the real check → verify by:
   - `python3 -m unittest scripts/test_guarded_upgrade.py` → OK.
   - `shellcheck scripts/deploy-hold.sh`, `just check-syntax`, `just validate` → pass.
   - On p620, red with the script from `origin/main`, green with the new one: `setsid ./scripts/deploy-hold.sh p620 -- sleep 900 &`, wait 20 s, SIGKILL its whole process group, wait 6 minutes, then `systemctl list-units 'deploy-hold-*'` and `sudo flock -n /run/lock/nixos-deploy.lock true`. Red: the unit is still active and flock fails. Green: no unit and flock succeeds. (With the scope, the `sleep 900` is in its own cgroup but still in the killed process group, so it dies too.)
   Deps: 2
   Traps: this takes p620's real deploy lock for about 6 minutes per run: `read_new` and `post` on `#agents:freundcloud.org.uk` first, rerun with `AGENT_BUS_ANNOUNCED=1`, and check no `nhs` or deploy is running. Stop the red run's unit by hand afterwards. The bus guard matches words in command text: put the check in a script file.

## Post-merge

1. Nothing to deploy: the script runs from the checkout. When no `nhs` is running, `git -C ~/.config/nixos pull` on main makes the next deploy use it; razer's checkout follows through `sync-remote-checkout.sh` on its next deploy.

## Tests

- `python3 -m unittest scripts/test_guarded_upgrade.py` → OK, with the eleven new `DeployHold` cases and the rewritten drain case.
- `shellcheck scripts/deploy-hold.sh` → no output.
- The p620 process-group check in step 3 → no hold left after 6 minutes.

## Rollback

Revert the PR. The old `sleep infinity` hold comes back; a beat file left in `/run/lock` is harmless and cleared on boot.

## Deviations

- Step 2: the command starts in the background and the wrapper `wait`s for it, not in the foreground: bash runs the INT/TERM/HUP trap only between commands, so a foreground command would delay the release until it ended.
- Step 2: the command's `systemd-run --scope` also gets `--expand-environment=no`: the test caught systemd turning `$$` in the command's arguments into `$`.
- Step 2: "scope running" reads `ActiveState` (active, activating, deactivating, reloading, refreshing) instead of `is-active`, so a scope still stopping counts as running.
- Step 2: `release` reaps the supervisor with `wait`, counts only live children (`pgrep -r R,S,D,T`, so zombies do not count), and writes pgrep's output to a file: inside `$( )` it counted its own subshell as a child.
- Step 2 (codex diff review r1): the command waits at a gate inside its scope and runs only once the scope is registered and the hold confirmed, so a slow registration can neither leave it unsupervised nor start it on an expired hold.
- Step 2 (codex diff review r1): the scope state has three answers (running, gone, cannot tell); only a successful query saying inactive or failed counts as gone.
- Step 2 (codex diff review r1): the supervisor stops the deploy once it has had no confirmed refresh for TTL/2 (150 s at the default), before the hold can end on the target. A remote refresh is bounded at two ticks (30 s at the default). The drop that keeps a deploy running is therefore under TTL/2 minus two rounds, about 1.5 minutes at the default, not 3.5: a shorter tolerance, but no deploy outlives its lock.
- Step 2 (codex diff review r1): release has no time limit and refreshes the hold every tick until the scope is confirmed empty; systemd escalates to SIGKILL after its stop timeout, and a second interrupt still ends the script.
- Step 2 (codex diff review r1): the markers live in a private `mktemp -d` directory, created only after the hold is confirmed.
- Step 2 (codex diff review r2): the supervisor runs as its own transient unit (`<unit>-super`), not a subshell, so stopping the wrapper's cgroup (a closed herdr pane) cannot take the heartbeat down while the scope survives. It gets the wrapper's `PATH` and `SSH_AUTH_SOCK`; its stop reason goes to a marker the wrapper prints.
- Step 2 (codex diff review r2): once the supervisor decides to stop the deploy it keeps at it, escalating to `systemctl kill --signal=SIGKILL` after two ticks, and exits only when the scope is confirmed gone.
- Step 2 (codex diff review r2): the scope gets `RuntimeMaxSec=41400` (11.5 h), so it always ends before the hold's 12 h cap, and `--collect`, so a finished or failed scope does not linger.
- Step 2 (codex diff review r3, owner decision "rework once, accept suspend"): the supervisor unit owns the hold from before the command's scope exists until the scope is empty. It opens the gate itself, right after a successful refresh; it does the stop on release (asked through `$work/stop`), escalating to SIGKILL; it releases the hold and writes `$work/done`. The wrapper only launches, waits and reports. A wrapper killed at any point leaves the supervisor running.
- Step 2 (codex diff review r3): a failed scope counts as gone only when its cgroup has no process left (`cgroup.procs` read through `ControlGroup`); `scope_kill` SIGKILLs through systemd and through the cgroup.
- Step 2 (codex diff review r3): the 12 h cap is enforced by the supervisor from a time taken before the hold starts (`born + 12 h - 10 min`), replacing the scope's `RuntimeMaxSec`.
- Step 2 (codex diff review r3, owner decision): a deploy host suspended for longer than the TTL is a known limit. The target frees the lock on its own, and a remote command can resume before the supervisor checks. Covering it needs the expiry enforced on the target, a different design.
- Step 2 (codex diff review r4): a scope counts as empty from its cgroup's `cgroup.events` (`populated 0`, which covers child cgroups); an unreadable file is "cannot tell". `scope_kill` kills every process in the subtree.
- Step 2 (codex diff review r4): the 12 h cutoff counts boot time from `/proc/uptime`, not the wall clock.
- Step 2 (codex diff review r4): the wrapper watches the supervisor while the command runs and stops the deploy itself if the supervisor ends early; the supervisor cancels a scope whose wrapper died before it registered; the gate checks cancellation before it opens, every time.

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
- codex-plan r4: 2 findings
- codex-plan r4 F1 [blocker] a PID snapshot at release misses processes started later, so the lock can be released while one still runs => fixed (spec/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r4 F2 the outage tolerance ignores a slow successful touch on each side of the drop => fixed (spec/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-diff r1: 5 findings
- codex-diff r1 F1 [blocker] during a long ssh outage the deploy keeps running after the hold expired on the target => fixed (scripts/deploy-hold.sh)
- codex-diff r1 F2 [blocker] a scope registered after the supervisor gave up leaves the command unsupervised => fixed (scripts/deploy-hold.sh)
- codex-diff r1 F3 [blocker] a failed scope query counts as an empty scope => fixed (scripts/deploy-hold.sh)
- codex-diff r1 F4 [blocker] release stops refreshing while it waits for the scope to stop, and gives up after 120 rounds => fixed (scripts/deploy-hold.sh)
- codex-diff r1 F5 temporary markers use an unreserved mktemp -u path => fixed (scripts/deploy-hold.sh)
- codex-diff r2: 3 findings
- codex-diff r2 F1 [blocker] stopping the wrapper's cgroup takes the subshell supervisor with it while the deploy scope survives => fixed (scripts/deploy-hold.sh)
- codex-diff r2 F2 [blocker] the outage watchdog exits even when its stop request fails or has not finished => fixed (scripts/deploy-hold.sh)
- codex-diff r2 F3 a deploy can outlive the hold's 12 h cap => fixed (scripts/deploy-hold.sh)
- codex-diff r3: 5 findings
- codex-diff r3 F1 [blocker] release stops the supervisor before the scope is empty, so a killed wrapper leaves no one refreshing or stopping => fixed (scripts/deploy-hold.sh)
- codex-diff r3 F2 [blocker] a failed scope can still contain processes => fixed (scripts/deploy-hold.sh)
- codex-diff r3 F3 [blocker] a slow supervisor start can open the gate on an expired hold => fixed (scripts/deploy-hold.sh)
- codex-diff r3 F4 [blocker] the hold's and the scope's 12 h caps start at different times => fixed (scripts/deploy-hold.sh)
- codex-diff r3 F5 [blocker] a deploy host suspended past the TTL can resume a remote deploy after its lock expired => rejected: known limit by owner decision 2026-12-09; needs target-side expiry, recorded in Deviations
- codex-diff r4: 4 findings
- codex-diff r4 F1 [blocker] a failed scope reads as empty while a child cgroup still has processes => fixed (scripts/deploy-hold.sh)
- codex-diff r4 F2 [blocker] a killed supervisor leaves a running deploy without a refreshed hold => fixed (scripts/deploy-hold.sh)
- codex-diff r4 F3 [blocker] the 12 h cutoff uses the wall clock => fixed (scripts/deploy-hold.sh)
- codex-diff r4 F4 a wrapper killed before its scope launches leaves the hold refreshed until the deadline => fixed (scripts/deploy-hold.sh)
