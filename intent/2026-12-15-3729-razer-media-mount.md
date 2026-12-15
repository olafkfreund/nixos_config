---
status: approved
issue: 3729
author: olafkfreund
---

# Intent: mount p510's media share on razer

## Problem

Only p620 mounts p510's NFS media share at `/mnt/media`
(`hosts/p620/configuration.nix`, via the LAN address). razer has no such
mount, so the media library is not reachable from the laptop. The owner wants
razer to have the same share. Because razer is a laptop that leaves the home
network, it should reach p510 over Tailscale (owner choice, 2026-12-15).

A manual test on 2026-12-15 mounted `100.118.96.32:/mnt/media` from razer
with NFSv3 and listed the share's 10 entries. p510 exports `/mnt/media` to
`*`, so no change on p510 is needed.

## Proposed outcome

- **O1.** On razer, listing `/mnt/media` mounts p510's share over Tailscale
  and shows its contents, at home and away from home.
- **O2.** razer does not hang when p510 is unreachable. An access fails after
  a bounded timeout, and boot is not delayed, as on p620.
- **O3.** p620's mount and p510 are unchanged.

## Affected users and systems

- razer only: `hosts/razer/configuration.nix`. The address comes from the
  existing `fleet.p510.tailnet` in `hosts/common/fleet.nix`.

## Constraints

- Use the same failure-tolerant options as p620 (automount, soft, bounded
  timeout, idle unmount).
- p510 is not built or deployed. razer is built on p620
  (`just deploy-via-p620 razer`), after the bus announcement.

## Open questions

None.
