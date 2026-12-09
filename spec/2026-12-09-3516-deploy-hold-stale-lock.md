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
  of `sleep infinity` it runs a short bash loop: create the beat file, then every tick compare the
  file's age with the TTL; when the file is older than the TTL, or missing, remove it and exit 0.
  The unit ends, so flock exits and the lock is released. The unit keeps `RuntimeMaxSec=12h` as an
  outer cap and gets `PATH=/run/current-system/sw/bin`, since a transient unit has no `date` or
  `stat` on its path.
- **The deploy refreshes it.** The existing 15 s watch loop already makes one `on_host` call per
  round (`systemctl is-active`). That same call now first runs `sudo touch -c <beat>`, so the
  refresh costs no extra ssh connection. `-c` never creates the file, so a late touch after the
  hold has ended leaves nothing behind. Before the watch loop starts (the runner-drain checks), the
  file is fresh from the hold's start, well inside the TTL.
- **TTL: 300 s** (approved in the intent). A dead deploy holds the lock for at most about 5 minutes
  plus one 15 s round. A network drop of under 5 minutes during a switch does not end the hold,
  because the deploy's touches resume when the host answers again.
- **A live deploy whose target stays unreachable for over 5 minutes** loses the hold. When the host
  answers again, the watch loop sees the hold gone and stops the deploy, as it does today when a
  hold ends. That is the same rule as now ("a deploy whose hold ends is stopped"), reached sooner.
- **Messages.** The "lock is held" refusal adds one line: a hold whose deploy has gone ends by
  itself within 5 minutes.
- **Tests.** The TTL comes from `DEPLOY_HOLD_TTL` (default 300), only so a test can run with a few
  seconds. Both loops (the hold's check and the deploy's refresh) tick every TTL/20 seconds, at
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
  - a live deploy with a 4 s TTL that runs for 12 s keeps its hold;
  - the holder loop exits once its beat file stops being touched, and when it is removed.
- `shellcheck scripts/deploy-hold.sh`, `just check-syntax`, `just validate`.
- On p620, a real run: `./scripts/deploy-hold.sh p620 -- sleep 900`, then `kill -9` the script. Before
  the fix the `deploy-hold-*` unit is still active after 6 minutes (red); after it, the unit is gone
  within about 5 minutes and `flock -n /run/lock/nixos-deploy.lock true` succeeds.
