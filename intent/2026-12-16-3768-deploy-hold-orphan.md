---
status: approved
issue: 3768
author: olafkfreund
---

# Intent: a deploy keeps its lease while it runs

## Problem

`scripts/deploy-hold.sh` keeps the host's deploy lease by touching a heartbeat
while the wrapped command runs. If only the wrapper process is killed (SIGKILL to
its PID, not its process group), the command keeps running but nothing touches the
heartbeat. The lease then expires after its TTL (300 s) while a switch may still be
in progress, and a second deploy or the guarded upgrade can take the lock.

The #3767 live run also showed that bus posts from recipes that call
`deploy-hold.sh` directly carry the command name ("sudo",
"sync-remote-checkout.sh") instead of the recipe name, so agents cannot tell what
is running.

## Proposed outcome

- **O1.** When the wrapper alone is killed, the lease stays held for as long as the
  wrapped command runs, and a competing run is refused meanwhile.
- **O2.** Once that orphaned command ends, the lease is released, and its holder
  file and heartbeat are removed, without waiting for the TTL.
- **O3.** Normal runs, a killed process group and an interrupted run behave as
  before.
- **O4.** Every recipe's bus posts and holder file name the recipe.

## Affected users and systems

`scripts/deploy-hold.sh`, the `Justfile` recipes that call it, their tests. All
three hosts after deploy; the guarded upgrade shares the lock.

## Constraints

- Never kill a running switch because the wrapper died: an interrupted activation
  is worse than a held lock.
- No new dependency; bash and the tools the script already uses.
- p510 builds and deploys only with the owner's OK (given for this task on
  2026-12-16).

## Open questions

None.
