---
status: approved
issue: 3768
intent: intent/2026-12-16-3768-deploy-hold-orphan.md
---

# Spec: a deploy keeps its lease while it runs

## Design

**Watcher.** Right after starting the command, `deploy-hold.sh` starts a
background watcher subshell. Each tick it checks:

- whether the command's PID is alive (`kill -0`; it is reparented, not reaped, if
  the wrapper dies);
- whether the wrapper (`$$`) is alive.

While both are alive, it does nothing: the wrapper's own loop keeps the beat.

Once the wrapper is gone, the watcher refreshes the hold with `hold_state`, the
same call the wrapper uses. That touches the beat on the target, so the TTL never
expires under a running command.

When the command exits and the wrapper is gone, the watcher releases the hold:

- it stops the hold unit with `on_host "sudo systemctl stop $unit"`, whose EXIT
  trap removes the `.who` file and the beat;
- it posts `end: <label> on <host>, wrapper gone` to the bus.

On a normal end or an interrupt, `release()` kills the watcher first, so it never
acts while the wrapper lives. A killed process group kills the watcher with
everything else, and the TTL frees the lock as today.

If the hold is lost (`hold_state` returns 1), the watcher stops and leaves the
command alone. The lock was already free, so killing the command would not give
it back, and an interrupted switch is worse.

**Labels.** Every `Justfile` line that runs `./scripts/deploy-hold.sh` directly
sets `DEPLOY_HOLD_LABEL=<recipe name>` in front of it.
`scripts/test-justfile-leases.py` checks that each direct call names its own
recipe.

## Alternatives rejected

- **`PR_SET_PDEATHSIG` / `setpriv --pdeathsig`:** it reaches only the direct
  child, is cleared on fork, and kills the switch. The intent forbids killing a
  running switch.
- **A transient systemd scope for the command:** it needs a user manager and D-Bus
  in every caller (ssh, sudo, herdr), and it still kills the switch.
- **Raising the TTL:** that only moves the window, and it delays recovery after a
  real crash.

## Risks

- **PID reuse after the command exits** could keep the watcher beating for an
  unrelated process. It would need a reused PID within one tick (about 15 s by
  default); the watcher re-checks every tick, so the lease stays at most as long as
  that process.
- **A hung command keeps the lease** while the wrapper is dead. That is the
  intended trade; `systemctl stop <unit>` or killing the command ends it.

## Verification

- **O1:** a new DeployHold test SIGKILLs only the wrapper PID while the command
  sleeps past the TTL. The lock is still held after TTL + 3 s, and a second run
  refuses.
- **O2:** the same test lets the command end. The lock frees within 2 ticks, and
  no `.who` or `.beat` file remains.
- **O3:** the existing DeployHold tests pass: normal run, killed process group,
  interrupted run, re-entry and posts.
- **O4:** `scripts/test-justfile-leases.py` fails for a direct call without its
  recipe label and passes on the edited `Justfile`.
