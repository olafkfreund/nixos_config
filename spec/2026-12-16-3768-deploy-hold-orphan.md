---
status: approved
issue: 3768
intent: intent/2026-12-16-3768-deploy-hold-orphan.md
---

# Spec: a deploy keeps its lease while it runs

## Design

**Runner.** `scripts/deploy-hold.sh` moves the command and its heartbeat loop
into a background runner function, `run_held`. Today the wrapper does this
itself.

The runner:

- starts the command as its own child, so it reaps it with `wait`, and neither
  zombies nor PID reuse matter;
- refreshes the hold every tick with `hold_state`, as the wrapper's loop does
  today;
- when the command ends, stops the hold unit itself (`on_host "sudo systemctl
  stop $unit"`, whose EXIT trap removes `.who` and the beat), posts
  `end: <label> on <host>, exit <rc>` and exits with the command's status.

The wrapper starts the runner, waits for it and exits with its status.

The runner exists before the command does, and the wrapper keeps no beat of its
own. So there is no window in which the command runs with nothing refreshing the
lease, and the runner never checks whether the wrapper is alive.

| Case | What happens |
|---|---|
| Wrapper alone killed | The runner and the command carry on; the runner keeps the lease and releases it when the command ends. |
| Process group killed | The runner, the command and the wrapper die; the TTL frees the lock, as today. |
| INT, TERM or HUP to the wrapper | Its trap runs `release()`, which TERMs the runner's tree, deepest first, posts `end: …, stopped` once and stops the unit, as today. The runner's own TERM trap stops the command and exits without posting or releasing. |
| Lease lost while running | The runner stops the command, posts `end: …, stopped` and exits 1, as today. |
| Normal end | The runner releases. The wrapper's EXIT trap finds the unit already stopped, which it already tolerates, and does not post again. |

**Scope.** The lease is kept for as long as the command runs, within the limits
the hold already has:

- the unit's `RuntimeMaxSec=12h`;
- a remote target that stays reachable: an unreachable host cannot be refreshed,
  and the runner then stops the command after TTL/2, as the wrapper does today.

**Labels.** Every `Justfile` line that runs `./scripts/deploy-hold.sh` directly
sets `DEPLOY_HOLD_LABEL=<recipe name>`. That label goes into both the bus posts
and the holder file. `scripts/test-justfile-leases.py` checks it.

## Alternatives rejected

- **A separate watcher next to the wrapper's loop:** the Codex plan review
  found two problems. It starts after the command, which leaves a window, and it
  must judge the wrapper's and the command's identity by PID, which zombies and
  reuse defeat.
- **`PR_SET_PDEATHSIG` / `setpriv --pdeathsig`:** it reaches only the direct
  child, is cleared on fork, and kills the switch. The intent forbids killing a
  running switch.
- **A transient systemd scope for the command:** it needs a user manager and
  D-Bus in every caller, and it still kills the switch.
- **Raising the TTL:** that only moves the window.

## Risks

- **Interrupt and end posts:** both now go through the runner, which the
  existing DeployHold tests (normal run, interrupt, group kill, posts, stdin)
  cover.
- **A hung command keeps the lease** while the wrapper is dead. That is the
  intended trade.

## Verification

- **O1:** a new DeployHold test runs a command that signals readiness and then
  waits for a finish file.
  1. SIGKILL only the wrapper PID.
  2. After TTL + 3 s, the lock is held, and a second run exits 1 with
     `held by:` and the first run's label.
- **O2:** the same test then creates the finish file. Measured from the
  command's exit, the lock is free within 3 s (TTL 4, so 1 s ticks), no `.who`
  or `.beat` remains, and the fake bus has exactly one `end: … exit 0`.
- **O3:** all existing DeployHold tests pass.
- **O4:** `scripts/test-justfile-leases.py` fails for a direct call without its
  recipe label and passes on the edited `Justfile`.
