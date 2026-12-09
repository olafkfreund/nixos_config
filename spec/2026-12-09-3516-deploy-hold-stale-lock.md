---
status: approved
issue: 3516
intent: intent/2026-12-09-3516-deploy-hold-stale-lock.md
---

# Spec: a killed deploy must not hold the deploy lock

## Design

The hold gets a heartbeat. Everything is in `scripts/deploy-hold.sh`.

- **Heartbeat file.** Each run has its own file on the target, `/run/lock/<unit>.beat`, named after
  its unit, so runs never share one.
- **The hold watches it.** The transient unit still takes the lock with `flock -n LOCK`, but instead
  of `sleep infinity` it runs a short bash loop: create the beat file, then every tick look at the
  file's mtime. If the mtime changed since the last tick, the deploy is alive and the count resets;
  if it did not, one tick is counted as missed. After TTL/tick missed ticks in a row, or when the
  file is missing, remove it and exit 0. Counting ticks instead of comparing timestamps means a
  wall-clock jump on the target can never expire a healthy hold.
  The unit ends, so flock exits and the lock is released. The unit keeps `RuntimeMaxSec=12h` as an
  outer cap and gets `PATH=/run/current-system/sw/bin`, since a transient unit has no `date` or
  `stat` on its path. It is started with `--expand-environment=no`, so systemd passes the holder's
  `$` text through unchanged (systemd 262 expands `$VAR` in arguments by default).
- **The heartbeat follows the deploy command, not the wrapper.** The beat must stop only when the
  deploy command (`nh os switch`, `nixos-rebuild`, ...) has ended, never just because
  `deploy-hold.sh` itself died: a `kill -9` of the wrapper alone leaves its background command
  running, and releasing the lock then would let a second switch start beside it. So the 15 s watch
  loop moves into a background **supervisor** process, started before the command. The supervisor
  follows the command's scope (below), not the wrapper: it refreshes the beat while the scope is
  active, and stops once the scope has ended. If the wrapper dies before starting the command, the
  supervisor sees no scope appear within 10 s and stops. Killing the wrapper alone leaves the
  supervisor and the command running, and the lock stays held for as long as the command runs.
  Killing everything (a closed pane, which signals the whole process group) stops all of them, and
  the lock ends within the TTL.
- **The deploy command runs in its own systemd scope.** The wrapper starts the command with
  `systemd-run --user --scope --unit=<unit>-cmd` (a system scope, without `--user`, when run as
  root, as in the runner-drain test VM). A scope is a cgroup: every process the command starts,
  at any depth and at any time, is in it, and it stays in it when its parent exits. "The deploy is
  running" means "the scope is active", so the supervisor refreshes the beat while the scope is
  active, not while one PID lives.
- **Stopping a deploy stops the whole scope.** When the hold is lost, or the wrapper is interrupted,
  stopping `<unit>-cmd.scope` signals every process in it, and systemd escalates to SIGKILL after
  its stop timeout (90 s). On an interrupt the wrapper first stops its supervisor, then stops the
  scope again until the scope is inactive and the wrapper has no child process left (this covers a
  command started a moment before the interrupt whose scope was still being registered), keeping
  the beat fresh meanwhile; only then does it end the hold unit. If the scope cannot be stopped, the wrapper stops
  refreshing and says so, and the hold ends within the TTL. Today only the direct child is
  signalled (the razer recipe's direct child is `sync-remote-checkout.sh`, which runs
  `nixos-rebuild` as its own child); this fixes that too.
- **One refresh per round, failures counted.** Each round is one `on_host` call (no extra ssh
  connection): `sudo touch -c <beat>`, then check that the beat file still exists, then
  `systemctl is-active <unit>`. A missing beat or an inactive unit means the hold is gone (the
  deploy is stopped, as today); an unreachable host means "cannot tell" (keep going, as today); a
  failed touch on a reachable host counts as gone. `-c` never creates the file, so a late touch
  after the hold has ended leaves nothing behind.
- **Recheck before starting the command.** After the runner-drain checks, and right before the
  command starts, one refresh must report the hold alive; otherwise the run stops without starting
  the command. A slow drain check can therefore never start a deploy on an expired hold.
- **TTL: 300 s** (approved in the intent). A dead deploy holds the lock for at most about 5 minutes
  plus one 15 s round. Each remote refresh is bounded by `timeout 30`, so one round (tick plus
  attempt) lasts at most 45 s. Two successful touches on the target can be up to one drop plus two
  rounds apart (a slow last success before the drop, a slow first one after), so a drop of up to
  TTL minus two rounds (210 s, 3.5 minutes, at the default) during a switch does not end the hold.
- **A live deploy whose target stays unreachable for longer than that** loses the hold. When the host
  answers again, the watch loop sees the hold gone and stops the deploy, as it does today when a
  hold ends. That is the same rule as now ("a deploy whose hold ends is stopped"), reached sooner.
- **Messages.** The "lock is held" refusal adds one line: a hold whose deploy has gone ends by
  itself within 5 minutes.
- **Tests.** The TTL comes from `DEPLOY_HOLD_TTL` (default 300) and the lock path from
  `DEPLOY_HOLD_LOCK` (default `/run/lock/nixos-deploy.lock`), only so a test can run the real holder
  against a temp lock with a few seconds' TTL. Both loops (the hold's check and the deploy's refresh) tick every TTL/20 seconds, at
  least 1: 15 s at the default, so today's 15 s watch interval is unchanged. The holder loop is a
  single function so a test can run it directly against a temp file.

## Alternatives rejected

- **Hold over a live ssh session** (`ssh host flock LOCK cat`): the lock ends with the session, so a
  switch that restarts the network or sshd would release it mid-deploy.
- **Watch the deploy's PID from the hold:** works only on the local host; for razer and p510 the
  deploy runs on another machine.
- **A shorter `RuntimeMaxSec`:** a long build plus switch can take over an hour, and the cap would
  cut it; a dead deploy would still hold the lock until the cap.
- **Clear a stale hold at the next deploy's start** (check the old run's PID): the PID lives on the
  machine that ran the deploy, which is often not the target, so the next run cannot tell.

## Risks

- A wrong age check would release the lock under a live deploy, the failure the lock exists to stop.
  Covered by a test that keeps a live deploy past several TTLs.
- On p620 itself, `on_host` runs locally, so a switch's network restart does not touch it.
- A heartbeat file is left in `/run/lock` only if the hold is killed by its 12 h cap; `/run` is
  cleared on boot.

## Verification

- `python3 -m unittest scripts/test_guarded_upgrade.py` passes, with new cases:
  - the real holder command, under `flock` on a temp lock with a 4 s TTL, keeps the lock (a second
    `flock -n` fails) for the whole of a 12 s command, then releases it within the TTL after;
  - with the wrapper `kill -9`ed and its command still running (the test waits for a marker the
    command writes), the lock stays held; once the command ends, it is released within the TTL;
  - through a fake ssh to a "remote" host: a drop shorter than TTL minus one tick keeps the hold
    and the command finishes; a longer drop loses it, and the command and its descendants are
    stopped;
  - paths containing a space work;
  - the holder exits once its beat stops being touched, when the beat is removed, and on SIGTERM,
    removing the beat each time;
  - a drain check slower than the TTL stops the run before the command starts.
- `shellcheck scripts/deploy-hold.sh`, `just check-syntax`, `just validate`.
- On p620, a real run: `./scripts/deploy-hold.sh p620 -- sleep 900`, then kill its whole process group (what a
  closed pane does). Before
  the fix the `deploy-hold-*` unit is still active after 6 minutes (red); after it, the unit is gone
  within about 5 minutes and `flock -n /run/lock/nixos-deploy.lock true` succeeds.
