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
- **The deploy runs as a plain child of the script**, in the caller's terminal, as today. While
  it runs, the script refreshes the beat once a tick, waiting in 1 s steps so an interrupt is
  handled at once. When the command ends, the script releases the hold. Ctrl-C, a closed pane or a
  killed process group stops the command and the script together, and the beat stops; the lock
  then ends within the TTL even when the release could not run.
- **Stop the deploy before its hold can end.** When the hold is gone, or no refresh has succeeded
  for TTL/2, the script stops the command (`kill`, then `wait`) and exits 1, as today when a hold
  ends.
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
  plus one 15 s round. Each remote refresh is bounded by `timeout 30` (two ticks). A network drop
  shorter than TTL/2 minus one refresh (about 2 minutes at the default) leaves the deploy running;
  a longer one stops it before the hold can end on the target.
- **Messages.** The "lock is held" refusal adds one line: a hold whose deploy has gone ends by
  itself within 5 minutes.
- **Tests.** The TTL comes from `DEPLOY_HOLD_TTL` (default 300) and the lock path from
  `DEPLOY_HOLD_LOCK` (default `/run/lock/nixos-deploy.lock`), only so a test can run the real holder
  against a temp lock with a few seconds' TTL. Both loops (the hold's check and the deploy's
  refresh) tick every TTL/20 seconds, at least 1: 15 s at the default, so today's 15 s watch
  interval is unchanged. The holder loop is a
  single function so a test can run it directly against a temp file.

## Alternatives rejected

- **The deploy in its own systemd scope, followed by a supervisor unit** (built and reviewed for
  four rounds): it also covers a `kill -9` of the wrapper PID alone, but it took the script from
  110 to 313 lines (a gate, cgroup checks, SIGKILL escalation, a monotonic deadline). Dropped for
  simplicity by owner decision, on the advice of both Codex and agy.
- **One transient service owning the deploy and its heartbeat** (Codex): covers the same case, but
  the deploy then leaves the caller's terminal, and its I/O, working directory and environment
  must be passed through.
- **Hold over a live ssh session** (`ssh host flock LOCK cat`): the lock ends with the session, so a
  switch that restarts the network or sshd would release it mid-deploy.
- **Watch the deploy's PID from the hold:** works only on the local host; for razer and p510 the
  deploy runs on another machine.
- **A shorter `RuntimeMaxSec`:** a long build plus switch can take over an hour, and the cap would
  cut it; a dead deploy would still hold the lock until the cap.
- **Clear a stale hold at the next deploy's start** (check the old run's PID): the PID lives on the
  machine that ran the deploy, which is often not the target, so the next run cannot tell.

## Risks

- **Accepted limits** (owner decision): a `kill -9` of the wrapper PID alone leaves its command
  running while its lock expires; a process the command detaches survives its stop, as today; a
  deploy host suspended for longer than the TTL can resume a remote deploy after the target freed
  the lock.
- A wrong age check would release the lock under a live deploy, the failure the lock exists to stop.
  Covered by a test that keeps a live deploy past several TTLs.
- On p620 itself, `on_host` runs locally, so a switch's network restart does not touch it.
- A heartbeat file is left in `/run/lock` only if the hold is killed by its 12 h cap; `/run` is
  cleared on boot.

## Verification

- `python3 -m unittest scripts/test_guarded_upgrade.py` passes, with new cases:
  - the real holder command, under `flock` on a temp lock with a 4 s TTL, keeps the lock (a second
    `flock -n` fails) for the whole of a 12 s command, then releases it within the TTL after;
  - with the whole process group `kill -9`ed (a closed pane), the lock is released within the TTL;
  - through a fake ssh to a "remote" host: a drop shorter than TTL/2 keeps the hold and the command
    finishes; a longer drop stops the command before the lock can be taken;
  - paths containing a space work;
  - the holder exits once its beat stops being touched, when the beat is removed, and on SIGTERM,
    removing the beat each time;
  - a drain check slower than the TTL stops the run before the command starts.
- `shellcheck scripts/deploy-hold.sh`, `just check-syntax`, `just validate`.
- On p620, a real run: `./scripts/deploy-hold.sh p620 -- sleep 900`, then kill its whole process group (what a
  closed pane does). Before
  the fix the `deploy-hold-*` unit is still active after 6 minutes (red); after it, the unit is gone
  within about 5 minutes and `flock -n /run/lock/nixos-deploy.lock true` succeeds.
