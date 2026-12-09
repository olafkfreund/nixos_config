---
status: approved
issue: 3516
spec: spec/2026-12-09-3516-deploy-hold-stale-lock.md
tiers:
  1: "standard — rewritten regression tests in one Python test file, checked by unittest"
  2: "heavy — changes the deploy lock (concurrency and deployment); a wrong refresh or stop would let two switches run at once"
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

All steps are done by Claude (the manager) in this session: they are sequential and small. This plan replaces the scope-and-supervisor version (four Codex diff rounds, 313 lines). Codex and agy both judged that version over-engineered, and the owner chose agy's plain-child design (spec, owner decision 2026-12-09). The branch already holds that version's commits; steps 1 and 2 replace its code.

## Decisions (from the approved spec)

- **Heartbeat.** Each run has its own beat file, `$(dirname "$lock")/$unit.beat`. Lock `${DEPLOY_HOLD_LOCK:-/run/lock/nixos-deploy.lock}`, TTL `${DEPLOY_HOLD_TTL:-300}`, tick TTL/20, at least 1 (15 s at the default). The two variables exist for the tests only.
- **Holder** (kept from the branch as is): `hold_loop` under `flock -n LOCK` in the transient unit counts unchanged-mtime ticks and exits after TTL of them, when the beat is gone, or on SIGTERM, removing the beat. Unit flags `--expand-environment=no -p Environment=PATH=$bin`, `RuntimeMaxSec=12h`.
- **Refresh** (kept): `hold_state` = one `on_host` call, `sudo touch -c BEAT && test -e BEAT || exit 3; systemctl is-active --quiet UNIT`; 0 held, 3 or 4 gone, else cannot tell. Remote calls run under `timeout $((2 * tick))`.
- **Recheck before start** (kept): after the drain checks, `hold_state` must return 0, or exit 1 without starting the command.
- **The command is a plain background child in its own process group**: `set -m; "$@" & child=$!; set +m`, so a stop reaches the whole group, including a deploy the child runs in the foreground (the razer recipe's `sync-remote-checkout.sh` runs `nixos-rebuild` that way). The group stays in the caller's session and terminal. The script waits in 1 s steps (`sleep 1 & wait $!`, so traps run at once) and refreshes once a tick. On a gone hold, or no successful refresh for TTL/2, it prints `deploy-hold: the hold on HOST ended or could not be refreshed; stopping the deploy`, runs `kill -TERM -- -"$child"; wait "$child"`, and exits 1. Otherwise it exits with the command's status.
- **Release** (EXIT, and INT/TERM/HUP with exit 130): `kill -TERM -- -"$child"` and wait if it is alive, then stop the hold unit as on main.
- **Dropped:** the scope, the gate, the supervisor unit, cgroup checks, SIGKILL escalation, the monotonic deadline, the release loop, and the `$work` markers.
- **Accepted limits** (owner): `kill -9` of the wrapper PID alone leaves the command running while its lock expires; a process the command detaches survives its stop; a deploy host suspended past the TTL.

## Done when

| Intent outcome | Proven by | When |
|---|---|---|
| A hold whose deploy has gone ends by itself within a few minutes | `test_killed_deploy_frees_the_lock`; the p620 process-group check (step 3) | pre-merge |
| A running deploy keeps its lock for its whole run, including a short network drop | `test_lock_held_for_the_whole_command`, `test_remote_short_drop_keeps_the_hold` | pre-merge |
| Everything else stays the same (shared lock, stop on lost hold, drain refusal, release on exit) | `test_lock_held_for_the_whole_command` (released at exit), `test_remote_long_drop_stops_the_command`, `test_slow_drain_check_never_starts_the_command`, `test_refuses_during_a_drain_and_names_what_is_left` | pre-merge |

## Steps

1. `scripts/test_guarded_upgrade.py`, class `DeployHold`: cut to the tests below on simpler fakes → verify by `python3 -m unittest test_guarded_upgrade.DeployHold` (from `scripts/`), red against `origin/main`'s script for the kill and drop cases.
   - Fakes: `hostname`, `ssh` (`FAKE_DOWN`, `SSH_FAIL_DELAY`, `SSH_OK_DELAY`), `sudo` (drain test), `systemd-run` (the faked hold unit only, on the temp lock; no `--scope` branch), `systemctl` (`is-active` and `stop` on the fake unit's PID). No user systemd session needed: drop `user_scopes_work` and its skip.
   - Keep `test_holder_ends_when_the_beat_stops` and `test_holder_ends_on_sigterm` (the holder alone).
   - `test_lock_held_for_the_whole_command`: `sleep 8` at TTL 4; `flock -n` fails throughout and succeeds within 2 s after exit 0.
   - `test_killed_deploy_frees_the_lock`: `sleep 30`; `os.killpg(SIGKILL)` once it runs; `flock -n` succeeds within TTL + 3 s and the beat is gone.
   - `test_remote_short_drop_keeps_the_hold`: remote, TTL 12; down for 3 s mid `sleep 10`; exit 0, lock held throughout.
   - `test_remote_long_drop_stops_the_command`: remote, TTL 8; the command is `sh -c 'sleep 60; :'` (a shell waiting on a foreground child, like the razer recipe); down until the command dies; the inner `sleep` dies too, while the lock is still held; exit 1 with the message.
   - `test_lost_hold_stops_the_command_at_once`: local host; remove the beat after the command starts; the command is stopped within two ticks and the script exits 1.
   - `test_slow_drain_check_never_starts_the_command` and `test_refuses_during_a_drain_and_names_what_is_left`: as on the branch.
   - Delete the other scope and supervisor tests.
   Deps: none
   Traps: never touch the real `/run/lock/nixos-deploy.lock`: the hold unit is always the fake, on the temp lock.

2. `scripts/deploy-hold.sh`: replace the scope, gate, supervisor, cgroup and release-loop code with the plain-child loop and release above (agy's outline, about 135 lines) → verify by all `DeployHold` tests passing and `shellcheck scripts/deploy-hold.sh` clean.
   Deps: 1
   Traps: `set -euo pipefail` (guard `wait` and tests with `|| …`). `scripts/runner-drain-test/run-test.py` runs `deploy-hold.sh p620 -- true` as root in a VM: no `--user` anywhere now.

3. Lint and the real check → verify by:
   - `python3 -m unittest test_guarded_upgrade` (from `scripts/`) → OK; `shellcheck`, `just check-syntax` → pass.
   - On p620: `setsid ./scripts/deploy-hold.sh p620 -- sleep 900 &`, wait 20 s, then confirm the `sleep 900` runs in that process group and `sudo flock -n /run/lock/nixos-deploy.lock true` fails (the hold was really taken); SIGKILL the process group, wait 6 minutes; no `deploy-hold-*` unit and `sudo flock -n /run/lock/nixos-deploy.lock true` succeeds. Red was recorded with `origin/main`'s script (unit still active, flock fails).
   Deps: 2
   Traps: takes p620's real deploy lock for about 6 minutes: `read_new` and `post` on `#agents:freundcloud.org.uk` first, then `AGENT_BUS_ANNOUNCED=1`; check no `nhs` is running.

## Post-merge

1. Nothing to deploy: the script runs from the checkout. When no `nhs` is running, `git -C ~/.config/nixos pull` on main makes the next deploy use it.

## Tests

- `python3 -m unittest test_guarded_upgrade` (from `scripts/`) → OK, with the nine `DeployHold` cases.
- `shellcheck scripts/deploy-hold.sh` → no output.
- The p620 process-group check in step 3 → no hold left after 6 minutes.

## Rollback

Revert the PR. The old `sleep infinity` hold comes back; a beat file left in `/run/lock` is harmless and cleared on boot.

## Deviations

- Step 2: a stop signals the child's whole process tree (`tree`, built from `pgrep -P`, deepest first) instead of a separate process group (`set -m`). With `set -m` the deploy would leave the caller's process group, so a SIGKILL of that group (step 3's check, a killed terminal) would leave the deploy running after its lock ended. The tree still reaches the razer recipe's foreground `nixos-rebuild` (`test_remote_long_drop_stops_the_command`).
- Step 2 (codex diff review r5): the loop times refreshes with seconds since boot (`/proc/uptime`), not `$SECONDS`; a stop waits up to 30 s for every process in the tree, then sends SIGKILL; a command that finished during a refresh reports its own status. The long-drop test's inner process takes 3 s to clean up, at TTL 12.
- PR review (codex-diff r6): the stop loop keeps waiting while any process in the tree is alive, not only the direct child; `test_interrupt_waits_for_a_slow_descendant` covers it.

## Evidence

- 2: `python3 -m unittest test_guarded_upgrade.DeployHold` → Ran 10 tests, OK
- 1: 2bad97d48
- 1: `python3 -m unittest test_guarded_upgrade.DeployHold` → Ran 9 tests, OK
- 2: 775f266b6
- 2: `shellcheck scripts/deploy-hold.sh` → no output
- 2 red: `python3 -m unittest test_guarded_upgrade.DeployHold` → with origin/main's deploy-hold.sh: FAILED (failures=5, errors=1)
- 3: `python3 -m unittest test_guarded_upgrade` → OK
- 3: `just check-syntax && just validate` → pass
- 3: `realcheck.sh deploy-hold.sh green-simple` → on p620, process group killed after 20 s: lock held during run; after 6 min no deploy-hold unit, flock free, no sleep 900 left
- 3 red: `realcheck.sh deploy-hold-main.sh red` → on p620, origin/main's script: after 6 min the deploy-hold unit still active, lock HELD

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
- codex-plan r5: 3 findings
- codex-plan r5 F1 [blocker] stopping the direct child leaves the razer recipe's foreground nixos-rebuild running after the lock ends => fixed (plan/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r5 F2 the p620 check can pass without the hold ever being taken => fixed (plan/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-plan r5 F3 no test covers a reachable host reporting the hold gone => fixed (plan/2026-12-09-3516-deploy-hold-stale-lock.md)
- codex-diff r5: 4 findings
- codex-diff r5 F1 [blocker] a backward wall-clock step on the deploy host pauses refreshes ($SECONDS) => fixed (scripts/deploy-hold.sh)
- codex-diff r5 F2 [blocker] a descendant cleaning up on TERM can outlive the stop and the lock => fixed (scripts/deploy-hold.sh)
- codex-diff r5 F3 a command finishing during a refresh is reported as failed => fixed (scripts/deploy-hold.sh)
- codex-diff r5 F4 the killed-deploy test can see a zombie as alive => fixed (scripts/test_guarded_upgrade.py)
- codex-diff r6: 1 finding
- codex-diff r6 F1 [blocker] the stop loop ends when the direct child exits, while a slower descendant keeps running => fixed (scripts/deploy-hold.sh)
